#import <UIKit/UIKit.h>
#import "LWChannel.h"

NS_ASSUME_NONNULL_BEGIN
@class LWArtworkView;

/// Square artwork with a state capsule and an optional outer favorite mark. Only the image clips.
@interface LWPodcastCover : UIView

/**
 Binds the artwork and both marks to a single current identity.
 @param channel Podcast to display or `nil` on reuse.
 @param favorite Whether the current listener follows this podcast, false by default.
 */
- (void)showChannel:(nullable LWChannel *)channel favorite:(BOOL)favorite;

/**
 Keeps the thumb and its spoken action identical in details and the full player.
 @param button Configured button whose colors and shape belong to its host.
 @param favorite `YES` selects a filled thumb and the unfollow action.
 */
+ (void)configureThumb:(UIButton *)button favorite:(BOOL)favorite;

/// Returns the thumb for the current state, filled for a followed podcast.
+ (UIImage *)thumbForFavorite:(BOOL)favorite;

/// Returns the localized name of the action that reverses the current state.
+ (NSString *)actionTitleForFavorite:(BOOL)favorite;

/// Returns the subscription blue of the cover badges.
+ (UIColor *)favoriteColor;

/**
 Returns the badge color of a broadcast state for surfaces outside the app's own views.
 @param state State of the connected channel.
 @param dark Whether the badge lies on a dark surface.
 @returns The fill, or `nil` for a state without a badge.
 */
+ (nullable UIColor *)fillForState:(LWChannelState)state dark:(BOOL)dark;

/// The image binding keeps its request when only the marks or counters change.
@property (nonatomic, readonly) LWArtworkView *artwork;

/// Spoken description of visible marks, empty for an unmarked podcast.
@property (nonatomic, readonly) NSString *marks;

@end

/// State capsule at the top of the details and the full player. It has the size and colors of the cover badge without its ring.
@interface LWStateBadge : UIView

/// Visible capitals, `nil` while hidden.
@property (nonatomic, readonly, nullable) NSString *text;

/**
 Shows the current state and hides the capsule for an offline podcast.
 @param channel Published podcast or `nil` to clear the capsule.
 */
- (void)showChannel:(nullable LWChannel *)channel;

@end
NS_ASSUME_NONNULL_END
