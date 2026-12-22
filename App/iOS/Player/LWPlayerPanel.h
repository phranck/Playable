#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN
@class LWLivePlayer;

/// Shared transport controls with independent compact and full layouts. A stopped panel collapses in a stack.
@interface LWPlayerPanel : UIView
/// Shared scene session. Expansion never constructs a second player.
@property (nonatomic, readonly) LWLivePlayer *player;
/// Mockup 05 defines the maximum cover edge for both the shared decode and the full layout.
@property (class, nonatomic, readonly) CGFloat coverEdge;
/**
 Mirrors the current and future compact artwork into a full cover without a second request.
 @param destination Full player's passive image view. Released when that presentation ends.
 */
- (void)mirrorArtworkIn:(UIImageView *)destination;
/// Maximum intrinsic height with the full analyzer in place.
@property (class, nonatomic, readonly) CGFloat expandedHeight;
/**
 Builds the mini player for a bottom accessory. The host owns the presentation transition.
 @param player Session shared with the full player.
 @param expand Presents the full player without starting another connection.
 @returns A capsule with an intrinsic height and a width supplied by the host.
 */
- (instancetype)initWithPlayer:(LWLivePlayer *)player expand:(dispatch_block_t)expand;
/**
 Builds the transport, analyzer, clock and local volume panel under the full player artwork.
 @param player Session shared with the compact player.
 @returns A panel whose height follows the analyzer and status message.
 */
- (instancetype)initWithPlayer:(LWLivePlayer *)player;
/**
 Adds the full player's subscription control to the transport row.
 @param player Scene session shared by both layouts.
 @param favoriteButton Thumb owned by the full controller, absent in transport-only fixtures.
 @returns A full transport with separate hit regions for retry and the thumb.
 */
- (instancetype)initWithPlayer:(LWLivePlayer *)player favoriteButton:(nullable UIButton *)favoriteButton;
@end
NS_ASSUME_NONNULL_END
