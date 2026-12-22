#import "LWArtworkLoader.h"
#import "LWArtworkMetrics.h"
#import <ImageIO/ImageIO.h>

/// The decoded working set is charged by actual row stride, including padding.
static const NSUInteger LWArtworkBytes = 32 * 1024 * 1024;
/// Encoded originals share one disk budget across thumbnail sizes. Only decoded covers use the RAM cache.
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
 @param data Encoded response from a successful request.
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

/// A source has one transfer, even if a detail view joins a pending thumbnail.
@interface LWArtworkTransfer : NSObject
/// Original URL is stable across redirects and cell reuse.
@property (nonatomic, strong) NSURL *url;
/// Consumers waiting for this URL, initially empty.
@property (nonatomic, strong) NSMutableArray<LWArtworkRequest *> *requests;
/// Absent until a transfer slot becomes available.
@property (nonatomic, strong) NSURLSessionDataTask *task;
/// A started visible transfer may finish warming the cache after its view leaves.
@property (nonatomic) BOOL visible;
/// Once decoding starts, the worker owns the slot through the last requested size.
@property (nonatomic) BOOL decoding;
@end
@implementation LWArtworkTransfer
@end

/// Only the loader changes subscriptions, on the main queue.
@interface LWArtworkRequest ()
/// Requested size determines which consumers share one decode.
@property (nonatomic) NSUInteger pixels;
/// Clearing delivery disconnects the view without losing a started decode.
@property (nonatomic, copy) void (^delivery)(UIImage *);
/// Detaches this subscription at most once. Never retains the transfer.
@property (nonatomic, copy) dispatch_block_t detach;
@end
@implementation LWArtworkRequest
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
    _previews = NSMapTable.strongToWeakObjectsMapTable;
    _failures = NSCache.new;
    _failures.countLimit = LWFailureLimit;
    _transfers = NSMutableDictionary.new;
    _waiting = NSMutableArray.new;
    return self;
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
    /// A fallback may have completed while the primary was pending.
    UIImage *cached = [self imageForSources:@[url] pixels:pixels];
    if (cached || [self failedURL:url revision:revision]) {
        completion(cached);
        request.delivery = nil;
        return request;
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
    if (!prefetch && !transfer.visible) {
        transfer.visible = YES;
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
    return request;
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
    [_transfers removeObjectForKey:transfer.url];
    [_waiting removeObjectIdenticalTo:transfer];
    /// Detach the URL immediately so a replacement cannot join the canceled decode.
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
            dispatch_async(dispatch_get_main_queue(), ^{ [self decode:data forTransfer:weakTransfer]; });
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
 Decodes one size at a time so consumers joining during a decode can reuse the same bytes.
 @param data Encoded response, absent on failure.
 @param transfer Still-current transfer, or `nil` after cancellation.
 */
- (void)decode:(NSData *)data forTransfer:(LWArtworkTransfer *)transfer {
    if (!transfer || _transfers[transfer.url] != transfer) return;
    transfer.decoding = YES;
    /// Capture the size on the main queue before starting background work.
    NSUInteger pixels = transfer.requests.firstObject.pixels;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        /// No view state crosses the queue boundary.
        UIImage *image = LWDecodeArtwork(data, pixels);
        dispatch_async(dispatch_get_main_queue(), ^{
            if (self->_transfers[transfer.url] != transfer) {
                [self finishDecodeForTransfer:transfer];
                return;
            }
            if (image) {
                /// Include row alignment in the decoded memory estimate.
                NSUInteger cost = CGImageGetBytesPerRow(image.CGImage) * CGImageGetHeight(image.CGImage);
                [self->_images setObject:image forKey:@[transfer.url, @(pixels)] cost:cost];
                [self->_previews setObject:image forKey:transfer.url];
                [self->_failures removeObjectForKey:transfer.url];
            }
            for (LWArtworkRequest *request in transfer.requests.copy) {
                if (image && request.pixels != pixels) continue;
                if (!image) [self->_failures setObject:@(request.revision) forKey:transfer.url];
                [transfer.requests removeObjectIdenticalTo:request];
                request.detach = nil;
                if (request.delivery) request.delivery(image);
                request.delivery = nil;
            }
            if (transfer.requests.count) {
                [self decode:data forTransfer:transfer];
                return;
            }
            [self finishDecodeForTransfer:transfer];
        });
    });
}
@end
