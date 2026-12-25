#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN
@class LWSettingsPreferences;

/// Selects the app language. The window replaces its pages as soon as the choice is stored.
@interface LWLanguageViewController : UITableViewController
/**
 Opens the page with the current selections.
 @param preferences The store shared with the settings root.
 @return A page for the settings navigation stack.
 */
- (instancetype)initWithPreferences:(LWSettingsPreferences *)preferences;

/// Returns the same display name used for the selected row on the language page.
+ (NSString *)selectedLanguageNameForPreferences:(LWSettingsPreferences *)preferences;
@end

NS_ASSUME_NONNULL_END
