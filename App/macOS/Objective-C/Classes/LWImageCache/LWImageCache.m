//
//  Created by Frank Gregor on 24/02/2017.
//  Copyright © 2017 LAYERED. All rights reserved.
//

#import "LWImageCache.h"
#import "LWChannel.h"
#import "LWWebLoader.h"
#import "PlayableMac-Swift.h"

@import ImageIO;

// The bytes are kept by the system's own HTTP cache, which is what these two size. Measured against
// the covers on the staging server: one is about a megabyte, so this holds a few hundred of them.
static const NSUInteger kURLCacheMemoryCapacity = 16 * 1024 * 1024;
static const NSUInteger kURLCacheDiskCapacity = 512 * 1024 * 1024;

// Decoded images, which is the expensive tier. Large enough for every cover the grid shows, because a
// cover that falls out is shown as the placeholder until it has been decoded again. Decoded at the size
// the grid draws them, the covers on staging came to about 109 MB on 2026-10-06, and the rest is room for
// the larger versions of the podcasts somebody opens. macOS empties an NSCache under memory pressure on
// its own, so this only keeps it from growing without limit in the meantime.
static const NSUInteger kMemoryCacheCostLimit = 128 * 1024 * 1024;

// Covers are decoded for a Retina screen. On a screen with one pixel to the point that is twice as many
// as needed each way, and asking the screen instead would mean asking AppKit on the queues covers are
// fetched on.
static const CGFloat kCoverPixelsPerPoint = 2.0;

// What an image loaded by its address is brought down to. That image is the account picture, which
// Gravatar sends at 96 pixels, so this only guards against a server sending something far larger.
static const CGFloat kLargestImageByAddressInPixels = 512.0;

// The largest cover of a feed, as a file and unpacked. Podcast directories ask for 3000 pixels at the most,
// and a small file can unpack to far more than any memory holds.
static const NSUInteger kLargestFeedCover = 20 * 1024 * 1024;
static const double kMostPixelsOfFeedCover = 100e6;


/**
 What a single fetch answers with.

 @param image     The decoded image, or nil where the request failed or its bytes are not an image.
 @param wasCached Whether the bytes came out of the HTTP cache rather than off the network.
 */
typedef void (^LWImageFetchCompletion)(NSImage *_Nullable image, BOOL wasCached);


// What the categories below reach for. Private to this file, because nothing outside it decodes or
// keeps an image.
@interface LWImageCache (Private)
- (NSImage *_Nullable)imageFromData:(NSData *)data decodedAt:(CGFloat)pixelEdge;
- (void)keepImage:(NSImage *)image forKey:(NSString *)imageKey;
@end

@interface NSImage (CoverFetching)
/// How many pixels a cover needs that is drawn at an edge in points.
+ (CGFloat)pixelEdgeForPointEdge:(CGFloat)pointEdge;
+ (NSURLSession *)coverSession;

/**
 Hands the caller what memory holds under a key, or the placeholder where it holds nothing.

 Always on the main queue and always first, so a cover scrolling back into view is there rather than the
 placeholder, and a reused view drops whatever it showed before.

 @return YES where memory held the image, and nothing more needs fetching.
 */
+ (BOOL)answerFromMemoryForKey:(NSString *)imageKey placeholderImage:(NSImage *)placeholderImage prefetchHandler:(LWImageAsyncPrefetchHandler)prefetchHandler;

/**
 Fetches one image, decodes it, and keeps it in memory under a key.

 @param pixelEdge  The longest edge the image is decoded to, in pixels. A smaller image keeps its size.
 @param completion Called on the session's queue, with nil where the request failed or the bytes are not
                   an image.
 */
+ (void)fetchImageAtURL:(NSURL *)imageURL keepingItUnder:(NSString *)imageKey decodedAt:(CGFloat)pixelEdge completion:(LWImageFetchCompletion)completion;
@end


// MARK: - NSImage+AsyncLoading

@implementation NSImage (AsyncLoading)

