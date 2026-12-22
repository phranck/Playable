#import "LWArtworkView.h"
#import "LWArtworkLoader.h"
#import "LWArtworkMetrics.h"
#import "LWChannel.h"
#import "LWCatalogViewController.h"

/// A binding without layout information still covers a threefold scale detail view.
static const NSUInteger LWDefaultPixels = 640;
/// Guard against oversized frames during layout changes and rotation.
static const NSUInteger LWMaximumPixels = 1024;
/// The placeholder is centered at a fixed size so a missing cover never changes layout.
static const CGFloat LWPlaceholderSize = 44;

/**
 Snapshots both files before the catalog can replace a podcast's metadata.
 @param channel Podcast to display, or `nil` on reuse.
 @returns Unique HTTPS candidates in quality order.
 */
static NSArray<NSURL *> *LWSources(LWChannel *channel) {
    /// A podcast can supply the same file at both resolutions.
    NSMutableArray *sources = NSMutableArray.new;
    for (NSURL *url in @[channel.coverartURL ?: NSNull.null, channel.coverartThumbnail200URL ?: NSNull.null]) {
        if ([url isKindOfClass:NSURL.class] && url.host.length && [url.scheme.lowercaseString isEqual:@"https"] && ![sources containsObject:url]) {
            [sources addObject:url];
        }
    }
    return sources.copy;
}

/// A binding owns fallback order for both visible artwork and prefetch. It never retains its view.
@interface LWArtworkBinding : NSObject <LWArtworkPrefetch>
/// A missing destination means speculative loading.
@property (nonatomic, weak) LWArtworkView *view;
/// Both attempts use the same immutable URL snapshot.
@property (nonatomic, copy) NSArray<NSURL *> *sources;
/// A locally available fallback goes first for this attempt. Keep the original URL order for binding identity.
@property (nonatomic) BOOL fallbackFirst;
/// The resolution stays fixed throughout the binding.
@property (nonatomic) NSUInteger pixels;
/// A retry is allowed when a newer catalog arrives after exhaustion.
@property (nonatomic) NSUInteger revision;
/// A queued callback must not start a fallback after an explicit prefetch cancellation.
@property (nonatomic) BOOL canceled;
/// Only a binding that exhausted all candidates can restart after refresh.
@property (nonatomic) BOOL failed;
/// The current source subscription, empty on a memory hit or after cancellation.
@property (nonatomic, strong) LWArtworkRequest *request;
/// Each binding uses one loader, including when a fixture supplies a private cache.
@property (nonatomic, strong) LWArtworkLoader *loader;
@end

/// Only the main queue changes which request may update this image view.
@interface LWArtworkView ()
/// Object identity also distinguishes two visits to the same URL after reuse.
@property (nonatomic, strong) LWArtworkBinding *binding;
/// The per-source factory allows a deferred reply without creating a URL session.
- (LWArtworkRequest *)requestImageAtURL:(NSURL *)url completion:(void (^)(UIImage *))completion;
/// Installs a decoded result without an animation on synchronous hits.
- (void)displayImage:(UIImage *)image animated:(BOOL)animated;
@end

@implementation LWArtworkBinding

- (void)cancel {
    self.canceled = YES;
    [self.request cancel];
    self.request = nil;
}

/// Dropping a prefetch token has the same effect as explicitly canceling it.
- (void)dealloc { [_request cancel]; }

/**
 Subscribes to one validated source using the current binding's size and catalog revision.
 @param url Original or fallback URL.
 @param completion Receives a decoded image or `nil` if the next candidate is needed.
 @returns A subscription that can be detached without canceling another consumer.
 */
- (LWArtworkRequest *)requestImageAtURL:(NSURL *)url completion:(void (^)(UIImage *))completion {
    return [self.loader loadURL:url pixels:self.pixels revision:self.revision prefetch:!self.view completion:completion];
}

/**
 Tries each source at most once per catalog revision. Reuse must suppress late failures as well as late images.
 @param index Zero-based candidate position. Exhaustion leaves the placeholder in place.
 */
- (void)loadSourceAtIndex:(NSUInteger)index {
    if (index >= self.sources.count) {
        self.failed = YES;
        return;
    }
    /// Both prefetch and display prefer a successful local fallback over retrying the original after refresh.
    if (index == 0) {
        self.fallbackFirst = self.sources.count > 1 && ![self.loader hasThumbnailForURL:self.sources.firstObject pixels:self.pixels]
            && [self.loader hasThumbnailForURL:self.sources.lastObject pixels:self.pixels];
    }
    /// Freeze the order until exhaustion so eviction cannot cause a second attempt at the same source.
    NSURL *url = self.sources[self.fallbackFirst ? self.sources.count - 1 - index : index];
    /// A failure at a different size must not hide a local thumbnail.
    if (self.view && [self.loader failedURL:url revision:self.revision] && ![self.loader hasThumbnailForURL:url pixels:self.pixels]) {
        [self loadSourceAtIndex:index + 1];
        return;
    }
    /// The owner may disappear while an outstanding completion waits for the main queue.
    __weak typeof(self) weakSelf = self;
    void (^completion)(UIImage *) = ^(UIImage *image) {
        /// The loader records failures at delivery. A refresh can rebind the view before the next main queue turn.
        NSUInteger deliveredRevision = weakSelf.revision;
        dispatch_async(dispatch_get_main_queue(), ^{
            /// Hold the binding through the identity check and the UI update.
            LWArtworkBinding *binding = weakSelf;
            if (!binding || binding.canceled || (binding.view && binding.view.binding != binding)) return;
            /// Replacing the same compact cover with its decoded frame needs no transition.
            BOOL animate = !binding.request.thumbnailPreview;
            binding.request = nil;
            if (image) [binding.view displayImage:image animated:animate];
            else if (binding.revision != deliveredRevision) [binding loadSourceAtIndex:0];
            else [binding loadSourceAtIndex:index + 1];
        });
    };
    self.request = self.view ? [self.view requestImageAtURL:url completion:completion] : [self requestImageAtURL:url completion:completion];
    /// The request identifies the selected source and size, including a locally available fallback.
    UIImage *preview = self.request.thumbnailPreview;
    if (preview) [self.view displayImage:preview animated:NO];
}
@end

