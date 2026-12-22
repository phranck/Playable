#import <XCTest/XCTest.h>
#import "LWArtworkView.h"
#import "LWArtworkLoader.h"
#import "LWArtworkMetrics.h"
#import "LWChannel.h"

/// The deadline only guards against a missing event. No test waits for a fixed delay.
static const NSTimeInterval LWDeliveryDeadline = 3;
/// The square source exceeds both native display sizes exercised below.
static const CGFloat LWFixtureEdge = 768;
/// Two physical pixels per point at the XR grid width.
static const NSUInteger LWGridPixels = 244;
/// Two physical pixels per point for the detail view.
static const NSUInteger LWDetailPixels = 390;

/// All URLs are local identities. The loader's task factory never creates a session.
@interface LWLocalCover : LWChannel
@property (nonatomic, strong) NSURL *original;
@property (nonatomic, strong) NSURL *fallback;
@end
@implementation LWLocalCover
- (NSURL *)coverartURL { return self.original; }
- (NSURL *)coverartThumbnail200URL { return self.fallback; }
@end

/// Pause the worker at the first read inside `LWDecodeArtwork` without changing the loader.
@interface LWPausedCover : NSData
/// The renderer owns the immutable PNG bytes throughout the decode.
@property (nonatomic, strong) NSData *png;
/// The test installs a single barrier before handing the data to the worker.
@property (nonatomic, copy) dispatch_block_t firstRead;
@end
@implementation LWPausedCover
/// Image I/O may ask for the length again after the worker resumes.
- (NSUInteger)length {
    /// Clear the barrier before exposing the bytes to the decoder.
    dispatch_block_t barrier = self.firstRead;
    if (barrier) {
        self.firstRead = nil;
        barrier();
    }
    return self.png.length;
}
/// Keep the same byte buffer available for every read.
- (const void *)bytes { return self.png.bytes; }
@end

/// Responds only to the scheduling messages used by the loader. Cancellation permits a late reply.
@interface LWLocalTransfer : NSObject
/// Identity of this individual attempt.
@property (nonatomic, strong) NSURL *url;
/// The scheduler promotes speculative work on display.
@property (nonatomic) float priority;
/// A task starts suspended.
@property (nonatomic) BOOL started;
/// Cancellation is independent of fixture delivery.
@property (nonatomic) BOOL canceled;
/// Encoded bytes enter the real Image I/O path here.
@property (nonatomic, copy) void (^reply)(NSData *);
@end
@implementation LWLocalTransfer
- (void)resume { self.started = YES; }
- (void)cancel { self.canceled = YES; }
@end

/// Observe a finished scheduler pass after publication, including when every view has left.
@interface LWArtworkLoader (OfflineTesting)
- (void)schedule;
/// Exercise the production cache configuration under a test-owned root.
+ (NSURLSessionConfiguration *)configurationWithCacheRoot:(nullable NSURL *)root;
/// Inspect the actual request policy without starting a task.
- (NSURLRequest *)requestForURL:(NSURL *)url;
@end

/// Replaces the network boundary while retaining the real caches, queue and decoding.
@interface LWLocalLoader : LWArtworkLoader
/// A new ledger belongs to each test.
@property (nonatomic, strong) NSMutableArray<LWLocalTransfer *> *tasks;
/// Optional event when a fallback or newly eligible transfer starts.
@property (nonatomic, strong) XCTestExpectation *nextTask;
/// Optional event after a response updates the cache.
@property (nonatomic, strong) XCTestExpectation *nextPass;
/// Runs once after delivery while the binding's main queue callback is pending.
@property (nonatomic, copy) dispatch_block_t afterPass;
@end
@implementation LWLocalLoader
/**
 Records a suspended local task instead of opening a connection.
 @param url Validated fixture URL.
 @param completion The loader's real completion, retained until the test supplies bytes.
 @returns A stand-in that accepts the task's priority, resume and cancel messages.
 */
