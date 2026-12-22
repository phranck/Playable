#import <UIKit/UIKit.h>
#import "LWAccountSession.h"

NS_ASSUME_NONNULL_BEGIN

/// Resolve strings in the executable that contains the form, including hostless test bundles.
#define LWAccountText(key, context) NSLocalizedStringFromTableInBundle(key, @"Account", [NSBundle bundleForClass:LWAccountForm.class], context)

/**
 Applies the same hierarchical rendering to the form, navigation and profile placeholder.
 @param name SF Symbol name from the account design.
 @param color Adaptive foreground color for the symbol's most prominent layer.
 @returns The system image with the requested hierarchy.
 */
FOUNDATION_EXPORT UIImage *LWAccountSymbol(NSString *name, UIColor *color);

/// Scrollable content for one account page. The controller owns navigation and submission.
@interface LWAccountForm : UIScrollView
/// Login, signup, reset or logout for the profile. Fixed for this page.
@property (nonatomic, readonly) LWAccountOperation operation;
/// Bound snapshot for the profile page, absent on all credential forms.
@property (nonatomic, strong, readonly, nullable) LWAccountProfile *profile;
/// Ordered editable fields, empty on the profile.
@property (nonatomic, copy, readonly) NSArray<UITextField *> *fields;
/// Visible on login and signup only.
@property (nonatomic, strong, readonly, nullable) UITextField *username;
/// Secure field on login and signup only. Never populated from the session.
@property (nonatomic, strong, readonly, nullable) UITextField *password;
/// Address entry on signup and reset only.
@property (nonatomic, strong, readonly, nullable) UITextField *email;
/// The inline error slot is empty until a request fails. It scrolls with the fields.
@property (nonatomic, strong, readonly) UILabel *feedback;
/// The current submit or retry button. Disabled while a request is pending.
@property (nonatomic, strong, readonly) UIButton *primary;
/// Login offers registration here. Other forms return to login or request deletion.
@property (nonatomic, strong, readonly) UIButton *secondary;
/// Only login provides a separate password reset link.
@property (nonatomic, strong, readonly, nullable) UIButton *forgotPassword;
/**
 Builds a single page in the order shown by the iPhone account review.
 @param operation The page's primary action.
 @param profile Required for logout and absent for guest forms.
 @param appIcon Supplied artwork for guest forms.
 @returns Content with no active keyboard or in-flight request.
 */
- (instancetype)initWithOperation:(LWAccountOperation)operation profile:(nullable LWAccountProfile *)profile appIcon:(UIImage *)appIcon;
/**
 Reconcile the current input and request status without replacing editable fields.
 @param session The session driving the sheet.
 @param message Localized inline error, or `nil` on edit, submission or success.
 */
- (void)updateWithSession:(LWAccountSession *)session message:(nullable NSString *)message;
@end

NS_ASSUME_NONNULL_END
