#import <UIKit/UIKit.h>
#import "LWAppIcon.h"

NS_ASSUME_NONNULL_BEGIN
@class LWSettingsPreferences;

/// Graphical choices for appearance, app icon, player colors and controls, plus the shared analyzer switch.
@interface LWAppearanceViewController : UIViewController
/// How the page draws the app icons, initially as on this iPhone's Home Screen. Set it before the view loads.
@property (nonatomic) LWAppIconLook iconLook;
/**
 Opens the page with the current selections.
 @param preferences The store shared with the settings root.
 @return A page for the settings navigation stack.
 */
- (instancetype)initWithPreferences:(LWSettingsPreferences *)preferences;
/**
 Opens the page with a specific owner of the app icon.
 @param preferences The store shared with the settings root.
 @param iconHost Knows and changes the app icon. `nil` in tests without an application, where icon taps have no effect.
 @return A page for the settings navigation stack.
 */
- (instancetype)initWithPreferences:(LWSettingsPreferences *)preferences iconHost:(nullable id<LWAppIconHost>)iconHost;
@end

NS_ASSUME_NONNULL_END