- (NSURLSessionDataTask *)taskForURL:(NSURL *)url completion:(void (^)(NSData *))completion {
    /// A separate object lets a canceled task reply after a replacement was scheduled.
    LWLocalTransfer *task = LWLocalTransfer.new;
    task.url = url;
    task.reply = completion;
    [self.tasks addObject:task];
    [self.nextTask fulfill];
    self.nextTask = nil;
    return (id)task;
}
- (void)schedule {
    [super schedule];
    [self.nextPass fulfill];
    self.nextPass = nil;
    /// A refresh can schedule more work immediately.
    dispatch_block_t action = self.afterPass;
    self.afterPass = nil;
    if (action) action();
}
@end

/// Only the fixture subclass uses this isolated loader. Its lifetime is one test method.
static LWLocalLoader *LWFixtureLoader;

/// Observe the animation decision before the shared policy suppresses motion on detached views.
@interface LWArtworkView (OfflineTesting)
- (void)displayImage:(UIImage *)image animated:(BOOL)animated;
@end

/// Observe an installed image without creating a window or running a transition.
@interface LWLocalArtwork : LWArtworkView
/// The next decoded cover fulfills this expectation. Placeholder symbols do not.
@property (nonatomic, strong) XCTestExpectation *installed;
/// True only if the most recent image requested an arrival transition.
@property (nonatomic) BOOL requestedFade;
/// Count placeholder assignments to catch even a transient replacement on a hit.
@property (nonatomic) NSUInteger placeholders;
@end
@implementation LWLocalArtwork
+ (LWArtworkLoader *)loader { return LWFixtureLoader; }
- (void)displayImage:(UIImage *)image animated:(BOOL)animated {
    self.requestedFade = animated;
    [super displayImage:image animated:animated];
}
- (void)setImage:(UIImage *)image {
    [super setImage:image];
    if (image && self.contentMode == UIViewContentModeCenter) self.placeholders++;
    if (image && self.contentMode == UIViewContentModeScaleAspectFit) {
        [self.installed fulfill];
        self.installed = nil;
    }
}
@end

/// Observe Foundation's fetch classification without starting the app's metrics writer.
@interface LWCacheProbe : NSObject <NSURLSessionTaskDelegate>
/// One local transaction is expected for the single seeded response.
@property (nonatomic) NSUInteger localHits;
/// An offline lookup must never issue a network transaction.
@property (nonatomic) NSUInteger networkLoads;
/// Directory cleanup follows the last session callback.
@property (nonatomic, strong) XCTestExpectation *invalidated;
@end

@implementation LWCacheProbe
/**
 Counts only the fetch types delivered by the isolated session.
 @param session Test session with the production cache configuration.
 @param task The single cache-only lookup.
 @param metrics Foundation's transactions for that lookup.
 */
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task didFinishCollectingMetrics:(NSURLSessionTaskMetrics *)metrics {
    for (NSURLSessionTaskTransactionMetrics *transaction in metrics.transactionMetrics) {
        if (transaction.resourceFetchType == NSURLSessionTaskMetricsResourceFetchTypeLocalCache) self.localHits++;
        if (transaction.resourceFetchType == NSURLSessionTaskMetricsResourceFetchTypeNetworkLoad) self.networkLoads++;
    }
}

/**
 Releases the test after task completion and metrics delivery.
 @param session The isolated session that finished its only task.
 @param error Session failure, absent on explicit invalidation.
 */
- (void)URLSession:(NSURLSession *)session didBecomeInvalidWithError:(NSError *)error {
    XCTAssertNil(error);
    [self.invalidated fulfill];
}
@end

/// Tests exercise production bindings with generated bytes and no shared application storage.
@interface LWArtworkViewTests : XCTestCase
/// A fresh pair of URLs for every test.
@property (nonatomic, strong) LWLocalCover *channel;
@end

@implementation LWArtworkViewTests