@implementation LWArtworkView

+ (NSUInteger)pixelsForEdge:(CGFloat)edge scale:(CGFloat)scale {
    return MIN(LWMaximumPixels, MAX(1, ceil(edge * MAX(1, scale))));
}

/**
 Shares the production scheduler across views and prefetch. Fixtures can isolate both together.
 @returns The loader for this class.
 */
+ (LWArtworkLoader *)loader { return LWArtworkLoader.shared; }

/**
 Captures the same size and revision for prefetch and display.
 @param sources Validated original and fallback candidates.
 @param pixels Physical edge, or zero for default detail resolution.
 @param revision Catalog generation for failed-source suppression.
 @returns An unstarted binding with no retained view.
 */
+ (LWArtworkBinding *)bindingForSources:(NSArray<NSURL *> *)sources pixels:(NSUInteger)pixels revision:(NSUInteger)revision {
    /// Every visit has a new identity even if the source recurs.
    LWArtworkBinding *binding = LWArtworkBinding.new;
    binding.loader = self.loader;
    binding.sources = sources;
    binding.pixels = MIN(pixels ?: LWDefaultPixels, LWMaximumPixels);
    binding.revision = revision;
    return binding;
}

+ (id<LWArtworkPrefetch>)prefetchChannel:(LWChannel *)channel pixels:(NSUInteger)pixels revision:(NSUInteger)revision {
    LWArtworkCount(prefetch);
    /// A cached fallback skips the primary even after the original cell was recycled.
    LWArtworkBinding *binding = [self bindingForSources:LWSources(channel) pixels:pixels revision:revision];
    if (![binding.loader imageForSources:binding.sources pixels:binding.pixels]) [binding loadSourceAtIndex:0];
    return binding;
}

- (void)showArtworkForChannel:(LWChannel *)channel {
    /// Compare the actual URLs because the shared channel survives new catalog objects.
    NSArray *sources = LWSources(channel);
    NSUInteger pixels = MIN(self.pixelLimit ?: LWDefaultPixels, LWMaximumPixels);
    BOOL same = channel && [self.binding.sources isEqualToArray:sources];
    if (same && self.binding.pixels == pixels && (!self.binding.failed || self.binding.revision == self.revision)) {
        self.binding.revision = self.revision;
        self.binding.request.revision = self.revision;
        return;
    }
    [self.binding cancel];
    [self.layer removeAnimationForKey:kCATransition];
    self.binding = [self.class bindingForSources:sources pixels:pixels revision:self.revision];
    self.binding.view = self;
    /// An exact hit must not install a placeholder, even transiently.
    UIImage *cached = [self.binding.loader imageForSources:sources pixels:pixels];
    if (cached) {
        [self displayImage:cached animated:NO];
        return;
    }
    /// Resolve the exact compact hit before assigning a different size or a placeholder.
    if (sources.count) [self.binding loadSourceAtIndex:0];
    if (self.binding.request.thumbnailPreview) return;
    /// Details can start with the visible tile while the larger frame decodes.
    UIImage *preview = [self.binding.loader previewForSources:sources];
    if (preview) [self displayImage:preview animated:NO];
    else if (!same || self.contentMode != UIViewContentModeScaleAspectFit) {
        self.contentMode = UIViewContentModeCenter;
        self.backgroundColor = UIColor.tertiarySystemFillColor;
        self.tintColor = UIColor.secondaryLabelColor;
        self.image = [UIImage systemImageNamed:@"mic.fill" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:LWPlaceholderSize]];
    }
}

- (LWArtworkRequest *)requestImageAtURL:(NSURL *)url completion:(void (^)(UIImage *))completion {
    return [self.binding requestImageAtURL:url completion:completion];
}

- (void)displayImage:(UIImage *)image animated:(BOOL)animated {
    /// Cover travel and badge transitions live on separate layers.
    if (animated && self.image != image) LWCrossfade(self);
    self.contentMode = UIViewContentModeScaleAspectFit;
    self.backgroundColor = UIColor.whiteColor;
    self.image = image;
}
@end
