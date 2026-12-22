#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN
@class LWChannel;

/// Loads one podcast's artwork at a time and shares decoded thumbnails across the navigation stack.
@interface LWArtworkView : UIImageView

/// Advances after successful catalog loads, never for individual audience updates.
@property (nonatomic) NSUInteger revision;

/**
 Starts an asynchronous cover request or reuses the current image when its sources match.
 @param channel Podcast to display, or `nil` to cancel and clear a recycled cell.
 */
- (void)showArtworkForChannel:(nullable LWChannel *)channel;

@end
NS_ASSUME_NONNULL_END