/// Build fixtures without a Parse file or a live object.
- (void)setUp {
    [super setUp];
    LWFixtureLoader = LWLocalLoader.new;
    LWFixtureLoader.tasks = NSMutableArray.new;
    self.channel = [LWLocalCover channelWithObject:nil];
    self.channel.original = [[NSURL URLWithString:@"https://example.invalid"] URLByAppendingPathComponent:NSUUID.UUID.UUIDString];
    self.channel.fallback = [self.channel.original URLByAppendingPathComponent:@"small"];
}

/// Release all retained completions, including intentionally unfinished requests.
- (void)tearDown {
    for (LWLocalTransfer *task in LWFixtureLoader.tasks) task.reply = nil;
    LWFixtureLoader = nil;
    [super tearDown];
}

/**
 Generates a known square in memory with no dependency on the current screen scale.
 @returns PNG bytes large enough to require downsampling.
 */
- (NSData *)cover {
    /// A single pixel per point keeps the fixture independent of the test device.
    UIGraphicsImageRendererFormat *format = UIGraphicsImageRendererFormat.defaultFormat;
    format.scale = 1;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(LWFixtureEdge, LWFixtureEdge) format:format];
    return [renderer PNGDataWithActions:^(UIGraphicsImageRendererContext *context) {
        [UIColor.blueColor setFill];
        [context fillRect:CGRectMake(0, 0, LWFixtureEdge, LWFixtureEdge)];
    }];
}

/**
 Completes one local transfer and waits until the loader publishes its result.
 @param task Pending or previously visible source.
 @param bytes Valid, corrupt, or absent response data.
 */
- (void)finish:(LWLocalTransfer *)task bytes:(NSData *)bytes {
    XCTAssertTrue(task.started);
    if (!task.reply) { XCTFail(@"Missing local transfer"); return; }
    /// Capture the event before it is cleared by the scheduler.
    XCTestExpectation *pass = [self expectationWithDescription:@"The cache published a result"];
    LWFixtureLoader.nextPass = pass;
    task.reply(bytes);
    [self waitForExpectations:@[pass] timeout:LWDeliveryDeadline];
}

