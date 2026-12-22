#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN
@class LWChannel;

/// Loads one podcast's artwork at a time and shares decoded thumbnails across the navigation stack.
@interface LWArtworkView : UIImageView

/**
 Starts an asynchronous cover request or reuses the current image when its sources match.
 @param channel Podcast to display, or `nil` to cancel and clear a recycled cell.
 */
- (void)showArtworkForChannel:(nullable LWChannel *)channel;

@end
NS_ASSUME_NONNULL_END
