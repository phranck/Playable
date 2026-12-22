#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN
@class LWChannel, LWArtworkView;

/// Square artwork with a state capsule and an optional outer favorite mark. Only the image clips.
@interface LWPodcastCover : UIView

/**
 Binds the artwork and both marks to a single current identity.
 @param channel Podcast to display or `nil` on reuse.
 @param favorite Whether the current listener follows this podcast, false by default.
 */
- (void)showChannel:(nullable LWChannel *)channel favorite:(BOOL)favorite;

/// Returns the subscription blue shared by cover badges and the selected follow control.
+ (UIColor *)favoriteColor;

/// The image binding keeps its request when only the marks or counters change.
@property (nonatomic, readonly) LWArtworkView *artwork;

/// Spoken description of visible marks, empty for an unmarked podcast.
@property (nonatomic, readonly) NSString *marks;

@end
NS_ASSUME_NONNULL_END