+ (void)loadFromURL:(NSURL *_Nonnull)imageURL placeholderImage:(NSImage *_Nonnull)placeholderImage prefetchHandler:(nonnull LWImageAsyncPrefetchHandler)prefetchHandler fetchCompletion:(nonnull LWImageAsyncLoadCompletion)fetchCompletion {
    NSParameterAssert(imageURL != nil);

    let imageKey = imageURL.absoluteString;
    if ([self answerFromMemoryForKey:imageKey placeholderImage:placeholderImage prefetchHandler:prefetchHandler]) {
        return;
    }

    [self fetchImageAtURL:imageURL keepingItUnder:imageKey decodedAt:kLargestImageByAddressInPixels completion:^(NSImage *image, BOOL wasCached) {
        if (!image) {
            return;
        }

        dispatch_async(dispatch_get_main_queue(), ^{
            fetchCompletion(image, wasCached);
        });
    }];
}

@end


// MARK: - NSImage+ChannelCover

@implementation NSImage (ChannelCover)

+ (void)loadCoverOfChannel:(LWChannel *_Nonnull)channel drawnAt:(CGFloat)pointEdge placeholderImage:(NSImage *_Nonnull)placeholderImage prefetchHandler:(nonnull LWImageAsyncPrefetchHandler)prefetchHandler fetchCompletion:(nonnull LWImageAsyncLoadCompletion)fetchCompletion {
    NSParameterAssert(channel != nil);

    let pixelEdge = [self pixelEdgeForPointEdge:pointEdge];
    let imageKey = [self coverKeyOfChannel:channel decodedAt:pixelEdge];
    if ([self answerFromMemoryForKey:imageKey placeholderImage:placeholderImage prefetchHandler:prefetchHandler]) {
        return;
    }

    [self fetchCoverOfChannel:channel keepingItUnder:imageKey decodedAt:pixelEdge completion:^(NSImage *image, BOOL wasCached) {
        if (!image) {
            return;
        }

        dispatch_async(dispatch_get_main_queue(), ^{
            fetchCompletion(image, wasCached);
        });
    }];
}

+ (NSString *_Nonnull)keyOfCoverOfChannel:(LWChannel *_Nonnull)channel drawnAt:(CGFloat)pointEdge {
    return [self coverKeyOfChannel:channel decodedAt:[self pixelEdgeForPointEdge:pointEdge]];
}

+ (CGFloat)pixelEdgeForPointEdge:(CGFloat)pointEdge {
    return ceil(pointEdge * kCoverPixelsPerPoint);
}

// One channel's cover in memory at one size, whichever source it came from. Both addresses it may come from
// are part of it, because a new cover arrives under a new address in either place, and the cover kept
// under the old key would otherwise outlive it for the rest of the session. The feed's is the one last
// known, which a lookup in the background replaces when the feed names a new one.
+ (NSString *)coverKeyOfChannel:(LWChannel *)channel decodedAt:(CGFloat)pixelEdge {
    let feedCover = (channel.feedURL ? [LWFeedCoverResolver.shared knownCoverForFeed:channel.feedURL] : nil);

    return [NSString stringWithFormat:@"cover %@ %@ %@ %.0f", channel.channelId, feedCover.absoluteString ?: @"",
            channel.coverartThumbnail200URL.absoluteString ?: @"", pixelEdge];
}

/**
 A channel's cover from the best place that answers.

 The feed comes first, because podcasters keep their cover current there and rarely return to StudioLink
 once a stream is set up (#131). StudioLink's cover follows, for the podcasts whose feed names none, does
 not answer in time, or names a picture that will not load.

 A cover that is already on its way is not requested twice. Everybody who asks for it gets the same answer.

 @param pixelEdge  The longest edge the cover is decoded to.
 @param completion Called once, on whatever queue the last request finished on, with nil where no source
                   answered with an image.
 */
