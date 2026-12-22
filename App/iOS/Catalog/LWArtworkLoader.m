#import "LWArtworkLoader.h"
#import "LWArtworkMetrics.h"
#import <ImageIO/ImageIO.h>

/// The decoded working set is charged by actual row stride, including padding.
static const NSUInteger LWArtworkBytes = 32 * 1024 * 1024;
/// Compact payloads have a hard byte limit independent of decoded image eviction.
static const NSUInteger LWThumbnailBytes = 24 * 1024 * 1024;
/// Large detail images must not displace many small tiles in one insertion.
static const NSUInteger LWThumbnailEntryBytes = 128 * 1024;
/// Bound key overhead even for nearly empty images.
static const NSUInteger LWThumbnailCount = 1024;
/// Use one lossy generation for opaque covers. Images with alpha keep their transparency.
static const CGFloat LWThumbnailQuality = 0.8;
/// Local restores share a CPU budget with downsampling but never wait for an HTTP slot.
static const NSInteger LWArtworkWorkers = 3;
/// Encoded originals share one disk budget across thumbnail sizes.
static const NSUInteger LWArtworkDiskBytes = 128 * 1024 * 1024;
/// Keep HTTP responses separate from the shared app cache and the debug counter file.
static NSString *const LWArtworkCacheFolder = @"PlayableArtwork";
/// Remember both sources for a catalog of several hundred podcasts without keeping a history.
static const NSUInteger LWFailureLimit = 1024;
/// Bound concurrent transfers across hosts, including the time spent decoding their responses.
static const NSUInteger LWTransferLimit = 6;
/// Limit speculative work so it cannot occupy every transfer slot.
static const NSUInteger LWPrefetchLimit = 3;
/// Only a complete response can supply an image.
static const NSInteger LWArtworkOK = 200;

/**
 Downsamples on a worker queue without retaining a full-size bitmap.
 @param data Encoded HTTP response or compact thumbnail. Missing bytes count as a miss.
 @param pixels Longest permitted edge after applying image orientation.
 @returns A display-ready first frame, or `nil` for invalid data.
 */
static UIImage *LWDecodeArtwork(NSData *data, NSUInteger pixels) {
    if (!data.length) return nil;
    /// Suppress a separate decoded copy of the original.
    NSDictionary *input = @{(__bridge NSString *)kCGImageSourceShouldCache: @NO};
    CGImageSourceRef source = CGImageSourceCreateWithData((__bridge CFDataRef)data, (__bridge CFDictionaryRef)input);
    if (!source) return nil;
    /// Request immediate decoding so the first draw does no image decompression.
    NSDictionary *options = @{
        (__bridge NSString *)kCGImageSourceCreateThumbnailFromImageAlways: @YES,
        (__bridge NSString *)kCGImageSourceCreateThumbnailWithTransform: @YES,
        (__bridge NSString *)kCGImageSourceThumbnailMaxPixelSize: @(pixels),
        (__bridge NSString *)kCGImageSourceShouldCacheImmediately: @YES
    };
    LWArtworkCount(decode);
    /// An image container can still have an unreadable first frame.
    CGImageRef frame = CGImageSourceCreateThumbnailAtIndex(source, 0, (__bridge CFDictionaryRef)options);
    CFRelease(source);
    if (!frame) return nil;
    /// UIKit retains the thumbnail independently of the encoded source.
    UIImage *image = [UIImage imageWithCGImage:frame];
    CGImageRelease(frame);
    return image;
}

/// Evict the lazy image and its compressed backing bytes together under one budget.
@interface LWArtworkThumbnail : NSObject
/// Only this downsampled representation contributes to the compressed payload total.
@property (nonatomic, strong) NSData *data;
/// Image I/O must not cache a second bitmap when a view draws this image.
@property (nonatomic, strong) UIImage *preview;
@end
@implementation LWArtworkThumbnail
@end

