#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN
@class LWLivePlayer;

/// Modal vertical player for the same live session as the bottom accessory.
@interface LWFullPlayerViewController : UIViewController
/**
 Builds a presentation without opening or closing a connection.
 @param player Active session to observe until dismissal.
 @returns A controller whose collapse button keeps playback running. Stop dismisses it.
 */
- (instancetype)initWithPlayer:(LWLivePlayer *)player;
@end
NS_ASSUME_NONNULL_END
