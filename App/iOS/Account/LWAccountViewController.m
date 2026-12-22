#import "LWAccountViewController.h"
#import "LWAccountForm.h"
#import "../Catalog/LWCatalogViewController.h"

/**
 Map service classifications to safe local text. Raw server responses never reach the user.
 @param session The session that just finished a request.
 @returns An inline message or `nil` when no error needs presentation.
 */
static NSString *LWAccountMessage(LWAccountSession *session) {
    switch (session.result) {
        case LWAccountSuccess: return nil;
        case LWAccountInvalidCredentials: return LWAccountText(@"Incorrect username or password.", @"Rejected credentials");
        case LWAccountUsernameTaken: return LWAccountText(@"This username is already taken.", @"Registration name conflict");
        case LWAccountEmailTaken: return LWAccountText(@"This email address is already taken.", @"Registration address conflict");
        case LWAccountUnknownEmail: return LWAccountText(@"No account uses this email address.", @"Unknown reset address");
        case LWAccountNetworkFailure: return LWAccountText(@"Check your connection and try again.", @"Network error");
        case LWAccountSessionExpired:
        case LWAccountFailure: break;
    }
    switch (session.completed) {
        case LWAccountLogin: return LWAccountText(@"Sign-in failed. Try again.", @"Unexpected login failure");
        case LWAccountSignup: return LWAccountText(@"Couldn’t create your account. Try again.", @"Registration failed");
        case LWAccountReset: return LWAccountText(@"Couldn’t send the link. Try again.", @"Password reset failed");
        case LWAccountLogout: return LWAccountText(@"Couldn’t sign out. Try again.", @"Session revocation failed");
        case LWAccountDelete: return LWAccountText(@"Couldn’t delete your account. Try again.", @"Deletion failed");
        default: return LWAccountText(@"Couldn’t start a guest session. Try again.", @"Guest persistence failed");
    }
}

/// One controller owns the sheet so switching forms invalidates the outgoing request immediately.
@interface LWAccountViewController () <UITextFieldDelegate>
/// Supplied before the sheet is presented. Also owns cleanup after dismissal.
@property (nonatomic, strong) LWAccountSession *session;
/// Original app icon shared by the three credential pages.
@property (nonatomic, strong) UIImage *appIcon;
/// The only mounted form, initially chosen from the session's current identity.
@property (nonatomic, strong) LWAccountForm *form;
/// Pending confirmation, initially absent. A replacement identity invalidates it.
@property (nonatomic, strong) UIAlertController *confirmation;
/// Local navigation already has a destination when abandoning a submitted form.
@property (nonatomic) BOOL navigating;
/// A dismissal is reversible until UIKit reports disappearance. Initially `NO`.
@property (nonatomic) BOOL dismissalPending;
/// Coalesce session changes during dismissal without replaying an older result. Initially `NO`.
@property (nonatomic) BOOL needsSessionUpdate;
/// Final departure disables further actions and notifications. Initially `NO`.
@property (nonatomic) BOOL closing;
@end

@implementation LWAccountViewController
+ (UINavigationController *)sheetWithSession:(LWAccountSession *)session appIcon:(UIImage *)appIcon {
    /// Both presenters get an independent sheet over the same injected session.
    LWAccountViewController *page = [[self alloc] initWithNibName:nil bundle:nil];
    page.session = session;
    page.appIcon = appIcon;
    /// System presentation supplies the grabber, safe area and interactive dismissal.
    UINavigationController *navigation = [[UINavigationController alloc] initWithRootViewController:page];
    navigation.modalPresentationStyle = UIModalPresentationPageSheet;
    navigation.sheetPresentationController.prefersGrabberVisible = YES;
    navigation.navigationBar.tintColor = UIColor.labelColor;
    return navigation;
}

/// Scope all updates to the injected session. A previous completion must not reopen an alert.
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.systemGroupedBackgroundColor;
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(sessionChanged:) name:LWAccountSessionDidChange object:self.session];
    /// Leaving a form clears every failure it displayed. A remaining one arrived while no sheet was open.
    BOOL failed = self.session.result != LWAccountSuccess;
    LWAccountOperation guestPage = failed && self.session.completed == LWAccountSignup ? LWAccountSignup : LWAccountLogin;
    [self showPage:self.session.profile ? LWAccountLogout : guestPage];
    if (self.session.profile || self.session.recovery || failed) {
        [self.form updateWithSession:self.session message:LWAccountMessage(self.session)];
    }
}

/**
 Resume the same form after a canceled dismissal. Only new results may trigger an alert or close.
 @param animated Whether UIKit animated the appearance.
 */
- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (self.closing) return;
    if (self.dismissalPending) {
        /// Delivery can publish synchronously. Render only the final state after the sheet returns.
        [self.session deferFormReply:NO];
        self.dismissalPending = NO;
        if (self.needsSessionUpdate) {
            self.needsSessionUpdate = NO;
            [self applySessionChange];
        }
        return;
    }
    if (self.confirmation && !self.presentedViewController) [self presentViewController:self.confirmation animated:YES completion:nil];
    else [self focusFirstField];
}

/**
 Distinguish a possible dismissal from a cover. UIKit can reverse the transition.
 @param animated Whether UIKit animates the dismissal.
 */
- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    if (!self.closing && (self.isBeingDismissed || self.navigationController.isBeingDismissed)) {
        self.dismissalPending = YES;
        [self.session deferFormReply:YES];
    }
}

/**
 Commit a dismissal only after the sheet has left. A covering controller keeps the form alive.
 @param animated Whether UIKit animated the disappearance.
 */
- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    if (self.dismissalPending) [self abandon];
}

/// Stop observing results before abandoning a request. Explicit logout and deletion continue.
- (void)abandon {
    if (self.closing) return;
    self.closing = YES;
    self.dismissalPending = NO;
    [self.session leaveForm];
    self.form.password.text = @"";
    [self.form updateWithSession:self.session message:LWAccountMessage(self.session)];
}

/**
 Gate form actions until a reversible dismissal ends. Explicit close remains available.
 @returns `YES` while the sheet is leaving or has already left.
 */
- (BOOL)isLeavingSheet {
    return self.dismissalPending || self.closing;
}

/// Close only this sheet, even when it was presented by settings.
- (void)close {
    [self abandon];
    /// The presenter owns the entire stack, including an acknowledgment still dismissing above it.
    [self.navigationController.presentingViewController dismissViewControllerAnimated:YES completion:nil];
}

/// Keep the initial focus on the username, or the email address during reset.
- (void)focusFirstField {
    if (self.view.window && !self.confirmation && !self.session.pending && !self.session.recovery) {
        [self.form.fields.firstObject becomeFirstResponder];
    }
}

/**
 Replace the page and its navigation item together. The keyboard guide keeps all rows reachable.
 @param operation The new page's primary operation. Logout identifies the profile.
 */
- (void)showPage:(LWAccountOperation)operation {
    LWCrossfade(self.view);
    LWCrossfade(self.navigationController.navigationBar);
    [self.form removeFromSuperview];
    self.form = [[LWAccountForm alloc] initWithOperation:operation profile:self.session.profile appIcon:self.appIcon];
    self.form.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.form];
    /// The safe area excludes both the navigation bar and landscape sensor housing.
    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [self.form.topAnchor constraintEqualToAnchor:safe.topAnchor],
        [self.form.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor],
        [self.form.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor],
        [self.form.bottomAnchor constraintEqualToAnchor:self.view.keyboardLayoutGuide.topAnchor]
    ]];
    self.title = self.form.profile ? LWAccountText(@"Account", @"Profile title") : @"Playable";
    /// Only secondary forms use back navigation. Root pages have a close button.
    BOOL child = operation == LWAccountSignup || operation == LWAccountReset;
    self.navigationItem.rightBarButtonItem = child ? nil : [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemClose target:self action:@selector(close)];
    self.navigationItem.leftBarButtonItem = child ? [[UIBarButtonItem alloc] initWithImage:LWAccountSymbol(@"chevron.backward", UIColor.labelColor) style:UIBarButtonItemStylePlain target:self action:@selector(back)] : nil;
    self.navigationItem.leftBarButtonItem.accessibilityLabel = self.form.secondary.configuration.title;
    for (UITextField *field in self.form.fields) {
        field.delegate = self;
        [field addTarget:self action:@selector(edited) forControlEvents:UIControlEventEditingChanged];
    }
    [self.form.primary addTarget:self action:@selector(submit) forControlEvents:UIControlEventTouchUpInside];
    [self.form.secondary addTarget:self action:@selector(secondaryAction) forControlEvents:UIControlEventTouchUpInside];
    [self.form.forgotPassword addTarget:self action:@selector(resetPassword) forControlEvents:UIControlEventTouchUpInside];
    [self.form updateWithSession:self.session message:nil];
    [self focusFirstField];
}

/**
 Abandon any guest request before another form can use the same session.
 @param operation Guest page to open after invalidation.
 */
