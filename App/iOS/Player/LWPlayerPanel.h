#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN
@class LWLivePlayer;

/// Shared transport controls with independent compact and full layouts. A stopped panel collapses in a stack.
@interface LWPlayerPanel : UIView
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
@end
NS_ASSUME_NONNULL_END