/// A cache-only task must recover the seeded PNG from disk even when the HTTP memory capacity is zero.
- (void)testArtworkSessionReadsFromItsOwnDiskCacheWithoutNetwork {
    /// Register cleanup only after creating a unique directory owned by this test.
    NSFileManager *files = NSFileManager.defaultManager;
    NSURL *root = [files.temporaryDirectory URLByAppendingPathComponent:NSUUID.UUID.UUIDString isDirectory:YES];
    NSError *creationError = nil;
    if (![files createDirectoryAtURL:root withIntermediateDirectories:NO attributes:nil error:&creationError]) {
        XCTFail(@"Could not create the isolated cache directory: %@", creationError);
        return;
    }
    [self addTeardownBlock:^{
        NSError *cleanupError = nil;
        BOOL removed = [files removeItemAtURL:root error:&cleanupError];
        XCTAssertTrue(removed, @"Could not remove the isolated cache directory: %@", cleanupError);
    }];
    /// A missing root must never redirect artwork into the default app cache.
    XCTAssertNil([LWArtworkLoader configurationWithCacheRoot:nil].URLCache);
    NSURLSessionConfiguration *configuration = [LWArtworkLoader configurationWithCacheRoot:root];
    NSURLCache *cache = configuration.URLCache;
    if (!cache || cache == NSURLCache.sharedURLCache) {
        XCTFail(@"An isolated HTTP cache is required before storing fixture bytes");
        return;
    }
    XCTAssertEqual(configuration.requestCachePolicy, NSURLRequestUseProtocolCachePolicy);
    XCTAssertEqual(cache.memoryCapacity, 0u);
    XCTAssertGreaterThan(cache.diskCapacity, 0u);
    /// The request uses the loader's normal policy when seeding the cache.
    NSURLRequest *request = [LWFixtureLoader requestForURL:self.channel.original];
    XCTAssertEqual(request.cachePolicy, NSURLRequestUseProtocolCachePolicy);
    XCTAssertNil([cache cachedResponseForRequest:request]);
    /// Supply a cacheable response entirely from the fixture renderer.
    NSData *png = self.cover;
    const NSInteger success = 200;
    NSDictionary *headers = @{@"Content-Type": @"image/png", @"Content-Length": @(png.length).stringValue, @"Cache-Control": @"public, max-age=3600"};
    NSHTTPURLResponse *response = [[NSHTTPURLResponse alloc] initWithURL:request.URL statusCode:success HTTPVersion:@"HTTP/1.1" headerFields:headers];
    [cache storeCachedResponse:[[NSCachedURLResponse alloc] initWithResponse:response data:png] forRequest:request];
    /// Disk publication can finish after the store call returns.
    NSPredicate *stored = [NSPredicate predicateWithBlock:^BOOL(NSURLCache *candidate, NSDictionary *bindings) {
        return candidate.currentDiskUsage > 0 && [[candidate cachedResponseForRequest:request].data isEqualToData:png];
    }];
    XCTestExpectation *ready = [self expectationForPredicate:stored evaluatedWithObject:cache handler:nil];
    [self waitForExpectations:@[ready] timeout:LWDeliveryDeadline];
    XCTAssertEqual(cache.currentMemoryUsage, 0u);
    /// Even a cache miss must fail locally. Only this test request overrides the production policy.
    NSMutableURLRequest *offline = request.mutableCopy;
    offline.cachePolicy = NSURLRequestReturnCacheDataDontLoad;
    LWCacheProbe *probe = LWCacheProbe.new;
    probe.invalidated = [self expectationWithDescription:@"The cache-only session has closed"];
    NSURLSession *session = [NSURLSession sessionWithConfiguration:configuration delegate:probe delegateQueue:NSOperationQueue.mainQueue];
    XCTAssertEqual(session.configuration.URLCache, cache);
    XCTestExpectation *read = [self expectationWithDescription:@"The session returned the seeded bytes"];
    [[session dataTaskWithRequest:offline completionHandler:^(NSData *data, NSURLResponse *result, NSError *error) {
        XCTAssertNil(error);
        XCTAssertEqualObjects(data, png);
        [read fulfill];
    }] resume];
    [session finishTasksAndInvalidate];
    [self waitForExpectations:@[read, probe.invalidated] timeout:LWDeliveryDeadline];
    XCTAssertEqual(probe.localHits, 1u);
    XCTAssertEqual(probe.networkLoads, 0u);
    XCTAssertEqual(cache.currentMemoryUsage, 0u);
    XCTAssertGreaterThan(cache.currentDiskUsage, 0u);
}

/// Visible consumers promote a prefetched source and share its decode across both layouts.
- (void)testPrefetchJoinsBothLayoutsAndDecodesDetailsSeparately {
    XCTAssertEqual([LWArtworkView pixelsForEdge:MAX(108, 122) scale:2], LWGridPixels);
    XCTAssertEqual([LWArtworkView pixelsForEdge:195 scale:2], LWDetailPixels);
    XCTAssertEqual([LWArtworkView pixelsForEdge:115.1 scale:3], 346u);
    id<LWArtworkPrefetch> token = [LWLocalArtwork prefetchChannel:self.channel pixels:LWGridPixels revision:0];
    LWLocalTransfer *task = LWFixtureLoader.tasks.firstObject;
    XCTAssertEqual(task.priority, NSURLSessionTaskPriorityLow);
    LWLocalArtwork *grid = LWLocalArtwork.new;
    LWLocalArtwork *list = LWLocalArtwork.new;
    LWLocalArtwork *detail = LWLocalArtwork.new;
    XCTestExpectation *installed = [self expectationWithDescription:@"All three destinations receive a cover"];
    installed.expectedFulfillmentCount = 3;
    for (LWLocalArtwork *view in @[grid, list, detail]) {
        view.pixelLimit = view == detail ? LWDetailPixels : LWGridPixels;
        view.installed = installed;
        [view showArtworkForChannel:self.channel];
        [view showArtworkForChannel:self.channel];
    }
    [token cancel];
    XCTAssertFalse(task.canceled);
    XCTAssertEqual(task.priority, NSURLSessionTaskPriorityHigh);
    XCTAssertEqual(LWFixtureLoader.tasks.count, 1u);
    if (!task.reply) { XCTFail(@"Missing shared transfer"); return; }
    task.reply(self.cover);
    [self waitForExpectations:@[installed] timeout:LWDeliveryDeadline];
    XCTAssertEqual(grid.image, list.image);
    XCTAssertEqual(CGImageGetWidth(grid.image.CGImage), LWGridPixels);
    XCTAssertEqual(CGImageGetWidth(detail.image.CGImage), LWDetailPixels);
    XCTAssertNotEqual(grid.image, detail.image);
    XCTAssertTrue(grid.requestedFade);
    XCTAssertNil([grid.layer animationForKey:kCATransition]);
    [grid.layer addAnimation:CATransition.animation forKey:kCATransition];
    [grid showArtworkForChannel:nil];
    XCTAssertNil([grid.layer animationForKey:kCATransition]);
    NSUInteger placeholders = grid.placeholders;
    [grid showArtworkForChannel:self.channel];
    XCTAssertFalse(grid.requestedFade);
    XCTAssertEqual(grid.placeholders, placeholders);
    XCTAssertEqual(grid.image, list.image);
    XCTAssertEqual(LWFixtureLoader.tasks.count, 1u);
}