/// A transfer shares an HTTP response across sizes or one compact restore across matching bindings.
@interface LWArtworkTransfer : NSObject
/// Original URL is stable across redirects and cell reuse.
@property (nonatomic, strong) NSURL *url;
/// Consumers waiting for this URL, initially empty.
@property (nonatomic, strong) NSMutableArray<LWArtworkRequest *> *requests;
/// Absent until a transfer slot becomes available.
@property (nonatomic, strong) NSURLSessionDataTask *task;
/// The worker queue retains the operation. A joining visible consumer can raise its priority.
@property (nonatomic, weak) NSOperation *operation;
/// The session sets this before handing a complete response to the main queue.
@property (atomic) BOOL receivedBody;
/// If the last prefetch leaves after receipt, keep only its target size for compact storage.
@property (nonatomic) NSUInteger detachedPixels;
/// A started visible transfer may finish warming the cache after its view leaves.
@property (nonatomic) BOOL visible;
/// Once decoding starts, the worker owns the slot through the last requested size.
@property (nonatomic) BOOL decoding;
@end
@implementation LWArtworkTransfer
@end

/// Only the loader changes subscriptions, on the main queue.
@interface LWArtworkRequest ()
/// The compact cache owns the image until the receiving view picks it up.
@property (nonatomic, weak, readwrite, nullable) UIImage *thumbnailPreview;
/// Requested size determines which consumers share one decode.
@property (nonatomic) NSUInteger pixels;
/// Retain the scheduling priority if a local restore needs to fall through to HTTP.
@property (nonatomic) BOOL prefetch;
/// Clearing delivery disconnects the view without losing a started decode.
@property (nonatomic, copy) void (^delivery)(UIImage *);
/// Detaches this subscription at most once. Never retains the transfer.
@property (nonatomic, copy) dispatch_block_t detach;
@end
@implementation LWArtworkRequest
/**
 Ends the subscription before calling out to a binding that may immediately request more work.
 @param image Displayable cover or `nil` on failure. Canceled subscriptions receive no callback.
 */
- (void)finishWithImage:(UIImage *)image {
    /// Clear both callbacks even when the owner keeps the subscription alive.
    void (^delivery)(UIImage *) = self.delivery;
    self.detach = nil;
    self.delivery = nil;
    if (delivery) delivery(image);
}
- (void)cancel {
    self.delivery = nil;
    if (self.detach) self.detach();
    self.detach = nil;
}
@end

/// Main-queue scheduling keeps cache publication and subscription changes atomic for UIKit.
@implementation LWArtworkLoader {
    /// Keys contain both the original URL and the requested pixel limit.
    NSCache<NSArray *, UIImage *> *_images;
    /// Only freshly encoded thumbnails enter this RAM cache. Keys match the decoded cache.
    NSMutableDictionary<NSArray *, LWArtworkThumbnail *> *_thumbnails;
    /// Oldest first. The main queue updates the order and byte total together.
    NSMutableOrderedSet<NSArray *> *_recency;
    /// Sum of the stored data lengths, initially zero.
    NSUInteger _thumbnailBytes;
    /// A grid restore can run while the same URL is loading at detail size.
    NSMutableDictionary<NSArray *, LWArtworkTransfer *> *_restores;
    /// Bounds simultaneous image processing across both paths.
    NSOperationQueue *_workers;
    /// Other sizes can be displayed immediately without retaining a second cache of bitmaps.
    NSMapTable<NSURL *, UIImage *> *_previews;
    /// Only the last failed generation matters for each source.
    NSCache<NSURL *, NSNumber *> *_failures;
    /// Includes queued URLs so prefetch and display can join before a task exists.
    NSMutableDictionary<NSURL *, LWArtworkTransfer *> *_transfers;
    /// Visible work precedes speculative requests.
    NSMutableArray<LWArtworkTransfer *> *_waiting;
    /// Number of occupied slots, initially zero.
    NSUInteger _active;
}

+ (instancetype)shared {
    /// All artwork views use the same process cache and queue.
    static LWArtworkLoader *loader;
    /// Initialize once even when multiple scenes request a cover.
    static dispatch_once_t once;
    dispatch_once(&once, ^{ loader = LWArtworkLoader.new; });
    return loader;
}

/**
 Creates an independent cache and scheduler. No task starts until a subscription arrives.
 @returns An empty loader with bounded image and failure caches.
 */
