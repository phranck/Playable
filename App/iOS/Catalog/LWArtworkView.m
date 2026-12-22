#import "LWArtworkView.h"
#import "LWChannel.h"
#import <ImageIO/ImageIO.h>

/// Decoding to this edge covers a threefold scale detail view without retaining full resolution originals.
static const NSUInteger LWArtworkPixels = 640;
/// Bound the decoded working set to a few screens, even when scrolling through the full catalog.
static const NSUInteger LWArtworkBytes = 32 * 1024 * 1024;
/// The placeholder is centered at a fixed size so a missing cover never changes layout.
static const CGFloat LWPlaceholderSize = 44;

/// Only the main queue changes which request may update this image view.
@interface LWArtworkView ()
/// Current sources in quality order. Empty on reuse or for a missing image.
@property (nonatomic, copy) NSArray<NSURL *> *sources;
/// The revision that exhausted all sources, absent while loading or showing a cover.
@property (nonatomic, strong) NSNumber *failedRevision;
/// Identity of this binding, including when a cell cycles back to the same URL.
@property (nonatomic, strong) NSObject *binding;
/// The current transfer or `nil` after completion or reuse.
@property (nonatomic, strong) NSURLSessionDataTask *transfer;
@end

@implementation LWArtworkView

/**
 Shares a bounded cache of thumbnails keyed by their exact source URLs.
 @returns The process cache, initially empty and subject to eviction under memory pressure.
 */
+ (NSCache<NSURL *, UIImage *> *)cache {
    /// A single cache serves both cover sizes.
    static NSCache *cache;
    /// Background decodes can finish concurrently.
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        cache = NSCache.new;
        cache.totalCostLimit = LWArtworkBytes;
    });
    return cache;
}

/**
 Downsamples on the URL session queue to keep scrolling independent of image size.
 @param data Bytes from a successful image response.
 @returns A display-ready thumbnail, or `nil` if the server provided invalid data.
 */
+ (UIImage *)thumbnail:(NSData *)data {
    if (!data.length) return nil;
    /// ImageIO can sample the first frame directly from the encoded bytes.
    CGImageSourceRef source = CGImageSourceCreateWithData((__bridge CFDataRef)data, NULL);
    if (!source) return nil;
    /// Apply orientation before handing the result to UIKit.
    NSDictionary *options = @{
        (__bridge NSString *)kCGImageSourceCreateThumbnailFromImageAlways: @YES,
        (__bridge NSString *)kCGImageSourceCreateThumbnailWithTransform: @YES,
        (__bridge NSString *)kCGImageSourceThumbnailMaxPixelSize: @(LWArtworkPixels),
        (__bridge NSString *)kCGImageSourceShouldCacheImmediately: @YES
    };
    /// Corrupt files can have a source but no decodable first frame.
    CGImageRef frame = CGImageSourceCreateThumbnailAtIndex(source, 0, (__bridge CFDictionaryRef)options);
    CFRelease(source);
    if (!frame) return nil;
    /// The image owns its frame after the local reference is released.
    UIImage *image = [UIImage imageWithCGImage:frame];
    CGImageRelease(frame);
    return image;
}

- (void)showArtworkForChannel:(LWChannel *)channel {
    /// Try the full cover first, then the smaller StudioLink copy on any failure.
    NSMutableArray *sources = NSMutableArray.new;
    for (NSURL *url in @[channel.coverartURL ?: NSNull.null, channel.coverartThumbnail200URL ?: NSNull.null]) {
        if ([url isKindOfClass:NSURL.class] && url.host.length && [url.scheme.lowercaseString isEqual:@"https"] && ![sources containsObject:url]) {
            [sources addObject:url];
        }
    }
    if (channel && [self.sources isEqualToArray:sources]) {
        /// An active or successful binding survives every counter change and refresh.
        if (!self.failedRevision || self.failedRevision.unsignedIntegerValue == self.revision) return;
    }
    self.failedRevision = nil;
    [self.transfer cancel];
    self.transfer = nil;
    self.binding = NSObject.new;
    self.sources = sources;
    self.contentMode = UIViewContentModeCenter;
    self.backgroundColor = UIColor.tertiarySystemFillColor;
    self.tintColor = UIColor.secondaryLabelColor;
    self.image = [UIImage systemImageNamed:@"mic.fill" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:LWPlaceholderSize]];
    if (!sources.count) return;
    [self loadSourceAtIndex:0];
}

/**
 Tries each source at most once. A canceled request can still deliver a completion after reuse.
 @param index Zero-based source position. Exhaustion leaves the placeholder in place.
 */
- (void)loadSourceAtIndex:(NSUInteger)index {
    if (index >= self.sources.count) {
        self.failedRevision = @(self.revision);
        return;
    }
    /// This URL is immutable even if a refresh replaces the underlying Parse object.
    NSURL *url = self.sources[index];
    /// Cached images can be displayed in the same layout pass.
    UIImage *cached = [LWArtworkView.cache objectForKey:url];
    if (cached) {
        [self displayImage:cached];
        return;
    }
    /// Compare on the main queue after decoding, including before starting a fallback.
    NSObject *binding = self.binding;
    /// A pending request must not keep an offscreen hierarchy alive.
    __weak typeof(self) weakSelf = self;
    self.transfer = [self requestImageAtURL:url completion:^(UIImage *image) {
        dispatch_async(dispatch_get_main_queue(), ^{
            /// Hold the destination through the identity check and the UI update.
            LWArtworkView *view = weakSelf;
            if (view.binding != binding) return;
            view.transfer = nil;
            if (!image) {
                [view loadSourceAtIndex:index + 1];
                return;
            }
            [LWArtworkView.cache setObject:image forKey:url cost:CGImageGetBytesPerRow(image.CGImage) * CGImageGetHeight(image.CGImage)];
            [view displayImage:image];
        });
    }];
    [self.transfer resume];
}

/**
 Creates the transfer separately from binding so late completions can be exercised offline.
 @param url Validated artwork location.
 @param completion Receives a decoded thumbnail or `nil` on the session queue.
 @returns A suspended transfer owned by the current view.
 */
- (NSURLSessionDataTask *)requestImageAtURL:(NSURL *)url completion:(void (^)(UIImage *))completion {
    return [NSURLSession.sharedSession dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        /// Reject error documents even if they happen to contain a valid image.
        BOOL success = !error && [response isKindOfClass:NSHTTPURLResponse.class] && [(NSHTTPURLResponse *)response statusCode] == 200;
        completion(success ? [LWArtworkView thumbnail:data] : nil);
    }];
}

/** Replaces the placeholder synchronously so reuse cannot finish a previous transition.
 @param image Decoded cover belonging to the current binding.
 */
- (void)displayImage:(UIImage *)image {
    self.contentMode = UIViewContentModeScaleAspectFit;
    self.backgroundColor = UIColor.whiteColor;
    self.image = image;
}

/// A popped detail view no longer needs to finish a download.
- (void)dealloc { [_transfer cancel]; }

@end
