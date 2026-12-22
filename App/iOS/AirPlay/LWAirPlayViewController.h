#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN
@class LWLivePlayer;

/// Chooses between this iPhone and a group of AirPlay speakers. Speakers are searched for only while it is visible.
@interface LWAirPlayViewController : UITableViewController
/**
 Shows the player's current destination. Opening it has no effect on playback.
 @param player Session that owns the destination.
 @returns A page to be presented through `airPlaySheet`.
 */
- (instancetype)initWithPlayer:(LWLivePlayer *)player NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithStyle:(UITableViewStyle)style NS_UNAVAILABLE;
- (instancetype)initWithNibName:(nullable NSString *)nibName bundle:(nullable NSBundle *)bundle NS_UNAVAILABLE;
- (nullable instancetype)initWithCoder:(NSCoder *)coder NS_UNAVAILABLE;
/// Wraps the page in the sheet with a grabber and a close button.
- (UINavigationController *)airPlaySheet;
@end
NS_ASSUME_NONNULL_END