- (instancetype)init {
    self = [super init];
    if (!self) return nil;
    _images = NSCache.new;
    _images.totalCostLimit = LWArtworkBytes;
    _thumbnails = NSMutableDictionary.new;
    _recency = NSMutableOrderedSet.new;
    _restores = NSMutableDictionary.new;
    _workers = NSOperationQueue.new;
    _workers.maxConcurrentOperationCount = LWArtworkWorkers;
    _workers.qualityOfService = NSQualityOfServiceUserInitiated;
    _previews = NSMapTable.strongToWeakObjectsMapTable;
    _failures = NSCache.new;
    _failures.countLimit = LWFailureLimit;
    _transfers = NSMutableDictionary.new;
    _waiting = NSMutableArray.new;
    return self;
}

/**
 Compresses a downsampled frame once on a worker. The original response never enters compact storage.
 @param image The display image for one pixel limit.
 @returns JPEG for an opaque frame, PNG for alpha, or `nil` if encoding fails.
 */
- (NSData *)encodeThumbnail:(UIImage *)image {
    switch (CGImageGetAlphaInfo(image.CGImage)) {
        case kCGImageAlphaNone:
        case kCGImageAlphaNoneSkipFirst:
        case kCGImageAlphaNoneSkipLast:
            return UIImageJPEGRepresentation(image, LWThumbnailQuality);
        default:
            return UIImagePNGRepresentation(image);
    }
}

/**
 Builds the temporary display image on the encoding worker using only the compact bytes.
 @param data Newly compressed frame for one pixel limit.
 @returns A lazy image with decoded caching disabled, or `nil` for invalid or oversized bytes.
 */
- (UIImage *)previewForThumbnail:(NSData *)data {
    if (!data.length || data.length > LWThumbnailEntryBytes) return nil;
    /// Defer rendering and keep the decoded working set in the separate image cache.
    NSDictionary *options = @{(__bridge NSString *)kCGImageSourceShouldCache: @NO,
                              (__bridge NSString *)kCGImageSourceShouldCacheImmediately: @NO};
    CGImageSourceRef source = CGImageSourceCreateWithData((__bridge CFDataRef)data, (__bridge CFDictionaryRef)options);
    if (!source) return nil;
    CGImageRef frame = CGImageSourceCreateImageAtIndex(source, 0, (__bridge CFDictionaryRef)options);
    CFRelease(source);
    if (!frame) return nil;
    UIImage *preview = [UIImage imageWithCGImage:frame];
    CGImageRelease(frame);
    return preview;
}

/**
 Removes an evicted or unreadable entry from both indexes.
 @param key Source URL and physical pixel limit. A missing entry costs zero bytes.
 */
- (void)removeThumbnailForKey:(NSArray *)key {
    _thumbnailBytes -= _thumbnails[key].data.length;
    [_thumbnails removeObjectForKey:key];
    [_recency removeObject:key];
}

/**
 Makes room before inserting a thumbnail so even transient cache contents fit the payload budget.
 @param data Newly encoded image. Empty and oversized results are skipped.
 @param preview Lazy image backed by these bytes, absent for synthetic payloads.
 @param key Source URL and physical pixel limit.
 */
- (void)storeThumbnail:(NSData *)data preview:(UIImage *)preview forKey:(NSArray *)key {
    if (!data.length || data.length > LWThumbnailEntryBytes) return;
    [self removeThumbnailForKey:key];
    while (_thumbnailBytes + data.length > LWThumbnailBytes || _recency.count >= LWThumbnailCount) {
        [self removeThumbnailForKey:_recency.firstObject];
    }
    /// The preview must always describe the exact bytes used for restoration.
    LWArtworkThumbnail *thumbnail = LWArtworkThumbnail.new;
    thumbnail.data = data;
    thumbnail.preview = preview;
    _thumbnails[key] = thumbnail;
    [_recency addObject:key];
    _thumbnailBytes += data.length;
}

/**
 Promotes a compact entry only when a consumer requests its bytes.
 @param key Source URL and physical pixel limit.
 @returns The encoded thumbnail or `nil` after eviction.
 */