/// Once detached, an active visible transfer can warm the cache but cannot replace the next podcast.
- (void)testLateCoverWarmsCacheAndCannotReachAnotherBinding {
    LWLocalArtwork *view = LWLocalArtwork.new;
    view.pixelLimit = LWGridPixels;
    [view showArtworkForChannel:self.channel];
    LWLocalTransfer *late = LWFixtureLoader.tasks.firstObject;
    NSURL *original = self.channel.original;
    [view showArtworkForChannel:nil];
    self.channel.original = [original URLByAppendingPathComponent:@"changed"];
    [view showArtworkForChannel:self.channel];
    UIImage *placeholder = view.image;
    XCTAssertFalse(late.canceled);
    [self finish:late bytes:self.cover];
    XCTAssertEqual(view.image, placeholder);
    UIImage *warmed = [LWFixtureLoader imageForSources:@[original] pixels:LWGridPixels];
    XCTAssertNotNil(warmed);
    self.channel.original = original;
    [view showArtworkForChannel:self.channel];
    XCTAssertEqual(view.image, warmed);
    XCTAssertEqual(LWFixtureLoader.tasks.count, 2u);
    LWLocalArtwork *details = LWLocalArtwork.new;
    details.pixelLimit = LWDetailPixels;
    [details showArtworkForChannel:self.channel];
    XCTAssertEqual(details.image, warmed);
    XCTAssertFalse(details.requestedFade);
    XCTAssertEqual(details.placeholders, 0u);
    XCTAssertEqual(LWFixtureLoader.tasks.count, 3u);
}

/// A corrupt original falls back once. Reuse and a new view can both hit the fallback synchronously.
- (void)testFallbackSurvivesReuseAndARefresh {
    LWLocalArtwork *view = LWLocalArtwork.new;
    [view showArtworkForChannel:self.channel];
    XCTestExpectation *fallback = [self expectationWithDescription:@"Fallback starts after corrupt data"];
    LWFixtureLoader.nextTask = fallback;
    [self finish:LWFixtureLoader.tasks.firstObject bytes:[@"invalid" dataUsingEncoding:NSUTF8StringEncoding]];
    [self waitForExpectations:@[fallback] timeout:LWDeliveryDeadline];
    XCTAssertEqualObjects(LWFixtureLoader.tasks.lastObject.url, self.channel.fallback);
    XCTestExpectation *installed = [self expectationWithDescription:@"Fallback is displayed"];
    view.installed = installed;
    [self finish:LWFixtureLoader.tasks.lastObject bytes:self.cover];
    [self waitForExpectations:@[installed] timeout:LWDeliveryDeadline];
    UIImage *cover = view.image;
    [view showArtworkForChannel:nil];
    view.revision++;
    [view showArtworkForChannel:self.channel];
    XCTAssertEqual(view.image, cover);
    LWLocalArtwork *second = LWLocalArtwork.new;
    [second showArtworkForChannel:self.channel];
    XCTAssertEqual(second.image, cover);
    XCTAssertEqual(LWFixtureLoader.tasks.count, 2u);
}

