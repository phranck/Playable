#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/// Returns the current username or nil when signed out.
typedef NSString *_Nullable (^LWSettingsUsernameProvider)(void);
/// Present the existing account sheet from presenter and call refresh on the main queue after an account change.
typedef void (^LWSettingsAccountPresenter)(UIViewController *presenter, dispatch_block_t refresh);
/// Creates a fresh page for a push on the settings navigation stack.
typedef UIViewController *_Nonnull (^LWSettingsDestination)(void);

/// The settings root lists only destinations supplied by the caller and the two built-in pages.
@interface LWSettingsViewController : UITableViewController
/**
 Creates the root without loading any destination.
 @param defaults The same preferences store used by playback.
 @param username Reads the current account name whenever the row refreshes.
 @param presentAccount Presents the account sheet. Nil omits the account section.
 @param audio Creates the Audio page. Nil omits its row.
 @param about Creates About Playable. Nil omits its row.
 @param acknowledgments Creates Acknowledgments. Nil omits its row.
 @return A root ready for presentation through settingsSheet.
 */
- (instancetype)initWithDefaults:(NSUserDefaults *)defaults
                        username:(nullable LWSettingsUsernameProvider)username
                  presentAccount:(nullable LWSettingsAccountPresenter)presentAccount
                           audio:(nullable LWSettingsDestination)audio
                           about:(nullable LWSettingsDestination)about
                 acknowledgments:(nullable LWSettingsDestination)acknowledgments;

/// Call once per root to obtain the modal navigation stack with its native grabber.
- (UINavigationController *)settingsSheet;

/// Creates the language page for this root. A language change uses it to keep that page open.
- (UIViewController *)languagePage;
@end

NS_ASSUME_NONNULL_END