- (NSData *)thumbnailForKey:(NSArray *)key {
    /// A candidate probe alone must not change eviction order.
    NSData *data = _thumbnails[key].data;
    if (data) {
        [_recency removeObject:key];
        [_recency addObject:key];
    }
    return data;
}

- (BOOL)hasThumbnailForURL:(NSURL *)url pixels:(NSUInteger)pixels {
    /// A running restore may still own the bytes after eviction.
    NSArray *key = @[url, @(pixels)];
    return _thumbnails[key] || _restores[key];
}

/**
 Publishes an exact hit and a weak preview together on the main queue.
 @param image Decoded thumbnail from either the original or compact bytes.
 @param url Source shared by all sizes.
 @param pixels Requested edge, which may exceed the original dimensions.
 */
- (void)cacheImage:(UIImage *)image url:(NSURL *)url pixels:(NSUInteger)pixels {
    /// Row alignment contributes to the actual decoded cost.
    NSUInteger cost = CGImageGetBytesPerRow(image.CGImage) * CGImageGetHeight(image.CGImage);
    [_images setObject:image forKey:@[url, @(pixels)] cost:cost];
    [_previews setObject:image forKey:url];
}

- (UIImage *)imageForSources:(NSArray<NSURL *> *)sources pixels:(NSUInteger)pixels {
    for (NSURL *url in sources) {
        /// An available fallback is preferable to a new attempt at the original.
        UIImage *image = [_images objectForKey:@[url, @(pixels)]];
        if (image) {
            LWArtworkCount(hit);
            return image;
        }
    }
    return nil;
}

- (UIImage *)previewForSources:(NSArray<NSURL *> *)sources {
    for (NSURL *url in sources) {
        /// Weak lookup cannot extend an evicted image's lifetime beyond the visible view.
        UIImage *image = [_previews objectForKey:url];
        if (image) {
            LWArtworkCount(hit);
            return image;
        }
    }
    return nil;
}

- (BOOL)failedURL:(NSURL *)url revision:(NSUInteger)revision {
    return [[_failures objectForKey:url] isEqual:@(revision)];
}

- (LWArtworkRequest *)loadURL:(NSURL *)url pixels:(NSUInteger)pixels revision:(NSUInteger)revision
                     prefetch:(BOOL)prefetch completion:(void (^)(UIImage *))completion {
    /// Each consumer cancels independently, including while its URL is queued.
    LWArtworkRequest *request = LWArtworkRequest.new;
    request.revision = revision;
    request.pixels = pixels;
    request.delivery = completion;
    request.prefetch = prefetch;
    [self enqueueRequest:request forURL:url];
    return request;
}

/**
 Resolves an exact size before joining the HTTP scheduler. A damaged thumbnail is a local miss.
 @param request Active subscription, including its latest catalog revision.
 @param url Original or fallback selected by the binding.
 */
- (void)enqueueRequest:(LWArtworkRequest *)request forURL:(NSURL *)url {
    /// A fallback may have completed while the primary was pending.
    UIImage *cached = [self imageForSources:@[url] pixels:request.pixels];
    if (cached) {
        [request finishWithImage:cached];
        return;
    }
    if ([self restoreRequest:request forURL:url]) return;
    if ([self failedURL:url revision:request.revision]) {
        [request finishWithImage:nil];
        return;
    }
    /// A URL identifies encoded bytes independently of output size.
    LWArtworkTransfer *transfer = _transfers[url];
    if (transfer) {
        LWArtworkCount(join);
    } else {
        transfer = LWArtworkTransfer.new;
        transfer.url = url;
        transfer.requests = NSMutableArray.new;
        _transfers[url] = transfer;
        [_waiting addObject:transfer];
    }
    [transfer.requests addObject:request];
    if (!request.prefetch && !transfer.visible) {
        transfer.visible = YES;
        transfer.operation.queuePriority = NSOperationQueuePriorityNormal;
        if (transfer.task) transfer.task.priority = NSURLSessionTaskPriorityHigh;
        else {
            [_waiting removeObjectIdenticalTo:transfer];
            [_waiting insertObject:transfer atIndex:0];
        }
    }
    /// The transfer owns consumers only until delivery or cancellation.
    __weak LWArtworkTransfer *weakTransfer = transfer;
    __weak LWArtworkRequest *weakRequest = request;
    __weak typeof(self) weakSelf = self;
    request.detach = ^{ [weakSelf detach:weakRequest from:weakTransfer]; };
    [self schedule];
}