- (void)navigateTo:(LWAccountOperation)operation {
    if (self.session.profile || self.session.recovery || self.confirmation || self.isLeavingSheet) return;
    self.navigating = YES;
    [self.session discardGuestForm];
    self.navigating = NO;
    if (!self.session.pending && !self.session.profile) [self showPage:operation];
}

/// Both the navigation chevron and the secondary action return to a clean login form.
- (void)back { [self navigateTo:LWAccountLogin]; }

/// A pending login cannot dismiss the password reset form later.
- (void)resetPassword { [self navigateTo:LWAccountReset]; }

/// Dispatch the link that belongs to the mounted page only.
- (void)secondaryAction {
    if (!self.form.secondary.enabled || self.confirmation || self.isLeavingSheet) return;
    if (self.form.profile) [self confirmDeletion];
    else if (self.form.operation == LWAccountLogin) [self navigateTo:LWAccountSignup];
    else [self back];
}

/// Remove an obsolete error as soon as the user edits a value.
- (void)edited {
    [self.form updateWithSession:self.session message:nil];
}

/**
 Scroll only when the focused row would be clipped by the keyboard.
 @param field The current first responder in the mounted form.
 */
- (void)textFieldDidBeginEditing:(UITextField *)field {
    [self revealField:field];
}

/// The keyboard guide finishes resizing the viewport after editing begins.
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    if (!self.form.dragging && !self.form.decelerating) {
        for (UITextField *field in self.form.fields) {
            if (field.isFirstResponder) [self revealField:field];
        }
    }
}

/**
 Keep the focused field and its error together when both fit above the keyboard.
 @param field Field that owns the keyboard in this form.
 */
- (void)revealField:(UITextField *)field {
    /// A zero height is possible before the first layout pass.
    CGRect viewport = self.form.bounds;
    if (CGRectIsEmpty(viewport)) return;
    /// Prefer the field alone when the message would push the cursor out of view.
    CGRect target = [field convertRect:field.bounds toView:self.form];
    if (self.form.feedback.text.length) {
        /// Feedback shares the same scrolling coordinate space as the focused field.
        CGRect combined = CGRectUnion(target, [self.form.feedback convertRect:self.form.feedback.bounds toView:self.form]);
        if (CGRectGetHeight(combined) <= CGRectGetHeight(viewport)) target = combined;
    }
    if (CGRectContainsRect(viewport, target)) return;
    /// With reduced motion, dissolve in place instead of scrolling the page visibly.
    LWViewMotion motion = LWMotionForView(self.form);
    if (motion == LWViewMotionFade) LWCrossfade(self.form);
    [self.form scrollRectToVisible:target animated:motion == LWViewMotionMove];
}

/**
 Advance through the actual fields and submit only from the last field.
 @param field Field that received Return. A detached field is ignored.
 @returns `NO` because traversal and submission are handled here.
 */
- (BOOL)textFieldShouldReturn:(UITextField *)field {
    /// Only the mounted form can receive a keyboard submission.
    NSUInteger index = [self.form.fields indexOfObjectIdenticalTo:field];
    if (index == NSNotFound || self.session.pending) return NO;
    if (index + 1 < self.form.fields.count) [self.form.fields[index + 1] becomeFirstResponder];
    else [self submit];
    return NO;
}

/// Button and Return share the same gate, including while a retry is in progress.
- (void)submit {
    if (!self.form.primary.enabled || self.session.pending || self.confirmation || self.isLeavingSheet) return;
    [self.form endEditing:YES];
    if (self.session.recovery) [self.session retryRecovery];
    else if (self.form.profile) [self.session logout];
    else [self.session submit:self.form.operation username:self.form.username.text ?: @"" password:self.form.password.text ?: @"" email:self.form.email.text ?: @""];
}

/**
 A session transition can arrive before presentation or during dismissal. An external replacement
 clears obsolete alerts, including a deletion confirmation for the previous profile.
 @param note Notification scoped to this controller's session.
 */
- (void)sessionChanged:(NSNotification *)note {
    if (self.closing || self.navigating) return;
    if (self.dismissalPending) {
        self.needsSessionUpdate = YES;
        return;
    }
    [self applySessionChange];
}

