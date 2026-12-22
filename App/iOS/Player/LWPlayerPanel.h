#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN
@class LWLivePlayer, LWSettingsPreferences;

/// Posted on the main thread by a panel whose surface or foreground color changed.
extern NSNotificationName const LWPlayerPanelColorsDidChangeNotification;

/// Shared transport controls with independent compact and full layouts. A stopped panel collapses in a stack.
@interface LWPlayerPanel : UIView
/// Shared scene session. Expansion never constructs a second player.
@property (nonatomic, readonly) LWLivePlayer *player;
/// Cover, system or neutral color chosen in Settings. Glass receives it as a tint.
@property (nonatomic, readonly) UIColor *surfaceColor;
/// Color of text and symbols on the surface.
@property (nonatomic, readonly) UIColor *foreground;
/**
 Applies the player color setting to any cover, so other controls can match a panel that is not visible yet.
 @param cover Accepted artwork, or a placeholder symbol or `nil` for the neutral color in Dynamic mode.
 @param preferences Player color and decoration choice.
 @param traits Appearance and contrast of the controls.
 @param foreground Receives a legible color for text and symbols.
 @returns Color of the surface.
 */
+ (UIColor *)surfaceForCover:(nullable UIImage *)cover preferences:(LWSettingsPreferences *)preferences traits:(UITraitCollection *)traits
                  foreground:(UIColor *_Nonnull *_Nonnull)foreground;
/**
 Creates the material of the mini player.
 @param surface Color from `surfaceColor` or `surfaceForCover:preferences:traits:foreground:`.
 @returns Tinted glass, or `nil` before iOS 26, where the surface itself is the background.
 */
+ (nullable UIVisualEffect *)glassForSurface:(UIColor *)surface;
/// Mockup 05 defines the maximum cover edge for both the shared decode and the full layout.
@property (class, nonatomic, readonly) CGFloat coverEdge;
/**
 Shares the current cover and its color with the full presentation until it disappears.
 @param destination Passive image view that never starts an artwork request.
 @param panel Full transport that follows the same decoded images as this compact panel.
 */
- (void)mirrorArtworkIn:(UIImageView *)destination panel:(LWPlayerPanel *)panel;
/// Optional full-screen observer. Receives the main colors of the accepted cover only in Dynamic mode, otherwise `nil`.
@property (nonatomic, copy, nullable) void (^dynamicBackgroundChanged)(NSArray<UIColor *> *_Nullable colors);
/// Opens the output page. The full layout shows its AirPlay button once this is set.
@property (nonatomic, copy, nullable) dispatch_block_t showOutputs;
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
 Builds the transport, analyzer, clock and volume panel under the full player artwork.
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
