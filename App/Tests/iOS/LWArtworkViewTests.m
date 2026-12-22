#import <XCTest/XCTest.h>
#import <limits.h>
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

/// Observe the first read inside `LWDecodeArtwork` without blocking the worker.
@interface LWObservedCover : NSData
/// The renderer owns the immutable PNG bytes throughout the decode.
@property (nonatomic, strong) NSData *png;
/// The worker calls this once before it can enqueue a result.
@property (nonatomic, copy) dispatch_block_t firstRead;
@end
@implementation LWObservedCover
/// Image I/O may ask for the length more than once.
- (NSUInteger)length {
    /// Clear the callback before exposing the bytes to the decoder.
    dispatch_block_t notify = self.firstRead;
    if (notify) {
        self.firstRead = nil;
        notify();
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
/// Inspect the exact compressed payload and exercise byte limits with synthetic entries.
- (NSData *)thumbnailForKey:(NSArray *)key;
- (void)storeThumbnail:(NSData *)data preview:(UIImage *)preview forKey:(NSArray *)key;
/// Observe the encoding boundary independently of the transport.
- (NSData *)encodeThumbnail:(UIImage *)image;
/// Exercise the production cache configuration under a test-owned root.
+ (NSURLSessionConfiguration *)configurationWithCacheRoot:(nullable NSURL *)root;
/// Inspect the actual request policy without starting a task.
- (NSURLRequest *)requestForURL:(NSURL *)url;
@end

/// Replaces the network boundary while retaining the real caches, queue and decoding.
@interface LWLocalLoader : LWArtworkLoader
/// Insert synthetic bytes without giving them a displayable preview.
- (void)storeThumbnail:(NSData *)data forKey:(NSArray *)key;
/// Optional worker barrier between downsampling and compression.
@property (atomic, copy) dispatch_block_t beforeEncoding;
/// Fail if a local restore calls the encoder again.
@property (atomic) BOOL forbidEncoding;
/// Force a decoded miss even when the previous image is still alive in the test.
- (void)evictDecodedImages;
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
- (void)storeThumbnail:(NSData *)data forKey:(NSArray *)key {
    [super storeThumbnail:data preview:nil forKey:key];
}
- (void)evictDecodedImages {
    /// Clear both decoded lookups on the fixture loader alone. No memory warning or allocation pressure is needed.
    NSCache *images = [self valueForKey:@"images"];
    NSMapTable *previews = [self valueForKey:@"previews"];
    [images removeAllObjects];
    [previews removeAllObjects];
}
- (NSData *)encodeThumbnail:(UIImage *)image {
    XCTAssertFalse(NSThread.isMainThread);
    XCTAssertFalse(self.forbidEncoding);
    /// A blocked encoder must not prevent the main queue from installing the decoded cover.
    dispatch_block_t barrier = self.beforeEncoding;
    if (barrier) barrier();
    return [super encodeThumbnail:image];
}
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
/// Synchronous previews must leave the expectation pending for the worker result.
@property (nonatomic) BOOL bindingSynchronously;
/// Only the next asynchronous cover assignment fulfills this expectation.
@property (nonatomic, strong) XCTestExpectation *installed;
/// True only if the most recent image requested an arrival transition.
@property (nonatomic) BOOL requestedFade;
/// Count placeholder assignments to catch even a transient replacement on a hit.
@property (nonatomic) NSUInteger placeholders;
@end
@implementation LWLocalArtwork
+ (LWArtworkLoader *)loader { return LWFixtureLoader; }
/// Keep recording placeholder and fade decisions during the initial binding pass.
- (void)showArtworkForChannel:(LWChannel *)channel {
    self.bindingSynchronously = YES;
    [super showArtworkForChannel:channel];
    self.bindingSynchronously = NO;
}
- (void)displayImage:(UIImage *)image animated:(BOOL)animated {
    self.requestedFade = animated;
    [super displayImage:image animated:animated];
}
- (void)setImage:(UIImage *)image {
    [super setImage:image];
    if (image && self.contentMode == UIViewContentModeCenter) self.placeholders++;
    if (image && !self.bindingSynchronously && self.contentMode == UIViewContentModeScaleAspectFit) {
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

/// The first visible frame must be available even when compression has not finished.
- (void)testVisibleCoverArrivesBeforeCompressionFinishes {
    /// Hold the encoder until the view displays its image.
    dispatch_semaphore_t resume = dispatch_semaphore_create(0);
    XCTestExpectation *entered = [self expectationWithDescription:@"The encoder is waiting"];
    LWFixtureLoader.beforeEncoding = ^{
        [entered fulfill];
        XCTAssertEqual(dispatch_semaphore_wait(resume, dispatch_time(DISPATCH_TIME_NOW, LWDeliveryDeadline * NSEC_PER_SEC)), 0L);
    };
    LWLocalArtwork *view = LWLocalArtwork.new;
    view.pixelLimit = LWGridPixels;
    XCTestExpectation *installed = [self expectationWithDescription:@"The view displays the decoded cover"];
    view.installed = installed;
    [view showArtworkForChannel:self.channel];
    LWLocalTransfer *first = LWFixtureLoader.tasks.firstObject;
    if (!first.reply) { XCTFail(@"Missing visible task"); return; }
    /// The slot remains occupied through compression and publication of the compact bytes.
    XCTestExpectation *finished = [self expectationWithDescription:@"The compact thumbnail is published"];
    LWFixtureLoader.nextPass = finished;
    first.reply(self.cover);
    [self waitForExpectations:@[entered, installed] timeout:LWDeliveryDeadline];
    XCTAssertEqual(CGImageGetWidth(view.image.CGImage), LWGridPixels);
    XCTAssertFalse([LWFixtureLoader hasThumbnailForURL:first.url pixels:LWGridPixels]);
    dispatch_semaphore_signal(resume);
    [self waitForExpectations:@[finished] timeout:LWDeliveryDeadline];
    XCTAssertTrue([LWFixtureLoader hasThumbnailForURL:first.url pixels:LWGridPixels]);
}

/**
 Samples the solid blue fixture in a known RGBA layout, including the image assigned before the next main queue turn.
 @param view Destination that must already show the correct grid cover.
 @param placeholders Assignment count before the binding began.
 */
- (void)assertBlueCoverInView:(LWLocalArtwork *)view placeholders:(NSUInteger)placeholders {
    XCTAssertEqual(view.placeholders, placeholders);
    XCTAssertFalse(view.requestedFade);
    XCTAssertNil([view.layer animationForKey:kCATransition]);
    XCTAssertEqual(view.contentMode, UIViewContentModeScaleAspectFit);
    XCTAssertFalse(view.image.isSymbolImage);
    CGImageRef frame = view.image.CGImage;
    if (!frame) { XCTFail(@"Missing cover pixels"); return; }
    XCTAssertEqual(CGImageGetWidth(frame), LWGridPixels);
    XCTAssertEqual(CGImageGetHeight(frame), LWGridPixels);
    /// A transparent frame or a different solid color must fail even at the correct size.
    struct { uint8_t red, green, blue, alpha; } sample = {0};
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef context = CGBitmapContextCreate(&sample, 1, 1, CHAR_BIT, sizeof(sample), space,
                                               (CGBitmapInfo)kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(space);
    if (!context) { XCTFail(@"Missing sampling context"); return; }
    CGContextDrawImage(context, CGRectMake(0, 0, 1, 1), frame);
    CGContextRelease(context);
    /// Allow a small channel difference after lossy compression or color conversion.
    const uint8_t tolerance = 8;
    XCTAssertLessThanOrEqual(sample.red, tolerance);
    XCTAssertLessThanOrEqual(sample.green, tolerance);
    XCTAssertGreaterThanOrEqual(sample.blue, UINT8_MAX - tolerance);
    XCTAssertEqual(sample.alpha, UINT8_MAX);
}

/// Force both decoded lookups to miss. A prefetched thumbnail and two visible views must share one restore.
- (void)testEvictedCoverRestoresOnceWithoutHTTPOrRecompression {
    /// A single completed transport supplies the first grid thumbnail.
    LWLocalArtwork *grid = LWLocalArtwork.new;
    grid.pixelLimit = LWGridPixels;
    [grid showArtworkForChannel:self.channel];
    [self finish:LWFixtureLoader.tasks.firstObject bytes:self.cover];
    [grid showArtworkForChannel:nil];
    [LWFixtureLoader evictDecodedImages];
    NSArray *sources = @[self.channel.original];
    XCTAssertNil([LWFixtureLoader imageForSources:sources pixels:LWGridPixels]);
    XCTAssertNil([LWFixtureLoader previewForSources:sources]);
    LWFixtureLoader.forbidEncoding = YES;
    id<LWArtworkPrefetch> token = [LWLocalArtwork prefetchChannel:self.channel pixels:LWGridPixels revision:0];
    XCTAssertEqual(LWFixtureLoader.tasks.count, 1u);
    if (LWFixtureLoader.tasks.count != 1) return;
    /// The recycled tile starts with a symbol. The new list view starts empty.
    NSUInteger placeholders = grid.placeholders;
    LWLocalArtwork *list = LWLocalArtwork.new;
    XCTestExpectation *installed = [self expectationWithDescription:@"Both bindings receive the restored thumbnail"];
    installed.expectedFulfillmentCount = 2;
    for (LWLocalArtwork *view in @[grid, list]) {
        view.pixelLimit = LWGridPixels;
        view.installed = installed;
        [view showArtworkForChannel:self.channel];
        [self assertBlueCoverInView:view placeholders:view == grid ? placeholders : 0];
    }
    /// The synchronous preview cannot satisfy the wait for the shared decoded result.
    UIImage *preview = grid.image;
    XCTAssertNil([LWFixtureLoader imageForSources:sources pixels:LWGridPixels]);
    [token cancel];
    [self waitForExpectations:@[installed] timeout:LWDeliveryDeadline];
    [self assertBlueCoverInView:grid placeholders:placeholders];
    [self assertBlueCoverInView:list placeholders:0];
    XCTAssertNotEqual(grid.image, preview);
    XCTAssertEqual(grid.image, list.image);
    XCTAssertEqual([LWFixtureLoader imageForSources:sources pixels:LWGridPixels], grid.image);
    XCTAssertEqual(LWFixtureLoader.tasks.count, 1u);
    /// A grid entry cannot satisfy a new detail size, even with the same source.
    [LWFixtureLoader evictDecodedImages];
    grid.pixelLimit = LWDetailPixels;
    [grid showArtworkForChannel:self.channel];
    XCTAssertEqual(LWFixtureLoader.tasks.count, 2u);
    XCTAssertEqualObjects(LWFixtureLoader.tasks.lastObject.url, self.channel.original);
}

/// The HTTP scheduler can be full when a visible tile needs only a local decode.
- (void)testCompactRestoreBypassesBusyTransfersAndIgnoresReuse {
    /// Seed one thumbnail, then occupy every transfer slot with other visible sizes and URLs.
    NSURL *original = self.channel.original;
    LWLocalArtwork *view = LWLocalArtwork.new;
    view.pixelLimit = LWGridPixels;
    [view showArtworkForChannel:self.channel];
    [self finish:LWFixtureLoader.tasks.firstObject bytes:self.cover];
    [view showArtworkForChannel:nil];
    [LWFixtureLoader evictDecodedImages];
    const NSUInteger slots = 6;
    for (NSUInteger index = 0; index < slots; index++) {
        NSURL *url = index ? [original URLByAppendingPathComponent:@(index).stringValue] : original;
        [LWFixtureLoader loadURL:url pixels:LWDetailPixels revision:0 prefetch:NO completion:^(UIImage *image) {
            XCTFail(@"An unfinished detail transfer received a grid thumbnail");
        }];
    }
    XCTAssertEqual(LWFixtureLoader.tasks.count, slots + 1);
    /// A second view survives the first view's immediate reuse.
    LWLocalArtwork *other = LWLocalArtwork.new;
    other.pixelLimit = LWGridPixels;
    XCTestExpectation *installed = [self expectationWithDescription:@"Local decode finishes while HTTP is busy"];
    other.installed = installed;
    [view showArtworkForChannel:self.channel];
    [other showArtworkForChannel:self.channel];
    [view showArtworkForChannel:nil];
    UIImage *placeholder = view.image;
    [self waitForExpectations:@[installed] timeout:LWDeliveryDeadline];
    XCTAssertEqual(view.image, placeholder);
    XCTAssertEqual(CGImageGetWidth(other.image.CGImage), LWGridPixels);
    XCTAssertEqual(LWFixtureLoader.tasks.count, slots + 1);
}

/// The byte budget counts the payload of each key and ignores an oversized entry without displacing a valid one.
- (void)testCompactCacheChargesBytesAndEvictsLeastRecentlyUsed {
    /// Fill the budget exactly. Reuse the same immutable buffer to keep fixture allocations small.
    const NSUInteger capacity = 24 * 1024 * 1024;
    const NSUInteger maximum = 128 * 1024;
    const NSUInteger entries = capacity / maximum;
    NSData *payload = [NSMutableData dataWithLength:maximum].copy;
    NSArray *(^key)(NSUInteger) = ^NSArray *(NSUInteger index) {
        return @[[self.channel.original URLByAppendingPathComponent:@(index).stringValue], @(LWGridPixels)];
    };
    for (NSUInteger index = 0; index < entries; index++) [LWFixtureLoader storeThumbnail:payload forKey:key(index)];
    [LWFixtureLoader storeThumbnail:[NSMutableData dataWithLength:maximum + 1] forKey:key(entries)];
    XCTAssertNil([LWFixtureLoader thumbnailForKey:key(entries)]);
    XCTAssertEqualObjects([LWFixtureLoader thumbnailForKey:key(0)], payload);
    /// Replacing the newest entry with one byte frees precisely the space needed by the next insertion.
    [LWFixtureLoader storeThumbnail:[payload subdataWithRange:NSMakeRange(0, 1)] forKey:key(entries - 1)];
    [LWFixtureLoader storeThumbnail:[payload subdataWithRange:NSMakeRange(0, maximum - 1)] forKey:key(entries)];
    XCTAssertNotNil([LWFixtureLoader thumbnailForKey:key(1)]);
    [LWFixtureLoader storeThumbnail:payload forKey:key(entries + 1)];
    XCTAssertNil([LWFixtureLoader thumbnailForKey:key(2)]);
    XCTAssertNotNil([LWFixtureLoader thumbnailForKey:key(0)]);
}

/// An unreadable local thumbnail must fall through to one normal HTTP attempt for all consumers.
- (void)testCorruptThumbnailFallsThroughOnceWithoutMarkingFailure {
    /// The bytes are intentionally not an image.
    NSArray *key = @[self.channel.original, @(LWGridPixels)];
    [LWFixtureLoader storeThumbnail:[@"invalid" dataUsingEncoding:NSUTF8StringEncoding] forKey:key];
    XCTestExpectation *started = [self expectationWithDescription:@"The original is requested once"];
    LWFixtureLoader.nextTask = started;
    LWLocalArtwork *view = LWLocalArtwork.new;
    view.pixelLimit = LWGridPixels;
    id<LWArtworkPrefetch> token = [LWLocalArtwork prefetchChannel:self.channel pixels:LWGridPixels revision:0];
    [view showArtworkForChannel:self.channel];
    [self waitForExpectations:@[started] timeout:LWDeliveryDeadline];
    [token cancel];
    XCTAssertNil([LWFixtureLoader thumbnailForKey:key]);
    XCTAssertFalse([LWFixtureLoader failedURL:self.channel.original revision:0]);
    XCTAssertEqual(LWFixtureLoader.tasks.count, 1u);
    XCTAssertFalse(LWFixtureLoader.tasks.firstObject.canceled);
    XCTAssertEqualObjects(LWFixtureLoader.tasks.firstObject.url, self.channel.original);
    /// Keep the visible subscriber through delivery after the speculative owner leaves.
    XCTestExpectation *installed = [self expectationWithDescription:@"The visible subscriber receives the replacement"];
    view.installed = installed;
    [self finish:LWFixtureLoader.tasks.firstObject bytes:self.cover];
    [self waitForExpectations:@[installed] timeout:LWDeliveryDeadline];
    XCTAssertEqual(CGImageGetWidth(view.image.CGImage), LWGridPixels);
    XCTAssertNotNil([LWFixtureLoader thumbnailForKey:key]);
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
    /// A newer revision permits a retry, but the successful fallback remains available in compact form.
    [view showArtworkForChannel:nil];
    [LWFixtureLoader evictDecodedImages];
    view.revision++;
    XCTestExpectation *restored = [self expectationWithDescription:@"The compact fallback wins before a primary retry"];
    view.installed = restored;
    id<LWArtworkPrefetch> token = [LWLocalArtwork prefetchChannel:self.channel pixels:0 revision:view.revision];
    [view showArtworkForChannel:self.channel];
    [token cancel];
    [self waitForExpectations:@[restored] timeout:LWDeliveryDeadline];
    XCTAssertEqual(LWFixtureLoader.tasks.count, 2u);
    XCTAssertEqual(view.image, [LWFixtureLoader imageForSources:@[self.channel.fallback] pixels:CGImageGetWidth(cover.CGImage)]);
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

/// A complete body can still warm compact storage if cancellation precedes its main queue handoff.
- (void)testCanceledCompletedPrefetchKeepsOnlyCompactThumbnail {
    id<LWArtworkPrefetch> token = [LWLocalArtwork prefetchChannel:self.channel pixels:LWGridPixels revision:0];
    LWLocalTransfer *first = LWFixtureLoader.tasks.firstObject;
    if (!first.reply) { XCTFail(@"Missing prefetch task"); return; }
    XCTestExpectation *finished = [self expectationWithDescription:@"The detached decode releases its slot"];
    LWFixtureLoader.nextPass = finished;
    first.reply(self.cover);
    [token cancel];
    [self waitForExpectations:@[finished] timeout:LWDeliveryDeadline];
    NSArray *sources = @[self.channel.original];
    XCTAssertNil([LWFixtureLoader imageForSources:sources pixels:LWGridPixels]);
    XCTAssertNil([LWFixtureLoader previewForSources:sources]);
    XCTAssertFalse([LWFixtureLoader failedURL:self.channel.original revision:0]);
    LWLocalArtwork *view = LWLocalArtwork.new;
    view.pixelLimit = LWGridPixels;
    XCTestExpectation *restored = [self expectationWithDescription:@"The completed body saves a second transfer"];
    view.installed = restored;
    [view showArtworkForChannel:self.channel];
    [self waitForExpectations:@[restored] timeout:LWDeliveryDeadline];
    XCTAssertEqual(LWFixtureLoader.tasks.count, 1u);
}

/**
 Occupies the speculative budget with distinct sources, leaving the original URL available for a queued request.
 @returns The subscriptions that keep all speculative slots in use until cancellation.
 */
- (NSArray<LWArtworkRequest *> *)fillPrefetchSlots {
    const NSUInteger slots = 3;
    NSMutableArray<LWArtworkRequest *> *requests = NSMutableArray.new;
    for (NSUInteger index = 0; index < slots; index++) {
        /// The first subscriber leaves before delivery. The others never receive a response.
        NSURL *url = [self.channel.original URLByAppendingPathComponent:@(index).stringValue];
        [requests addObject:[LWFixtureLoader loadURL:url pixels:LWGridPixels revision:0 prefetch:YES completion:^(UIImage *image) {
            XCTFail(@"An inactive subscriber received a cover");
        }]];
    }
    XCTAssertEqual(LWFixtureLoader.tasks.count, slots);
    return requests;
}

/// A new prefetch takes over the complete body before its main queue handoff.
- (void)testPrefetchRejoinsCompletedBodyBeforeHandoff {
    NSArray<LWArtworkRequest *> *requests = [self fillPrefetchSlots];
    LWLocalTransfer *first = LWFixtureLoader.tasks.firstObject;
    if (!first.reply) { XCTFail(@"Missing prefetch task"); return; }
    first.reply(self.cover);
    [requests.firstObject cancel];
    /// Only the new consumer can receive this response, even with no speculative slots available.
    XCTestExpectation *delivered = [self expectationWithDescription:@"The replacement receives the completed body"];
    [LWFixtureLoader loadURL:first.url pixels:LWGridPixels revision:0 prefetch:YES completion:^(UIImage *image) {
        XCTAssertNotNil(image);
        XCTAssertEqual(image, [LWFixtureLoader imageForSources:@[first.url] pixels:LWGridPixels]);
        [delivered fulfill];
    }];
    /// Two unrelated requests detect both a lost slot and a double release.
    XCTestExpectation *started = [self expectationWithDescription:@"Exactly one unrelated prefetch starts"];
    LWFixtureLoader.nextTask = started;
    id<LWArtworkPrefetch> queued = [LWLocalArtwork prefetchChannel:self.channel pixels:LWGridPixels revision:0];
    LWArtworkRequest *waiting = [LWFixtureLoader loadURL:self.channel.fallback pixels:LWGridPixels revision:0 prefetch:YES completion:^(UIImage *image) {
        XCTFail(@"The second queued source never receives bytes");
    }];
    XCTAssertEqual(LWFixtureLoader.tasks.count, requests.count);
    [self waitForExpectations:@[delivered, started] timeout:LWDeliveryDeadline];
    XCTAssertFalse(first.canceled);
    XCTAssertEqual(LWFixtureLoader.tasks.count, requests.count + 1);
    XCTAssertEqualObjects(LWFixtureLoader.tasks.lastObject.url, self.channel.original);
    XCTAssertTrue([LWFixtureLoader hasThumbnailForURL:first.url pixels:LWGridPixels]);
    [waiting cancel];
    [queued cancel];
    for (LWArtworkRequest *request in requests) [request cancel];
}

/// A visible tile adopts an in-flight decode without consuming another HTTP slot.
- (void)testVisibleBindingRejoinsCanceledPrefetchDuringDecode {
    NSArray<LWArtworkRequest *> *requests = [self fillPrefetchSlots];
    LWLocalTransfer *first = LWFixtureLoader.tasks.firstObject;
    if (!first.reply) { XCTFail(@"Missing prefetch task"); return; }
    /// The unrelated prefetch must wait through both decoding and compression.
    XCTestExpectation *started = [self expectationWithDescription:@"The next source obtains the released slot"];
    LWFixtureLoader.nextTask = started;
    NSURL *queuedURL = self.channel.original;
    id<LWArtworkPrefetch> queued = [LWLocalArtwork prefetchChannel:self.channel pixels:LWGridPixels revision:0];
    self.channel.original = first.url;
    LWLocalArtwork *view = LWLocalArtwork.new;
    view.pixelLimit = LWGridPixels;
    XCTestExpectation *installed = [self expectationWithDescription:@"The new view receives the in-flight decode"];
    view.installed = installed;
    /// Enqueue the change at the first worker read, ahead of both main queue publications.
    LWObservedCover *cover = LWObservedCover.new;
    cover.png = self.cover;
    cover.firstRead = ^{
        XCTAssertFalse(NSThread.isMainThread);
        dispatch_async(dispatch_get_main_queue(), ^{
            [requests.firstObject cancel];
            [view showArtworkForChannel:self.channel];
            XCTAssertEqual(LWFixtureLoader.tasks.count, requests.count);
            XCTAssertEqual(first.priority, NSURLSessionTaskPriorityHigh);
        });
    };
    first.reply(cover);
    [self waitForExpectations:@[installed, started] timeout:LWDeliveryDeadline];
    XCTAssertFalse(first.canceled);
    XCTAssertEqual(LWFixtureLoader.tasks.count, requests.count + 1);
    XCTAssertEqualObjects(LWFixtureLoader.tasks.lastObject.url, queuedURL);
    XCTAssertEqual(view.image, [LWFixtureLoader imageForSources:@[first.url] pixels:LWGridPixels]);
    XCTAssertEqual(view.image, [LWFixtureLoader previewForSources:@[first.url]]);
    XCTAssertTrue([LWFixtureLoader hasThumbnailForURL:first.url pixels:LWGridPixels]);
    [queued cancel];
    for (LWArtworkRequest *request in requests) [request cancel];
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