/// Reconcile the current session after a notification or a canceled dismissal.
- (void)applySessionChange {
    if (!self.session.pending && self.session.completed == LWAccountIdle) {
        [self.confirmation dismissViewControllerAnimated:YES completion:nil];
        self.confirmation = nil;
        [self showPage:self.session.profile ? LWAccountLogout : LWAccountLogin];
        return;
    }
    /// Several operations can finish during a swipe. Bind progress and errors to the current identity.
    if ((self.session.pending || self.session.result != LWAccountSuccess) && self.form.profile != self.session.profile) {
        [self showPage:self.session.profile ? LWAccountLogout : LWAccountLogin];
    }
    if (self.session.pending) {
        [self.form updateWithSession:self.session message:nil];
        return;
    }
    if (self.session.result != LWAccountSuccess) {
        /// The rejected field keeps its contents so correction and retry need no reentry.
        NSString *message = LWAccountMessage(self.session);
        [self.form updateWithSession:self.session message:message];
        if (self.view.window) {
            UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, message);
            if (self.session.result == LWAccountUsernameTaken) [self.form.username becomeFirstResponder];
            if (self.session.result == LWAccountEmailTaken || self.session.result == LWAccountUnknownEmail) [self.form.email becomeFirstResponder];
            if (self.session.result == LWAccountInvalidCredentials) [self.form.password becomeFirstResponder];
        }
        return;
    }
    if (self.session.completed == LWAccountSignup || self.session.completed == LWAccountReset) {
        [self.form updateWithSession:self.session message:nil];
        [self confirmSuccess];
    } else {
        [self close];
    }
}

/**
 Keep the alert available for invalidation even if UIKit has not finished presenting it.
 @param alert The only active confirmation for the current page.
 */
- (void)showConfirmation:(UIAlertController *)alert {
    self.confirmation = alert;
    if (self.view.window) [self presentViewController:alert animated:YES completion:nil];
}

/// Display the acknowledgment above the submitted form until the user accepts it.
- (void)confirmSuccess {
    /// Each operation has its own instructions and a single acknowledgment.
    BOOL signup = self.session.completed == LWAccountSignup;
    /// Both titles are independent of any untrusted user input.
    NSString *title = signup ? LWAccountText(@"Welcome to Playable", @"Registration confirmation") : LWAccountText(@"Link Sent", @"Reset confirmation");
    /// Explain which link to open without exposing the address in the alert.
    NSString *message = signup ? LWAccountText(@"Confirm your email address using the link in the email.", @"Verify registration")
                               : LWAccountText(@"Open the link in your email to reset your password.", @"Password recovery instructions");
    /// Acknowledgment dismisses the sheet only after the user has read the instructions.
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:message preferredStyle:UIAlertControllerStyleAlert];
    /// The sheet can disappear independently of the alert action.
    __weak typeof(self) weakSelf = self;
    /// Ignore actions belonging to a replaced identity.
    __weak UIAlertController *expected = alert;
    [alert addAction:[UIAlertAction actionWithTitle:LWAccountText(@"OK", @"Acknowledge confirmation") style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        if (expected && weakSelf.confirmation == expected) {
            weakSelf.confirmation = nil;
            [weakSelf close];
        }
    }]];
    [self showConfirmation:alert];
}

/// Capture the profile before asking. A later identity must never inherit consent.
- (void)confirmDeletion {
    /// The same title appears on the destructive link and on the alert.
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:self.form.secondary.configuration.title
                                                                   message:LWAccountText(@"Do you really want to delete your account?", @"Confirm account deletion")
                                                            preferredStyle:UIAlertControllerStyleAlert];
    /// Both actions operate only on the controller that presented this particular alert.
    __weak typeof(self) weakSelf = self;
    /// A weak reference prevents a cycle through the alert's actions.
    __weak UIAlertController *expected = alert;
    [alert addAction:[UIAlertAction actionWithTitle:LWAccountText(@"Cancel", @"Keep the account") style:UIAlertActionStyleCancel handler:^(UIAlertAction *action) {
        [weakSelf finishDeletionAlert:expected confirmedProfile:nil];
    }]];
    /// Capture the immutable snapshot independently of the controller's current page.
    LWAccountProfile *profile = self.form.profile;
    [alert addAction:[UIAlertAction actionWithTitle:LWAccountText(@"Delete", @"Delete the confirmed account") style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
        [weakSelf finishDeletionAlert:expected confirmedProfile:profile];
    }]];
    [self showConfirmation:alert];
}

/**
 Consume consent once and only for the alert still displayed by this page.
 @param alert The originating alert, possibly gone after an identity change.
 @param profile Captured account on confirmation, or `nil` for cancellation.
 */
- (void)finishDeletionAlert:(UIAlertController *)alert confirmedProfile:(LWAccountProfile *)profile {
    if (!alert || self.confirmation != alert || self.isLeavingSheet) return;
    self.confirmation = nil;
    if (profile) [self.session deleteConfirmedProfile:profile];
}
@end