/// Display must join an active fallback before the collection releases its prefetch token.
- (void)testVisibleBindingPromotesAnActiveFallback {
    id<LWArtworkPrefetch> token = [LWLocalArtwork prefetchChannel:self.channel pixels:LWGridPixels revision:0];
    XCTestExpectation *started = [self expectationWithDescription:@"The fallback is pending"];
    LWFixtureLoader.nextTask = started;
    [self finish:LWFixtureLoader.tasks.firstObject bytes:nil];
    [self waitForExpectations:@[started] timeout:LWDeliveryDeadline];
    LWLocalTransfer *fallback = LWFixtureLoader.tasks.lastObject;
    XCTAssertEqualObjects(fallback.url, self.channel.fallback);
    LWLocalArtwork *view = LWLocalArtwork.new;
    view.pixelLimit = LWGridPixels;
    [view showArtworkForChannel:self.channel];
    [token cancel];
    XCTAssertFalse(fallback.canceled);
    XCTAssertEqual(fallback.priority, NSURLSessionTaskPriorityHigh);
    XCTestExpectation *installed = [self expectationWithDescription:@"Visible cell receives the shared fallback"];
    view.installed = installed;
    [self finish:fallback bytes:self.cover];
    [self waitForExpectations:@[installed] timeout:LWDeliveryDeadline];
    XCTAssertEqual(LWFixtureLoader.tasks.count, 2u);
}

/// Duplicate sources cannot produce a retry loop, even across views.
- (void)testFailureIsSharedUntilFreshCatalog {
    self.channel.fallback = self.channel.original;
    LWLocalArtwork *view = LWLocalArtwork.new;
    [view showArtworkForChannel:self.channel];
    [self finish:LWFixtureLoader.tasks.firstObject bytes:nil];
    [view showArtworkForChannel:nil];
    [view showArtworkForChannel:self.channel];
    XCTAssertEqual(LWFixtureLoader.tasks.count, 1u);
    /// Only the failed source bypasses its HTTP entry on the next attempt.
    XCTAssertEqual([LWFixtureLoader requestForURL:self.channel.original].cachePolicy, NSURLRequestReloadIgnoringLocalCacheData);
    NSURL *other = [self.channel.original URLByAppendingPathComponent:@"other"];
    XCTAssertEqual([LWFixtureLoader requestForURL:other].cachePolicy, NSURLRequestUseProtocolCachePolicy);
    LWLocalArtwork *fresh = LWLocalArtwork.new;
    fresh.revision++;
    [fresh showArtworkForChannel:self.channel];
    [fresh showArtworkForChannel:self.channel];
    XCTAssertEqual(LWFixtureLoader.tasks.count, 2u);
}

/// The last speculative consumer cancels its task. Late bytes cannot satisfy a new transfer for the same URL.
- (void)testCanceledPrefetchCannotPublishIntoAReplacement {
    id<LWArtworkPrefetch> first = [LWLocalArtwork prefetchChannel:self.channel pixels:LWGridPixels revision:0];
    id<LWArtworkPrefetch> second = [LWLocalArtwork prefetchChannel:self.channel pixels:LWGridPixels revision:0];
    LWLocalTransfer *late = LWFixtureLoader.tasks.firstObject;
    [first cancel];
    XCTAssertFalse(late.canceled);
    [second cancel];
    [second cancel];
    XCTAssertTrue(late.canceled);
    LWLocalArtwork *view = LWLocalArtwork.new;
    view.pixelLimit = LWGridPixels;
    [view showArtworkForChannel:self.channel];
    XCTAssertEqual(LWFixtureLoader.tasks.count, 2u);
    if (!late.reply) { XCTFail(@"Missing canceled task"); return; }
    late.reply(self.cover);
    [self finish:LWFixtureLoader.tasks.lastObject bytes:nil];
    XCTAssertNil([LWFixtureLoader imageForSources:@[self.channel.original] pixels:LWGridPixels]);
    XCTAssertEqual(view.contentMode, UIViewContentModeCenter);
}