+ (void)fetchCoverOfChannel:(LWChannel *)channel keepingItUnder:(NSString *)imageKey decodedAt:(CGFloat)pixelEdge completion:(LWImageFetchCompletion)answer {
    static NSMutableDictionary<NSString *, NSMutableArray<LWImageFetchCompletion> *> *waiting = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{ waiting = NSMutableDictionary.new; });

    @synchronized (waiting) {
        if (waiting[imageKey]) {
            [waiting[imageKey] addObject:answer];
            return;
        }
        waiting[imageKey] = [NSMutableArray arrayWithObject:answer];
    }

    LWImageFetchCompletion completion = ^(NSImage *image, BOOL wasCached) {
        NSArray<LWImageFetchCompletion> *answers = nil;
        @synchronized (waiting) {
            answers = waiting[imageKey];
            waiting[imageKey] = nil;
        }
        for (LWImageFetchCompletion next in answers) next(image, wasCached);
    };

    let fetchStudioLinkCover = ^{
        [self fetchStudioLinkCoverOfChannel:channel keepingItUnder:imageKey decodedAt:pixelEdge completion:completion];
    };

    if (!channel.feedURL) {
        fetchStudioLinkCover();
        return;
    }

    [LWFeedCoverResolver.shared coverForFeed:channel.feedURL completionHandler:^(NSURL *feedCover) {
        if (!feedCover) {
            fetchStudioLinkCover();
            return;
        }

        [self fetchImageAtURL:feedCover keepingItUnder:imageKey decodedAt:pixelEdge completion:^(NSImage *image, BOOL wasCached) {
            if (image) {
                completion(image, wasCached);
                return;
            }

            fetchStudioLinkCover();
        }];
    }];
}

/**
 StudioLink's cover, as the backend's thumbnail, or as the original where the thumbnail looks as though its
 transparency turned black.

 The backend's 200 pixel thumbnails are JPEGs, so a cover with transparent areas arrives black there (#132).
 Every original that could hold transparency would come to 196 MB against 11 MB for all thumbnails, so an
 original is fetched only where it is not a JPEG and the thumbnail is mostly black. On production that is
 41 covers. The thumbnail stays where the original does not load.

 @param pixelEdge  The longest edge the cover is decoded to.
 @param completion Called once, on whatever queue the last request finished on, with nil where neither
                   the thumbnail nor the original answered with an image.
 */
+ (void)fetchStudioLinkCoverOfChannel:(LWChannel *)channel keepingItUnder:(NSString *)imageKey decodedAt:(CGFloat)pixelEdge completion:(LWImageFetchCompletion)completion {
    let thumbnailURL = channel.coverartThumbnail200URL;
    if (!thumbnailURL) {
        completion(nil, NO);
        return;
    }

    [self fetchImageAtURL:thumbnailURL keepingItUnder:imageKey decodedAt:pixelEdge completion:^(NSImage *thumbnail, BOOL thumbnailWasCached) {
        let original = [self originalThatMayHoldTransparencyOfChannel:channel];
        let decoded = [thumbnail CGImageForProposedRect:NULL context:nil hints:nil];

        if (!original || !decoded || ![LWCoverTransparency mayHaveLostTransparency:decoded]) {
            completion(thumbnail, thumbnailWasCached);
            return;
        }

        // A failed original stores nothing, so memory keeps the thumbnail it already holds.
        [self fetchImageAtURL:original keepingItUnder:imageKey decodedAt:pixelEdge completion:^(NSImage *image, BOOL wasCached) {
            completion(image ?: thumbnail, (image ? wasCached : thumbnailWasCached));
        }];
    }];
}

// A JPEG holds no transparency, so its original has nothing the thumbnail lost.
+ (nullable NSURL *)originalThatMayHoldTransparencyOfChannel:(LWChannel *)channel {
    let original = channel.coverartURL;
    let extension = original.pathExtension.lowercaseString;

    if ([extension isEqualToString:@"jpeg"] || [extension isEqualToString:@"jpg"]) {
        return nil;
    }

    return original;
}

@end


// MARK: - NSImage+CoverFetching

@implementation NSImage (CoverFetching)

