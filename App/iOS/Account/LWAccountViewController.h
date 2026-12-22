#import <UIKit/UIKit.h>
#import "LWAccountSession.h"

NS_ASSUME_NONNULL_BEGIN

/// The toolbar and settings present the same sheet with the same session owner.
@interface LWAccountViewController : UIViewController
/**
 Builds the account sheet without opening it or starting a request. Present on the main queue.
 @param session Injected main queue session. A guest starts at login, a member at the profile.
 @param appIcon Playable artwork supplied by the presenter, also used on signup and reset.
 @returns A navigation controller ready for modal presentation from either entry point.
 */
+ (UINavigationController *)sheetWithSession:(LWAccountSession *)session appIcon:(UIImage *)appIcon;
@end

NS_ASSUME_NONNULL_END