/// Cancellation can occur after a known failure queues the fallback but before delivery.
- (void)testCanceledPrefetchSkipsAlreadyQueuedFallback {
    NSURL *fallback = self.channel.fallback;
    self.channel.fallback = nil;
    LWLocalArtwork *view = LWLocalArtwork.new;
    view.pixelLimit = LWGridPixels;
    [view showArtworkForChannel:self.channel];
    [self finish:LWFixtureLoader.tasks.firstObject bytes:nil];
    self.channel.fallback = fallback;
    id<LWArtworkPrefetch> token = [LWLocalArtwork prefetchChannel:self.channel pixels:LWGridPixels revision:0];
    [token cancel];
    XCTestExpectation *drained = [self expectationWithDescription:@"The queued callback observed cancellation"];
    dispatch_async(dispatch_get_main_queue(), ^{
        XCTAssertEqual(LWFixtureLoader.tasks.count, 1u);
        /// Keep the canceled binding alive until its callback runs.
        [token cancel];
        [drained fulfill];
    });
    [self waitForExpectations:@[drained] timeout:LWDeliveryDeadline];
}

/// Even a long prefetch batch must leave a slot for a visible cover.
- (void)testVisibleTransferStartsAheadOfQueuedPrefetches {
    NSMutableArray<id<LWArtworkPrefetch>> *tokens = NSMutableArray.new;
    NSURL *root = self.channel.original;
    const NSUInteger batchSize = 12;
    for (NSUInteger index = 0; index < batchSize; index++) {
        self.channel.original = [root URLByAppendingPathComponent:@(index).stringValue];
        [tokens addObject:[LWLocalArtwork prefetchChannel:self.channel pixels:LWGridPixels revision:0]];
    }
    NSUInteger started = LWFixtureLoader.tasks.count;
    XCTAssertGreaterThan(started, 0u);
    XCTAssertLessThan(started, batchSize);
    self.channel.original = root;
    LWLocalArtwork *view = LWLocalArtwork.new;
    [view showArtworkForChannel:self.channel];
    XCTAssertEqual(LWFixtureLoader.tasks.count, started + 1);
    XCTAssertEqualObjects(LWFixtureLoader.tasks.lastObject.url, root);
    /// Cancel active requests first. A bulk cancellation must not start pending tasks in between.
    for (id<LWArtworkPrefetch> token in tokens) [token cancel];
    XCTAssertEqual(LWFixtureLoader.tasks.count, started + 1);
    XCTAssertFalse(LWFixtureLoader.tasks.lastObject.canceled);
}

/// A refresh after the loader reports failure must give the only source exactly one new attempt.
- (void)testRefreshBeforeFailureHandlingRetriesOnlySourceOnce {
    self.channel.fallback = nil;
    /// Keep the same visible binding through both catalog revisions.
    LWLocalArtwork *view = LWLocalArtwork.new;
    [view showArtworkForChannel:self.channel];
    /// The scheduler runs after delivery in the same main queue turn.
    XCTestExpectation *handled = [self expectationWithDescription:@"The queued failure has run"];
    LWFixtureLoader.afterPass = ^{
        XCTAssertTrue([LWFixtureLoader failedURL:self.channel.original revision:view.revision]);
        view.revision++;
        [view showArtworkForChannel:self.channel];
        dispatch_async(dispatch_get_main_queue(), ^{ [handled fulfill]; });
    };
    [self finish:LWFixtureLoader.tasks.firstObject bytes:nil];
    [self waitForExpectations:@[handled] timeout:LWDeliveryDeadline];
    [view showArtworkForChannel:self.channel];
    XCTAssertEqual(LWFixtureLoader.tasks.count, 2u);
    if (LWFixtureLoader.tasks.count != 2) return;
    XCTAssertEqualObjects(LWFixtureLoader.tasks.lastObject.url, self.channel.original);
    /// A successful retry must reach the same view and survive another binding pass.
    XCTestExpectation *installed = [self expectationWithDescription:@"The retry supplies the cover"];
    view.installed = installed;
    [self finish:LWFixtureLoader.tasks.lastObject bytes:self.cover];
    [self waitForExpectations:@[installed] timeout:LWDeliveryDeadline];
    [view showArtworkForChannel:self.channel];
    XCTAssertEqual(LWFixtureLoader.tasks.count, 2u);
}

