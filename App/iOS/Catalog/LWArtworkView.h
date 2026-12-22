#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN
@class LWChannel;

/// Retain this handle until display or cancellation. A visible view owns a separate subscription.
@protocol LWArtworkPrefetch <NSObject>
/// Detaches only this consumer. Safe to repeat on the main queue.
- (void)cancel;
@end

/// Loads one podcast's artwork at a time and shares decoded thumbnails across the navigation stack.
@interface LWArtworkView : UIImageView

/**
 Shows temporary monochrome copies of cover images without replacing the originals or changing badges.
 @param enabled `YES` for a grayscale app switcher snapshot, `NO` before the window returns onscreen.
 @param view Root of the phone window or a detached presentation fixture.
 */
+ (void)setGrayscalePreview:(BOOL)enabled inView:(UIView *)view;

/// Advances after successful catalog loads, never for individual audience updates.
@property (nonatomic) NSUInteger revision;

/// Maximum physical edge at the next binding. Zero uses the default detail resolution.
@property (nonatomic) NSUInteger pixelLimit;

/**
 Resolves the shared grid and list size from the larger of their two rendered edges.
 @param edge Largest intended cover edge in points. Pass the detail edge for a detail image.
 @param scale Current display scale. An unspecified scale uses one pixel per point.
 @returns A positive whole pixel count with a bounded upper limit.
 */
+ (NSUInteger)pixelsForEdge:(CGFloat)edge scale:(CGFloat)scale;

/**
 Warms the same cache used by visible bindings, including the fallback if needed.
 @param channel Podcast whose current cover should be prepared.
 @param pixels Same physical edge as `pixelLimit` on the receiving cell.
 @param revision Current catalog generation, initially zero.
 @returns A main-queue cancellation handle for this prefetch only.
 */
+ (id<LWArtworkPrefetch>)prefetchChannel:(LWChannel *)channel pixels:(NSUInteger)pixels revision:(NSUInteger)revision;

/**
 Starts an asynchronous cover request or reuses the current image when its sources match.
 @param channel Podcast to display, or `nil` to cancel and clear a recycled cell.
 */
- (void)showArtworkForChannel:(nullable LWChannel *)channel;

@end
NS_ASSUME_NONNULL_END