// One session for every cover, so they share a cache. The default configuration already caches, and the
// two capacities are set here because the shared cache is small and shared with everything else.
+ (NSURLSession *)coverSession {
    static dispatch_once_t onceToken;
    static NSURLSession *_session = nil;

    dispatch_once(&onceToken, ^{
        let configuration = NSURLSessionConfiguration.defaultSessionConfiguration;
        configuration.URLCache = [[NSURLCache alloc] initWithMemoryCapacity:kURLCacheMemoryCapacity
                                                              diskCapacity:kURLCacheDiskCapacity
                                                              directoryURL:nil];
        // What the server says. Podlive's own storage gives its covers a year of freshness, so a second
        // launch asks nothing there. A changed cover is noticed all the same, because the backend stores
        // every new cover under a new address. A feed's cover is kept for as long as its host allows.
        configuration.requestCachePolicy = NSURLRequestUseProtocolCachePolicy;

        _session = [NSURLSession sessionWithConfiguration:configuration];
    });

    return _session;
}

+ (BOOL)answerFromMemoryForKey:(NSString *)imageKey placeholderImage:(NSImage *)placeholderImage prefetchHandler:(LWImageAsyncPrefetchHandler)prefetchHandler {
    let memoryImage = [LWImageCache.sharedInstance cachedImageInMemoryForKey:imageKey];

    dispatch_async(dispatch_get_main_queue(), ^{
        prefetchHandler(memoryImage ?: placeholderImage);
    });

    return (memoryImage != nil);
}

+ (void)fetchImageAtURL:(NSURL *)imageURL keepingItUnder:(NSString *)imageKey decodedAt:(CGFloat)pixelEdge completion:(LWImageFetchCompletion)completion {
    let request = [NSURLRequest requestWithURL:imageURL];

    // Whether this came off the disk or the network is what the caller is told, and the session knows:
    // a response it answered from its own cache is already stored for this request.
    let wasCached = ([NSImage.coverSession.configuration.URLCache cachedResponseForRequest:request] != nil);

    let task = [NSImage.coverSession dataTaskWithRequest:request
                                       completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        let imageCache = LWImageCache.sharedInstance;
        let image = [imageCache imageFromData:data decodedAt:pixelEdge];
        if (image) {
            [imageCache keepImage:image forKey:imageKey];
        }

        completion(image, wasCached);
    }];
    [task resume];
}

@end


// MARK: - LWImageCache

@interface LWImageCache ()
@property (nonatomic, strong) NSCache<NSString *, NSImage *> *memoryCache;
@end

@implementation LWImageCache {
    // Who waits for which cover of a feed. Main thread only.
    NSMutableDictionary<NSString *, NSMutableArray<void (^)(NSImage *)> *> *_waiting;
}

LW_SINGLETON(sharedInstance)

- (instancetype)initSingleton {
    self = [super init];
    if (!self) return nil;

    _memoryCache = NSCache.new;
    _memoryCache.totalCostLimit = kMemoryCacheCostLimit;

    return self;
}

// MARK: - API

- (NSImage *_Nullable)cachedImageInMemoryForKey:(NSString *_Nonnull)imageKey {
    NSParameterAssert(imageKey != nil);
    return [self.memoryCache objectForKey:imageKey];
}

// MARK: - Covers named by a feed

- (LWWebLoader *)feedCoverLoader {
    if (!_feedCoverLoader) {
        let configuration = LWWebLoader.configuration;
        configuration.URLCache = NSImage.coverSession.configuration.URLCache;
        configuration.requestCachePolicy = NSURLRequestUseProtocolCachePolicy;
        _feedCoverLoader = [[LWWebLoader alloc] initWithConfiguration:configuration isLocal:nil];
    }
    return _feedCoverLoader;
}

- (NSString *)keyOfFeedCover:(NSURL *)address drawnAt:(CGFloat)pointEdge {
    return [NSString stringWithFormat:@"feed cover %@ %.0f", address.absoluteString, [NSImage pixelEdgeForPointEdge:pointEdge]];
}

