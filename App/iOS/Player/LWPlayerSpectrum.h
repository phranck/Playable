#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN
@class LWLivePlayer;

/// Live level meter for either display. Activation changes both displays together.
@interface LWPlayerSpectrum : UIControl
/**
 Creates a detached meter, which requests no samples until visible.
 @param player Shared owner of the stream and persisted style.
 @param compact Use `YES` for the mini player and `NO` for the full player.
 @returns A meter with an accessible style switch.
 */
- (instancetype)initWithPlayer:(LWLivePlayer *)player compact:(BOOL)compact;
/// Reconciles the session preference, layout visibility and transport synchronously.
- (void)refresh;
@end
NS_ASSUME_NONNULL_END