/**
 Coalesces compact decodes independently of HTTP work for other sizes.
 @param request Consumer to attach to the local operation.
 @param url Source selected by the binding.
 @returns Whether a pending or new restore owns the subscription.
 */
- (BOOL)restoreRequest:(LWArtworkRequest *)request forURL:(NSURL *)url {
    /// Only the exact size can replace a full source request.
    NSUInteger pixels = request.pixels;
    NSArray *key = @[url, @(pixels)];
    LWArtworkTransfer *restore = _restores[key];
    if (restore) {
        LWArtworkCount(join);
        if (!request.prefetch) restore.operation.queuePriority = NSOperationQueuePriorityHigh;
    } else {
        /// Waiting operations must not keep evicted entries alive outside the byte budget.
        __weak NSData *bytes = [self thumbnailForKey:key];
        if (!bytes) return NO;
        restore = LWArtworkTransfer.new;
        restore.url = url;
        restore.requests = NSMutableArray.new;
        _restores[key] = restore;
        /// A local hit needs only one decode, even when a visible cell joins its prefetch.
        NSBlockOperation *operation = [NSBlockOperation blockOperationWithBlock:^{
            UIImage *image = LWDecodeArtwork(bytes, pixels);
            dispatch_async(dispatch_get_main_queue(), ^{
                if (self->_restores[key] != restore) return;
                [self->_restores removeObjectForKey:key];
                if (image) {
                    [self cacheImage:image url:url pixels:pixels];
                    LWArtworkCount(thumbnailHit);
                } else {
                    [self removeThumbnailForKey:key];
                }
                for (LWArtworkRequest *consumer in restore.requests) {
                    if (!consumer.delivery) continue;
                    if (image) [consumer finishWithImage:image];
                    else [self enqueueRequest:consumer forURL:url];
                }
            });
        }];
        operation.queuePriority = request.prefetch ? NSOperationQueuePriorityLow : NSOperationQueuePriorityHigh;
        restore.operation = operation;
        [_workers addOperation:operation];
    }
    /// A visible subscriber can also join a restore that began as a prefetch.
    if (!request.prefetch) request.thumbnailPreview = _thumbnails[key].preview;
    [restore.requests addObject:request];
    /// The final cancellation invalidates even a result already queued for publication.
    __weak typeof(self) weakSelf = self;
    __weak LWArtworkRequest *weakRequest = request;
    __weak LWArtworkTransfer *weakRestore = restore;
    request.detach = ^{
        LWArtworkLoader *loader = weakSelf;
        LWArtworkTransfer *current = weakRestore;
        if (!loader || !current || loader->_restores[key] != current) return;
        [current.requests removeObjectIdenticalTo:weakRequest];
        if (current.requests.count) return;
        [loader->_restores removeObjectForKey:key];
        [current.operation cancel];
    };
    return YES;
}

/**
 Stops speculative or queued work once the last subscriber leaves.
 @param request Consumer that no longer needs delivery.
 @param transfer Matching transfer, possibly already completed.
 */
- (void)detach:(LWArtworkRequest *)request from:(LWArtworkTransfer *)transfer {
    if (!transfer || _transfers[transfer.url] != transfer) return;
    if (transfer.task && transfer.visible) return;
    [transfer.requests removeObjectIdenticalTo:request];
    if (transfer.requests.count) return;
    if (transfer.receivedBody) {
        /// The complete response keeps its slot and remains available to a new subscriber.
        transfer.detachedPixels = request.pixels;
        return;
    }
    [_transfers removeObjectForKey:transfer.url];
    [_waiting removeObjectIdenticalTo:transfer];
    /// A canceled task without a complete body cannot supply a later subscription.
    if (transfer.decoding) return;
    if (transfer.task) {
        [transfer.task cancel];
        _active--;
        /// Let UIKit withdraw the rest of the batch before filling the vacated slot.
        if (_waiting.count) dispatch_async(dispatch_get_main_queue(), ^{ [self schedule]; });
    }
}

