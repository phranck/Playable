#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN
@class LWSettingsPreferences;

/// Graphical choices for appearance, inactive covers and player colors, plus the shared analyzer switch.
@interface LWAppearanceViewController : UIViewController
/**
 Opens the page with the current selections.
 @param preferences The store shared with the settings root.
 @return A page for the settings navigation stack.
 */
- (instancetype)initWithPreferences:(LWSettingsPreferences *)preferences;
@end

NS_ASSUME_NONNULL_END