/// Canceling a prefetch during decode must leave its slot occupied until the worker returns.
- (void)testCanceledPrefetchHoldsSlotUntilDecodeEnds {
    /// Fill the speculative budget with distinct sources and keep every subscription alive.
    const NSUInteger slots = 3;
    NSMutableArray<id<LWArtworkPrefetch>> *tokens = NSMutableArray.new;
    NSURL *root = self.channel.original;
    for (NSUInteger index = 0; index < slots; index++) {
        self.channel.original = [root URLByAppendingPathComponent:@(index).stringValue];
        [tokens addObject:[LWLocalArtwork prefetchChannel:self.channel pixels:LWGridPixels revision:0]];
    }
    XCTAssertEqual(LWFixtureLoader.tasks.count, slots);
    /// Pause a real PNG decode until the replacement has been submitted.
    LWLocalTransfer *first = LWFixtureLoader.tasks.firstObject;
    if (!first.reply) { XCTFail(@"Missing prefetch task"); return; }
    LWPausedCover *cover = LWPausedCover.new;
    cover.png = self.cover;
    XCTestExpectation *entered = [self expectationWithDescription:@"The worker is decoding"];
    dispatch_semaphore_t resume = dispatch_semaphore_create(0);
    cover.firstRead = ^{
        [entered fulfill];
        XCTAssertEqual(dispatch_semaphore_wait(resume, dispatch_time(DISPATCH_TIME_NOW, LWDeliveryDeadline * NSEC_PER_SEC)), 0L);
    };
    first.reply(cover);
    [self waitForExpectations:@[entered] timeout:LWDeliveryDeadline];
    [tokens.firstObject cancel];
    /// The new subscription must neither join the canceled transfer nor start too early.
    self.channel.original = first.url;
    XCTestExpectation *replacement = [self expectationWithDescription:@"The replacement starts after decode"];
    LWFixtureLoader.nextTask = replacement;
    [tokens addObject:[LWLocalArtwork prefetchChannel:self.channel pixels:LWGridPixels revision:0]];
    XCTAssertEqual(LWFixtureLoader.tasks.count, slots);
    dispatch_semaphore_signal(resume);
    [self waitForExpectations:@[replacement] timeout:LWDeliveryDeadline];
    XCTAssertEqual(LWFixtureLoader.tasks.count, slots + 1);
    XCTAssertEqualObjects(LWFixtureLoader.tasks.lastObject.url, first.url);
    XCTAssertNil([LWFixtureLoader imageForSources:@[first.url] pixels:LWGridPixels]);
    XCTAssertNil([LWFixtureLoader previewForSources:@[first.url]]);
    for (id<LWArtworkPrefetch> token in tokens) [token cancel];
}

/// Diagnostics are unavailable in the test bundle, including a device test build.
- (void)testFixtureCannotStartDiagnostics {
#if DEBUG && TARGET_OS_IOS && !TARGET_OS_SIMULATOR
    XCTAssertNil(LWArtworkMetrics.shared);
#endif
    self.channel.original = [NSURL URLWithString:@"http://example.invalid/insecure"];
    self.channel.fallback = nil;
    LWLocalArtwork *view = LWLocalArtwork.new;
    [view showArtworkForChannel:self.channel];
    XCTAssertEqual(LWFixtureLoader.tasks.count, 0u);
    XCTAssertEqual(view.contentMode, UIViewContentModeCenter);
}
@end