/**
 Builds the same disk-only HTTP cache in every configuration. If the directory is unavailable, disable HTTP caching.
 @param root The app's caches directory or a private temporary directory in tests. May be `nil`.
 @returns A session configuration that leaves the shared cache, cookies and credentials untouched.
 */
+ (NSURLSessionConfiguration *)configurationWithCacheRoot:(nullable NSURL *)root {
    /// Replace the default shared cache even if no private directory can be created.
    NSURLSessionConfiguration *configuration = NSURLSessionConfiguration.defaultSessionConfiguration;
    configuration.HTTPCookieStorage = nil;
    configuration.URLCredentialStorage = nil;
    configuration.requestCachePolicy = NSURLRequestUseProtocolCachePolicy;
    configuration.URLCache = nil;
    /// Passing `nil` to the cache initializer would select the default directory.
    NSURL *directory = [root URLByAppendingPathComponent:LWArtworkCacheFolder isDirectory:YES];
    if (directory && [NSFileManager.defaultManager createDirectoryAtURL:directory withIntermediateDirectories:YES attributes:nil error:nil]) {
        configuration.URLCache = [[NSURLCache alloc] initWithMemoryCapacity:0 diskCapacity:LWArtworkDiskBytes directoryURL:directory];
    }
    return configuration;
}

/**
 Respects HTTP freshness except when a new catalog retries a previously failed source.
 @param url Validated artwork URL for the scheduled transfer.
 @returns A request that bypasses cached errors only for the affected source.
 */
- (NSURLRequest *)requestForURL:(NSURL *)url {
    /// A corrupt image or an HTTP error may itself have a long cache lifetime.
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url];
    if ([_failures objectForKey:url]) request.cachePolicy = NSURLRequestReloadIgnoringLocalCacheData;
    return request;
}

/**
 Creates a suspended task in the artwork session. Tests supply a local transport here.
 @param url Original HTTPS source.
 @param completion Receives encoded bytes or `nil` for a failed or incomplete response.
 @returns A task to prioritize and resume once a slot is available.
 */
- (NSURLSessionDataTask *)taskForURL:(NSURL *)url completion:(void (^)(NSData *))completion {
    /// The session and its disk cache outlive individual views and catalog revisions.
    static NSURLSession *session;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        /// The app container owns the cache. The test configuration supplies a separate root.
        NSURL *root = [NSFileManager.defaultManager URLsForDirectory:NSCachesDirectory inDomains:NSUserDomainMask].firstObject;
        NSURLSessionConfiguration *configuration = [LWArtworkLoader configurationWithCacheRoot:root];
#if DEBUG && TARGET_OS_IOS && !TARGET_OS_SIMULATOR
        session = [NSURLSession sessionWithConfiguration:configuration delegate:LWArtworkMetrics.shared delegateQueue:nil];
#else
        session = [NSURLSession sessionWithConfiguration:configuration];
#endif
    });
    return [session dataTaskWithRequest:[self requestForURL:url] completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        /// A server can return an image as its error page.
        BOOL success = !error && [response isKindOfClass:NSHTTPURLResponse.class] && [(NSHTTPURLResponse *)response statusCode] == LWArtworkOK;
        completion(success ? data : nil);
    }];
}