- (void)loadFeedCover:(NSURL *)address drawnAt:(CGFloat)pointEdge completion:(void (^)(NSImage *))completion {
    let key = [self keyOfFeedCover:address drawnAt:pointEdge];
    let known = [self cachedImageInMemoryForKey:key];
    if (known) {
        dispatch_async(dispatch_get_main_queue(), ^{ completion(known); });
        return;
    }
    if (!_waiting) _waiting = NSMutableDictionary.new;
    if (_waiting[key]) {
        [_waiting[key] addObject:completion];
        return;
    }
    _waiting[key] = [NSMutableArray arrayWithObject:completion];

    [self.feedCoverLoader loadAddress:address etag:nil modified:nil largest:kLargestFeedCover completion:^(LWWebFile *file, NSError *error) {
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
            let image = [LWImageCache isOfBelievableSize:file.data] ? [self imageFromData:file.data decodedAt:[NSImage pixelEdgeForPointEdge:pointEdge]] : nil;
            [self keepImage:image forKey:key];
            dispatch_async(dispatch_get_main_queue(), ^{
                NSArray<void (^)(NSImage *)> *answers = self->_waiting[key];
                self->_waiting[key] = nil;
                for (void (^answer)(NSImage *) in answers) answer(image);
            });
        });
    }];
}

// Asked before anything is unpacked.
+ (BOOL)isOfBelievableSize:(NSData *)data {
    let source = data.length ? CGImageSourceCreateWithData((__bridge CFDataRef)data, NULL) : NULL;
    if (!source) return NO;

    NSDictionary *properties = CFBridgingRelease(CGImageSourceCopyPropertiesAtIndex(source, 0, NULL));
    CFRelease(source);
    let pixels = [properties[(id)kCGImagePropertyPixelWidth] doubleValue] * [properties[(id)kCGImagePropertyPixelHeight] doubleValue];
    return pixels > 0 && pixels <= kMostPixelsOfFeedCover;
}

// MARK: - Private

// Costed by the pixels it holds rather than by the bytes it arrived as. A feed's cover usually arrives at
// 1400 pixels across or more and is kept at the size it is drawn at, so costed by its file a handful of
// covers would fill a cache that holds hundreds of decoded ones.
- (void)keepImage:(NSImage *)image forKey:(NSString *)imageKey {
    if (!image || imageKey.length == 0) {
        return;
    }

    let decoded = [image CGImageForProposedRect:NULL context:nil hints:nil];
    let decodedBytes = CGImageGetBytesPerRow(decoded) * CGImageGetHeight(decoded);

    [self.memoryCache setObject:image forKey:imageKey cost:decodedBytes];
}

/**
 A cover brought down to the size it is drawn at, decoded once.

 Read through ImageIO rather than handed to NSImage whole. A cover arrives at whatever size it was
 uploaded at, often a megabyte and two thousand pixels across, and every one of those pixels would be
 decoded and held for a picture drawn at a fraction of it.

 @param data      The bytes as they came off the network or out of the cache.
 @param pixelEdge The longest edge to decode to. An image that is smaller keeps its size.
 @return The image at no more than `pixelEdge` and with its transparent areas filled, or nil where the
         bytes are not an image.
 */
- (NSImage *_Nullable)imageFromData:(NSData *)data decodedAt:(CGFloat)pixelEdge {
    if (data.length == 0) {
        return nil;
    }

    let source = CGImageSourceCreateWithData((__bridge CFDataRef)data, (__bridge CFDictionaryRef)@{
        (id)kCGImageSourceShouldCache: @NO,
    });

    if (!source) {
        return nil;
    }

    let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, (__bridge CFDictionaryRef)@{
        (id)kCGImageSourceCreateThumbnailFromImageAlways: @YES,
        (id)kCGImageSourceCreateThumbnailWithTransform: @YES,
        (id)kCGImageSourceShouldCacheImmediately: @YES,
        (id)kCGImageSourceThumbnailMaxPixelSize: @(pixelEdge),
    });

    CFRelease(source);

    if (!thumbnail) {
        return nil;
    }

    // Drawn over the window's own colors, a transparent cover would look different in light and dark,
    // and on the backend's thumbnails it already looks black. Filled here, it looks the same everywhere.
    let image = [[NSImage alloc] initWithCGImage:[LWCoverTransparency filled:thumbnail] size:NSZeroSize];
    CGImageRelease(thumbnail);

    return image;
}

@end