/// Start only work that still has consumers. Promotion moves an existing task ahead of prefetch.
- (void)schedule {
    while (_waiting.count && _active < LWTransferLimit) {
        /// The first queued item is always eligible before the ones following it.
        LWArtworkTransfer *transfer = _waiting.firstObject;
        if (!transfer.visible && _active >= LWPrefetchLimit) break;
        [_waiting removeObjectAtIndex:0];
        _active++;
        /// Cancellation can release the transfer before its session acknowledges it.
        __weak LWArtworkTransfer *weakTransfer = transfer;
        transfer.task = [self taskForURL:transfer.url completion:^(NSData *data) {
            /// Mark completion before UIKit can withdraw the prefetch during the main queue handoff.
            LWArtworkTransfer *completed = weakTransfer;
            if (!completed) return;
            completed.receivedBody = data != nil;
            dispatch_async(dispatch_get_main_queue(), ^{ [self decode:data forTransfer:completed]; });
        }];
        transfer.task.priority = transfer.visible ? NSURLSessionTaskPriorityHigh : NSURLSessionTaskPriorityLow;
        [transfer.task resume];
    }
}

/**
 Releases a slot after the final decode, including when the last prefetch left during decoding.
 @param transfer Finished work. A replacement for the same URL keeps its own slot and subscribers.
 */
- (void)finishDecodeForTransfer:(LWArtworkTransfer *)transfer {
    if (_transfers[transfer.url] == transfer) [_transfers removeObjectForKey:transfer.url];
    _active--;
    [self schedule];
}

/**
 Delivers one size before compression and picks up late subscribers if the decoded entry disappears during encoding.
 @param image Displayable image, or `nil` if the response failed for all sizes.
 @param pixels Physical edge of the current decode.
 @param transfer Current HTTP transfer on the main queue.
 */
- (void)finishRequestsForTransfer:(LWArtworkTransfer *)transfer image:(UIImage *)image pixels:(NSUInteger)pixels {
    /// With no matching subscriber, only the compact copy may survive. A join during encoding can still publish.
    BOOL published = NO;
    for (LWArtworkRequest *request in transfer.requests.copy) {
        if (image && request.pixels != pixels) continue;
        if (image && !published) {
            [self cacheImage:image url:transfer.url pixels:pixels];
            [_failures removeObjectForKey:transfer.url];
            published = YES;
        }
        if (!image) [_failures setObject:@(request.revision) forKey:transfer.url];
        [transfer.requests removeObjectIdenticalTo:request];
        [request finishWithImage:image];
    }
}

/**
 Decodes one size at a time so consumers joining during a decode can reuse the same bytes.
 @param data Encoded response, absent on failure.
 @param transfer A completed task can lose its final subscriber before this handoff.
 */
- (void)decode:(NSData *)data forTransfer:(LWArtworkTransfer *)transfer {
    if (_transfers[transfer.url] != transfer) return;
    transfer.decoding = YES;
    /// A new subscriber takes precedence over the detached prefetch's size.
    NSUInteger pixels = transfer.requests.firstObject.pixels ?: transfer.detachedPixels;
    NSBlockOperation *operation = [NSBlockOperation blockOperationWithBlock:^{
        /// Only the downsampled image reaches the encoder. Compression shares the transfer's bounded lifetime.
        UIImage *image = LWDecodeArtwork(data, pixels);
        if (image) {
            /// A visible cover can appear while its compact copy is still being encoded.
            dispatch_async(dispatch_get_main_queue(), ^{
                if (self->_transfers[transfer.url] != transfer) return;
                [self finishRequestsForTransfer:transfer image:image pixels:pixels];
            });
        }
        /// The slot stays occupied until both publications finish in order on the main queue.
        NSData *thumbnail = image ? [self encodeThumbnail:image] : nil;
        UIImage *preview = [self previewForThumbnail:thumbnail];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (self->_transfers[transfer.url] != transfer) {
                [self finishDecodeForTransfer:transfer];
                return;
            }
            if (preview) [self storeThumbnail:thumbnail preview:preview forKey:@[transfer.url, @(pixels)]];
            /// A failed response or a late arrival may still have subscribers for this size.
            if (transfer.requests.count) [self finishRequestsForTransfer:transfer image:image pixels:pixels];
            if (transfer.requests.count) {
                [self decode:data forTransfer:transfer];
                return;
            }
            [self finishDecodeForTransfer:transfer];
        });
    }];
    operation.queuePriority = transfer.visible ? NSOperationQueuePriorityNormal : NSOperationQueuePriorityLow;
    transfer.operation = operation;
    [_workers addOperation:operation];
}
@end
