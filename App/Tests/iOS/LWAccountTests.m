#import <XCTest/XCTest.h>
#import <objc/runtime.h>
#import "../../iOS/Account/LWAccountViewController.h"
#import "../../iOS/Account/LWAccountForm.h"
#import "../../iOS/Catalog/LWArtworkLoader.h"

/// The fixture holds only the latest reply. Tests may retain and replay any earlier one.
@interface LWOfflineAccountService : NSObject <LWAccountService>
/// Number of operations that crossed the boundary, initially zero.
@property (nonatomic) NSUInteger attempts;
/// Last accepted request, absent before the first submission.
@property (nonatomic, strong) LWAccountRequest *request;
/// Deferred response supplied by the session, replaced by each new request.
@property (nonatomic, copy) LWAccountReply reply;
@end

@implementation LWOfflineAccountService
/// Capture the operation in memory without accessing a shared user or a transport.
- (void)performRequest:(LWAccountRequest *)request reply:(LWAccountReply)reply {
    self.attempts++;
    self.request = request;
    self.reply = reply;
}
@end

/// Inspect the bound image without relying on the order of the form's subviews.
@interface LWAccountForm (OfflineTesting)
/// Displays either a decoded local image or a system symbol.
@property (nonatomic, readonly) UIImageView *portrait;
@end

/// Drive the same actions as the sheet without presenting a window or requiring an app host.
@interface LWAccountViewController (OfflineTesting)
/// The page mounted by the current navigation action.
@property (nonatomic, readonly) LWAccountForm *form;
/// Constructed alert even when the detached controller cannot present it.
@property (nonatomic, readonly) UIAlertController *confirmation;
/// Validate the current text after a simulated edit.
- (void)edited;
/// Attempt a submission through the button's gate.
- (void)submit;
/// Follow the current form's secondary action.
- (void)secondaryAction;
/// Open a reset form, abandoning any pending login.
- (void)resetPassword;
/// Leave the sheet through its close action.
- (void)close;
/**
 Deliver a decision through the same gate as the system alert.
 @param alert The alert the user acted on.
 @param profile The confirmed snapshot or `nil` for cancellation.
 */
- (void)finishDeletionAlert:(UIAlertController *)alert confirmedProfile:(nullable LWAccountProfile *)profile;
@end

/// Supply only the dismissal flag that a detached sheet cannot receive from a presenter.
@interface LWAccountSwipePage : LWAccountViewController
/// True during the outgoing part of a simulated dismissal, initially false.
@property (nonatomic) BOOL swiping;
/// Start a reversible disappearance through UIKit's appearance forwarding API.
- (void)beginSwipe;
/**
 Finish the outgoing transition or reverse it before it completes.
 @param canceled `YES` returns to the form. `NO` completes the dismissal.
 */
- (void)endSwipeCanceled:(BOOL)canceled;
@end

@implementation LWAccountSwipePage
/// Return whether this fixture is leaving or UIKit reports a dismissal of its own.
- (BOOL)isBeingDismissed { return self.swiping || [super isBeingDismissed]; }

- (void)beginSwipe {
    self.swiping = YES;
    [self beginAppearanceTransition:NO animated:YES];
}

- (void)endSwipeCanceled:(BOOL)canceled {
    if (canceled) {
        self.swiping = NO;
        /// Reverse the pending transition before its single completion.
        [self beginAppearanceTransition:YES animated:YES];
    }
    [self endAppearanceTransition];
    self.swiping = NO;
}
@end

/// All state, including the deferred service and the navigation stack, belongs to one test.
@interface LWAccountTests : XCTestCase
/// Unconnected service that never opens the network or a database.
@property (nonatomic, strong) LWOfflineAccountService *service;
/// The real account state machine, initially a guest with one favorite.
@property (nonatomic, strong) LWAccountSession *session;
/// Disposable identity with no avatar, independent of the current session.
@property (nonatomic, strong) LWAccountProfile *member;
/// Guest-only subscriptions used to detect accidental data loss or merging.
@property (nonatomic, strong) NSSet<NSString *> *guest;
/// Existing account subscriptions, disjoint from the guest's.
@property (nonatomic, strong) NSSet<NSString *> *account;
/// Retains the navigation controller only for tests exercising the view.
@property (nonatomic, strong) UINavigationController *sheet;
@end

@implementation LWAccountTests
/// No fixture depends on persistent user state, credentials or application configuration.
- (void)setUp {
    [super setUp];
    self.service = LWOfflineAccountService.new;
    self.guest = [NSSet setWithObject:@"guest-podcast"];
    self.account = [NSSet setWithObject:@"member-podcast"];
    self.member = [[LWAccountProfile alloc] initWithIdentifier:@"member" username:@"listener" email:@"listener@example.org" avatarURL:nil];
    self.session = [[LWAccountSession alloc] initWithService:self.service profile:nil favorites:self.guest];
}

/// Drop outstanding replies and UIKit observers even if an assertion fails midway.
- (void)tearDown {
    self.sheet = nil;
    self.session = nil;
    self.service = nil;
    self.member = nil;
    self.guest = nil;
    self.account = nil;
    [super tearDown];
}

/**
 Open the production entry point with a local symbol as app artwork.
 @returns The detached root with its notification observer installed.
 */
- (LWAccountViewController *)openSheet {
    return [self openSheetWithPageClass:LWAccountViewController.class];
}

/**
 Keep the same service and session when constructing a fresh navigation stack.
 @param pageClass Production controller or its detached swipe fixture.
 @returns The loaded account page from the real sheet factory.
 */
- (LWAccountViewController *)openSheetWithPageClass:(Class)pageClass {
    self.sheet = [pageClass sheetWithSession:self.session appIcon:[UIImage systemImageNamed:@"waveform"]];
    /// A window is intentionally absent so the tests never present a keyboard or an alert.
    LWAccountViewController *page = (LWAccountViewController *)self.sheet.topViewController;
    [page loadViewIfNeeded];
    return page;
}

/**
 Establish an initial appearance before exercising a dismissal without a window.
 @returns A sheet root with only the dismissal flag controlled by the test.
 */
- (LWAccountSwipePage *)openSwipePage {
    /// Start the child appearance without a presenter or a window.
    LWAccountSwipePage *page = (LWAccountSwipePage *)[self openSheetWithPageClass:LWAccountSwipePage.class];
    [page beginAppearanceTransition:YES animated:NO];
    [page endAppearanceTransition];
    return page;
}

/**
 Enter valid data into the mounted fields only and trigger real validation.
 @param page A credential page before submission.
 */
- (void)fill:(LWAccountViewController *)page {
    page.form.username.text = @" listener ";
    page.form.password.text = @" secret ";
    page.form.email.text = @"listener@example.org";
    [page edited];
    XCTAssertTrue(page.form.primary.enabled);
}

/**
 Deliver one response, allowing a synchronous follow-up request to replace the callback.
 @param result Classification to deliver to the current operation.
 @param profile An authenticated response, otherwise `nil`.
 @param favorites A complete subscription list, otherwise `nil`.
 */
- (void)reply:(LWAccountResult)result profile:(LWAccountProfile *)profile favorites:(NSSet<NSString *> *)favorites {
    /// Hold the callback through nested requests, such as revocation after deletion.
    LWAccountReply reply = self.service.reply;
    if (!reply) { XCTFail(@"No pending account request"); return; }
    reply(result, profile, favorites);
}

/**
 Record keyboard focus without raising a keyboard. A disabled field refuses focus as UIKit does.
 @returns The fields in the order they received focus, growing until the test ends.
 */
- (NSMutableArray<UITextField *> *)recordFocus {
    /// The replacement writes here for the rest of the test.
    NSMutableArray<UITextField *> *focused = NSMutableArray.new;
    /// Production creates its own fields, so only the class can be observed.
    Method method = class_getInstanceMethod(UITextField.class, @selector(becomeFirstResponder));
    /// Teardown restores this implementation for every later test.
    IMP original = method_setImplementation(method, imp_implementationWithBlock(^BOOL(UITextField *field) {
        if (!field.enabled) return NO;
        [focused addObject:field];
        return YES;
    }));
    [self addTeardownBlock:^{ imp_removeBlock(method_setImplementation(method, original)); }];
    return focused;
}

/**
 Press Return in a field through its production delegate.
 @param field Mounted field that currently holds the cursor.
 */
- (void)pressReturn:(UITextField *)field {
    XCTAssertFalse([field.delegate textFieldShouldReturn:field]);
}

/// The dispatch boundary applies the same rules as the fields, including pasted whitespace.
- (void)testValidationAndCredentialNormalization {
    XCTAssertFalse(LWAccountCanSubmit(LWAccountLogin, @"a", @"pw", @""));
    XCTAssertFalse(LWAccountCanSubmit(LWAccountLogin, @"ab", @"x", @""));
    XCTAssertTrue(LWAccountCanSubmit(LWAccountLogin, @"ab", @" x", @""));
    XCTAssertFalse(LWAccountCanSubmit(LWAccountSignup, @"ab", @"pw", @""));
    XCTAssertFalse(LWAccountCanSubmit(LWAccountDelete, @"ab", @"pw", self.member.email));
    for (NSString *invalid in @[@"missing", @"a@b", @"a@b.technology", @" a@b.com", @"a@b..org", @"a b@example.org"]) {
        XCTAssertFalse(LWAccountCanSubmit(LWAccountReset, @"", @"", invalid), @"%@", invalid);
        [self.session submit:LWAccountSignup username:@"ab" password:@"pw" email:invalid];
    }
    XCTAssertEqual(self.service.attempts, 0u);
    [self.session submit:LWAccountSignup username:@"  ab " password:@" pw " email:@"me+tag@example.info"];
    XCTAssertEqualObjects(self.service.request.username, @"  ab ");
    XCTAssertEqualObjects(self.service.request.password, @" pw ");
    XCTAssertEqualObjects(self.service.request.email, @"me+tag@example.info");
    [self.session leaveForm];
    XCTAssertTrue(self.service.request.isCancelled);
    XCTAssertEqual(self.service.request.password.length, 0u);
    [self.session submit:LWAccountReset username:@"ab" password:@"pw" email:@"me@example.org"];
    XCTAssertEqualObjects(self.service.request.email, @"me@example.org");
    XCTAssertEqual(self.service.request.username.length, 0u);
    XCTAssertEqual(self.service.request.password.length, 0u);
}

/// Failed upgrades never expose a partial profile. A successful upgrade keeps the guest list.
- (void)testRegistrationRetriesKeepGuestFavoritesAndConfirmOverForm {
    /// Start at login just as the settings entry point does.
    LWAccountViewController *page = self.openSheet;
    [page secondaryAction];
    /// The form instance must survive retries and the final confirmation.
    LWAccountForm *signup = page.form;
    XCTAssertEqual(signup.operation, LWAccountSignup);
    XCTAssertEqualObjects(signup.password.textContentType, UITextContentTypeNewPassword);
    XCTAssertTrue(signup.password.secureTextEntry);
    XCTAssertFalse(signup.primary.enabled);
    [self fill:page];
    /// The spinner leaves the registration title in place.
    NSString *title = signup.primary.configuration.title;
    /// Distinct errors must remain distinguishable after localization.
    NSMutableSet<NSString *> *messages = NSMutableSet.new;
    for (NSNumber *error in @[@(LWAccountUsernameTaken), @(LWAccountEmailTaken), @(LWAccountNetworkFailure), @(LWAccountFailure)]) {
        [page submit];
        XCTAssertEqual(self.service.request.operation, LWAccountSignup);
        XCTAssertEqualObjects(self.service.request.guestFavorites, self.guest);
        XCTAssertTrue(signup.primary.configuration.showsActivityIndicator);
        XCTAssertEqualObjects(signup.primary.configuration.title, title);
        [self reply:error.integerValue profile:self.member favorites:self.account];
        XCTAssertNil(self.session.profile);
        XCTAssertEqualObjects(self.session.favorites, self.guest);
        XCTAssertEqual(page.form, signup);
        XCTAssertNil(page.confirmation);
        XCTAssertTrue(signup.primary.enabled);
        XCTAssertEqualObjects(signup.password.text, @" secret ");
        XCTAssertGreaterThan(signup.feedback.text.length, 0u);
        if (signup.feedback.text) [messages addObject:signup.feedback.text];
    }
    XCTAssertEqual(messages.count, 4u);
    [page submit];
    [self reply:LWAccountSuccess profile:self.member favorites:self.account];
    XCTAssertEqual(self.session.profile, self.member);
    XCTAssertEqualObjects(self.session.favorites, self.guest);
    XCTAssertEqual(page.form, signup);
    XCTAssertEqual(page.confirmation.actions.count, 1u);
    XCTAssertGreaterThan(page.confirmation.message.length, 0u);
    [page submit];
    XCTAssertEqual(self.service.attempts, 5u);
}

/// Simultaneous keyboard and button submissions cannot dispatch twice or merge guest favorites.
- (void)testLoginRejectsDuplicateSubmissionAndReplacesFavorites {
    /// Exercise the text field delegate and the action gate on a single page.
    LWAccountViewController *page = self.openSheet;
    XCTAssertFalse(page.form.primary.enabled);
    [self fill:page];
    /// The spinner temporarily replaces the label only for sign-in.
    NSString *title = page.form.primary.configuration.title;
    /// Return on the last field submits even without a visible keyboard.
    UITextField *password = page.form.password;
    XCTAssertEqual(page.form.username.returnKeyType, UIReturnKeyNext);
    XCTAssertEqual(password.returnKeyType, UIReturnKeyGo);
    [password.delegate textFieldShouldReturn:password];
    [page edited];
    [page submit];
    [password.delegate textFieldShouldReturn:password];
    [self.session submit:LWAccountLogin username:@"ab" password:@"pw" email:@""];
    XCTAssertEqual(self.service.attempts, 1u);
    XCTAssertTrue(page.form.primary.configuration.showsActivityIndicator);
    XCTAssertNotEqualObjects(page.form.primary.configuration.title, title);
    XCTAssertFalse(page.form.primary.enabled);
    XCTAssertFalse(password.enabled);
    XCTAssertEqual(self.service.request.guestFavorites.count, 0u);
    [self reply:LWAccountInvalidCredentials profile:nil favorites:nil];
    /// Keep the rejected credentials available for correction.
    NSString *invalid = page.form.feedback.text;
    XCTAssertGreaterThan(invalid.length, 0u);
    XCTAssertEqualObjects(password.text, @" secret ");
    XCTAssertTrue(password.enabled);
    [page edited];
    XCTAssertEqual(page.form.feedback.text.length, 0u);
    [page submit];
    [self reply:LWAccountNetworkFailure profile:nil favorites:nil];
    XCTAssertNotEqualObjects(page.form.feedback.text, invalid);
    [page submit];
    [self reply:LWAccountSuccess profile:self.member favorites:nil];
    XCTAssertNil(self.session.profile);
    XCTAssertEqualObjects(self.session.favorites, self.guest);
    [page submit];
    [self reply:LWAccountSuccess profile:self.member favorites:self.account];
    XCTAssertEqual(self.session.profile, self.member);
    XCTAssertEqualObjects(self.session.favorites, self.account);
    XCTAssertEqual(password.text.length, 0u);
    XCTAssertEqual(self.service.request.password.length, 0u);
    [self reply:LWAccountSuccess profile:self.member favorites:self.guest];
    XCTAssertEqualObjects(self.session.favorites, self.account);
}

/// A canceled login cannot steal a live reset or close its success acknowledgment.
- (void)testNavigationIgnoresLateLoginAndResetReplies {
    /// Retain the canceled request and its callback independently of the replacement.
    LWAccountViewController *page = self.openSheet;
    [self fill:page];
    [page submit];
    /// Token invalidation also tells the service to drop external changes.
    LWAccountRequest *login = self.service.request;
    /// An uncooperative service may still deliver this callback.
    LWAccountReply late = self.service.reply;
    [page resetPassword];
    XCTAssertTrue(login.isCancelled);
    XCTAssertEqual(page.form.operation, LWAccountReset);
    XCTAssertEqual(page.form.fields.count, 1u);
    XCTAssertEqual(page.form.email.keyboardType, UIKeyboardTypeEmailAddress);
    [self fill:page];
    [page submit];
    if (!late) { XCTFail(@"Expected a deferred login"); return; }
    late(LWAccountSuccess, self.member, self.account);
    XCTAssertNil(self.session.profile);
    XCTAssertEqual(self.session.pending, LWAccountReset);
    XCTAssertTrue(page.form.primary.configuration.showsActivityIndicator);
    [page secondaryAction];
    [self reply:LWAccountSuccess profile:nil favorites:nil];
    XCTAssertEqual(page.form.operation, LWAccountLogin);
    XCTAssertNil(page.confirmation);
    XCTAssertEqualObjects(self.session.favorites, self.guest);
    [page secondaryAction];
    [self fill:page];
    [page submit];
    [page close];
    [self reply:LWAccountSuccess profile:self.member favorites:nil];
    XCTAssertNil(page.confirmation);
    XCTAssertNil(self.session.profile);
}

/// A lost connection differs from an unknown address, and confirmation leaves the form mounted.
- (void)testResetRetryAndConfirmationPreserveGuest {
    /// Keep the address unchanged between consecutive attempts.
    LWAccountViewController *page = self.openSheet;
    [page resetPassword];
    [self fill:page];
    /// The success alert belongs to this exact instance.
    LWAccountForm *reset = page.form;
    [page submit];
    [self reply:LWAccountUnknownEmail profile:nil favorites:nil];
    /// The next failure must not imply that the address is unknown.
    NSString *unknown = reset.feedback.text;
    XCTAssertGreaterThan(unknown.length, 0u);
    [page submit];
    [self reply:LWAccountNetworkFailure profile:nil favorites:nil];
    XCTAssertNotEqualObjects(reset.feedback.text, unknown);
    XCTAssertTrue(reset.primary.enabled);
    [page submit];
    [self reply:LWAccountSuccess profile:nil favorites:nil];
    XCTAssertEqual(page.form, reset);
    XCTAssertEqual(page.confirmation.actions.count, 1u);
    XCTAssertEqual(reset.feedback.text.length, 0u);
    XCTAssertNil(self.session.profile);
    XCTAssertEqualObjects(self.session.favorites, self.guest);
    [self.session replaceProfile:self.member favorites:self.account];
    XCTAssertNil(page.confirmation);
    XCTAssertEqual(page.form.profile, self.member);
}

/// A failed deletion belongs to the confirmed profile. A retry still requires fresh consent.
- (void)testLateDeletionFailureReopensOnProfileUntilRetry {
    [self.session replaceProfile:self.member favorites:self.account];
    /// The closed sheet must ignore the response that the next presentation displays.
    LWAccountViewController *page = self.openSheet;
    [page secondaryAction];
    [page finishDeletionAlert:page.confirmation confirmedProfile:self.member];
    [page close];
    XCTAssertEqual(self.session.pending, LWAccountDelete);
    [self reply:LWAccountFailure profile:nil favorites:nil];
    XCTAssertEqual(self.session.recovery, LWAccountIdle);
    XCTAssertEqual(page.form.feedback.text.length, 0u);
    page = self.openSheet;
    XCTAssertEqual(page.form.profile, self.member);
    XCTAssertEqualObjects(self.session.favorites, self.account);
    XCTAssertGreaterThan(page.form.feedback.text.length, 0u);
    XCTAssertNil(page.confirmation);
    [page secondaryAction];
    XCTAssertEqual(self.service.attempts, 1u);
    [page finishDeletionAlert:page.confirmation confirmedProfile:self.member];
    XCTAssertEqual(self.service.request.operation, LWAccountDelete);
    XCTAssertEqual(page.form.feedback.text.length, 0u);
    [page close];
    page = self.openSheet;
    XCTAssertEqual(page.form.feedback.text.length, 0u);
    XCTAssertTrue(page.form.secondary.configuration.showsActivityIndicator);
    [self reply:LWAccountSuccess profile:nil favorites:nil];
    XCTAssertNil(page.form.profile);
    XCTAssertEqual(self.session.pending, LWAccountLogout);
}

/// The ordinary logout path has no recovery step. Replacement clears both its error and late replies.
- (void)testLateLogoutFailureDoesNotFollowAnotherIdentity {
    [self.session replaceProfile:self.member favorites:self.account];
    /// An ordinary failure must be visible even when the previous page has closed.
    LWAccountViewController *page = self.openSheet;
    [page submit];
    [page close];
    [self reply:LWAccountFailure profile:nil favorites:nil];
    XCTAssertEqual(self.session.completed, LWAccountLogout);
    XCTAssertEqual(self.session.recovery, LWAccountIdle);
    page = self.openSheet;
    XCTAssertGreaterThan(page.form.feedback.text.length, 0u);
    XCTAssertTrue(page.form.primary.enabled);
    /// A replacement must never inherit an error, even if the old callback fires again.
    LWAccountProfile *other = [[LWAccountProfile alloc] initWithIdentifier:@"other" username:@"second" email:@"second@example.org" avatarURL:nil];
    [self.session replaceProfile:other favorites:NSSet.set];
    [self reply:LWAccountNetworkFailure profile:nil favorites:nil];
    XCTAssertEqual(page.form.profile, other);
    XCTAssertEqual(page.form.feedback.text.length, 0u);
    [page close];
    page = self.openSheet;
    XCTAssertEqual(page.form.profile, other);
    XCTAssertEqual(page.form.feedback.text.length, 0u);
}

/// Reversing a swipe must keep both unsubmitted credentials and the original in-flight request.
- (void)testCanceledSwipePreservesPasswordAndPendingLogin {
    /// The same fields must still own the credentials after each reversal.
    LWAccountSwipePage *page = self.openSwipePage;
    [self fill:page];
    /// Retain the original form to detect an unintended rebuild.
    LWAccountForm *login = page.form;
    [page beginSwipe];
    [page endSwipeCanceled:YES];
    XCTAssertEqual(page.form, login);
    XCTAssertEqualObjects(login.password.text, @" secret ");
    [page submit];
    [page beginSwipe];
    [page endSwipeCanceled:YES];
    XCTAssertEqual(self.session.pending, LWAccountLogin);
    XCTAssertFalse(self.service.request.isCancelled);
    XCTAssertEqualObjects(self.service.request.password, login.password.text);
    XCTAssertTrue(login.primary.configuration.showsActivityIndicator);
    [page submit];
    XCTAssertEqual(self.service.attempts, 1u);
    [self reply:LWAccountSuccess profile:self.member favorites:self.account];
    XCTAssertEqual(self.session.profile, self.member);
    XCTAssertEqual(login.password.text.length, 0u);
    XCTAssertEqual(self.openSheet.form.profile, self.member);
}

/// Only the first response during a gesture can be delivered when the same sheet returns.
- (void)testCanceledSwipeDeliversOneLoginResponseAndAllowsRetry {
    /// Keep a failed login pending until the outcome of the gesture is known.
    LWAccountSwipePage *page = self.openSwipePage;
    [self fill:page];
    [page submit];
    [page beginSwipe];
    [self reply:LWAccountInvalidCredentials profile:nil favorites:nil];
    [self reply:LWAccountSuccess profile:self.member favorites:self.account];
    XCTAssertEqual(page.form.feedback.text.length, 0u);
    XCTAssertEqual(self.session.pending, LWAccountLogin);
    [page endSwipeCanceled:YES];
    XCTAssertNil(self.session.profile);
    XCTAssertEqual(self.session.result, LWAccountInvalidCredentials);
    XCTAssertGreaterThan(page.form.feedback.text.length, 0u);
    XCTAssertEqualObjects(page.form.password.text, @" secret ");
    [page submit];
    [page beginSwipe];
    [self reply:LWAccountSuccess profile:self.member favorites:self.account];
    XCTAssertNil(self.session.profile);
    [page endSwipeCanceled:YES];
    XCTAssertEqual(self.session.profile, self.member);
    XCTAssertEqualObjects(self.session.favorites, self.account);
    XCTAssertEqual(page.form.password.text.length, 0u);
}

/// A committed swipe discards a buffered success and prevents late delivery to a new sheet.
- (void)testCompletedSwipeDiscardsLoginAndLateReply {
    /// Capture the response so the old request can fire while its replacement is pending.
    LWAccountSwipePage *page = self.openSwipePage;
    [self fill:page];
    [page submit];
    /// Replaying this callback must never satisfy the next login.
    LWAccountReply late = self.service.reply;
    [page beginSwipe];
    [self reply:LWAccountSuccess profile:self.member favorites:self.account];
    XCTAssertFalse(self.service.request.isCancelled);
    [page endSwipeCanceled:NO];
    XCTAssertTrue(self.service.request.isCancelled);
    XCTAssertEqual(page.form.password.text.length, 0u);
    XCTAssertEqual(self.session.pending, LWAccountIdle);
    XCTAssertEqualObjects(self.session.favorites, self.guest);
    /// A fresh presentation uses the very same session and starts a distinct request.
    LWAccountViewController *next = self.openSheet;
    [self fill:next];
    [next submit];
    if (!late) { XCTFail(@"Expected the original login callback"); return; }
    late(LWAccountSuccess, self.member, self.account);
    XCTAssertNil(self.session.profile);
    XCTAssertEqual(self.session.pending, LWAccountLogin);
    [next close];
    XCTAssertTrue(self.service.request.isCancelled);
    XCTAssertEqual(self.service.request.password.length, 0u);
    XCTAssertEqual(next.form.password.text.length, 0u);
}

/// Reset confirmation waits until the sheet is visible. An explicit close stays final during a swipe.
- (void)testSwipeDelaysConfirmationAndExplicitCloseWins {
    /// A canceled gesture returns to the submitted reset form.
    LWAccountSwipePage *page = self.openSwipePage;
    [page resetPassword];
    [self fill:page];
    [page submit];
    [page beginSwipe];
    [self reply:LWAccountSuccess profile:nil favorites:nil];
    XCTAssertNil(page.confirmation);
    [page endSwipeCanceled:YES];
    XCTAssertEqual(page.form.operation, LWAccountReset);
    XCTAssertEqual(page.confirmation.actions.count, 1u);
    [page close];
    page = self.openSwipePage;
    XCTAssertNil(page.confirmation);
    [self fill:page];
    [page submit];
    [page beginSwipe];
    [page close];
    XCTAssertTrue(self.service.request.isCancelled);
    XCTAssertEqual(page.form.password.text.length, 0u);
    [self reply:LWAccountSuccess profile:self.member favorites:self.account];
    [page endSwipeCanceled:YES];
    XCTAssertNil(self.session.profile);
    XCTAssertNil(page.confirmation);
}

/// A new account supersedes a held registration response and its confirmation.
- (void)testIdentityChangeDiscardsSignupDuringSwipe {
    /// A registration result must never overwrite a replacement session or show its old alert.
    LWAccountSwipePage *page = self.openSwipePage;
    [page secondaryAction];
    [self fill:page];
    [page submit];
    [page beginSwipe];
    [self reply:LWAccountSuccess profile:self.member favorites:nil];
    [self.session replaceProfile:nil favorites:NSSet.set];
    [page endSwipeCanceled:YES];
    XCTAssertTrue(self.service.request.isCancelled);
    XCTAssertNil(self.session.profile);
    XCTAssertEqual(self.session.favorites.count, 0u);
    XCTAssertNil(page.confirmation);
    XCTAssertEqual(page.form.operation, LWAccountLogin);
    XCTAssertEqual(page.form.password.text.length, 0u);
}

/// A profile operation continues through the swipe and keeps its failure even at final dismissal.
- (void)testLogoutFailureDuringCompletedSwipeSurvivesReopening {
    [self.session replaceProfile:self.member favorites:self.account];
    /// The error arrives before disappearance, while the sheet cannot present it.
    LWAccountSwipePage *page = self.openSwipePage;
    [page submit];
    [page beginSwipe];
    [self reply:LWAccountNetworkFailure profile:nil favorites:nil];
    XCTAssertEqual(self.session.completed, LWAccountLogout);
    [page endSwipeCanceled:NO];
    XCTAssertGreaterThan(self.openSheet.form.feedback.text.length, 0u);
}

/// Sign-out is incomplete until the guest has been saved. A retry must not revoke twice.
- (void)testLogoutFailureAndGuestPersistenceRetry {
    [self.session replaceProfile:self.member favorites:self.account];
    /// The same sheet enters the profile for a signed-in identity.
    LWAccountViewController *page = self.openSheet;
    [page submit];
    [self reply:LWAccountNetworkFailure profile:nil favorites:nil];
    XCTAssertEqual(self.session.profile, self.member);
    XCTAssertEqualObjects(self.session.favorites, self.account);
    XCTAssertGreaterThan(page.form.feedback.text.length, 0u);
    [page submit];
    [self reply:LWAccountSuccess profile:nil favorites:nil];
    XCTAssertEqual(self.session.pending, LWAccountSaveGuest);
    XCTAssertEqual(self.session.completed, LWAccountIdle);
    XCTAssertNil(self.session.profile);
    XCTAssertNil(self.service.request.accountID);
    XCTAssertEqual(self.session.favorites.count, 0u);
    [self reply:LWAccountFailure profile:nil favorites:nil];
    XCTAssertEqual(self.session.recovery, LWAccountSaveGuest);
    XCTAssertFalse(page.form.username.enabled);
    [page submit];
    [page submit];
    XCTAssertEqual(self.service.request.operation, LWAccountSaveGuest);
    XCTAssertEqual(self.service.attempts, 4u);
    [self reply:LWAccountSuccess profile:nil favorites:NSSet.set];
    XCTAssertEqual(self.session.recovery, LWAccountIdle);
    XCTAssertEqual(self.session.pending, LWAccountIdle);
    XCTAssertEqual(self.session.completed, LWAccountSaveGuest);
}

/// Cancellation, replacement and duplicate decisions each invalidate the old consent.
- (void)testDeletionCancellationAndIdentityReplacement {
    [self.session replaceProfile:self.member favorites:self.account];
    /// No operation crosses the boundary until the destructive action is confirmed.
    LWAccountViewController *page = self.openSheet;
    [page secondaryAction];
    /// Keep the alert available to simulate a delayed action after cancellation.
    UIAlertController *alert = page.confirmation;
    XCTAssertEqual(alert.actions.count, 2u);
    XCTAssertEqual(alert.actions.firstObject.style, UIAlertActionStyleCancel);
    XCTAssertEqual(alert.actions.lastObject.style, UIAlertActionStyleDestructive);
    [page finishDeletionAlert:alert confirmedProfile:nil];
    [page finishDeletionAlert:alert confirmedProfile:self.member];
    XCTAssertNil(page.confirmation);
    XCTAssertEqual(self.service.attempts, 0u);
    [page secondaryAction];
    alert = page.confirmation;
    /// Even a refreshed snapshot with the same identifier needs its own confirmation.
    LWAccountProfile *updated = [[LWAccountProfile alloc] initWithIdentifier:self.member.identifier username:@"changed" email:self.member.email avatarURL:nil];
    [self.session replaceProfile:updated favorites:NSSet.set];
    [page finishDeletionAlert:alert confirmedProfile:self.member];
    [self.session deleteConfirmedProfile:self.member];
    XCTAssertNil(page.confirmation);
    XCTAssertEqual(page.form.profile, updated);
    XCTAssertEqual(self.session.favorites.count, 0u);
    XCTAssertEqual(self.service.attempts, 0u);
}

/// A confirmed deletion can fail before or after the account itself has been removed.
- (void)testDeletionFailureAndRevocationRetryNeverDeleteTwice {
    [self.session replaceProfile:self.member favorites:self.account];
    /// The first deletion fails, so a second explicit confirmation is required.
    LWAccountViewController *page = self.openSheet;
    [page secondaryAction];
    [page finishDeletionAlert:page.confirmation confirmedProfile:self.member];
    XCTAssertEqual(self.service.request.operation, LWAccountDelete);
    XCTAssertFalse(page.form.primary.enabled);
    XCTAssertTrue(page.form.secondary.configuration.showsActivityIndicator);
    [self reply:LWAccountFailure profile:nil favorites:nil];
    XCTAssertEqual(page.form.profile, self.member);
    XCTAssertGreaterThan(page.form.feedback.text.length, 0u);
    XCTAssertEqualObjects(self.session.favorites, self.account);
    [page secondaryAction];
    [page finishDeletionAlert:page.confirmation confirmedProfile:self.member];
    [self reply:LWAccountSuccess profile:nil favorites:nil];
    XCTAssertNil(self.session.profile);
    XCTAssertNil(page.form.profile);
    XCTAssertEqual(self.session.favorites.count, 0u);
    XCTAssertEqual(self.service.request.operation, LWAccountLogout);
    XCTAssertEqualObjects(self.service.request.accountID, self.member.identifier);
    [self reply:LWAccountFailure profile:nil favorites:nil];
    XCTAssertEqual(self.session.recovery, LWAccountLogout);
    [self.session deleteConfirmedProfile:self.member];
    [page submit];
    XCTAssertEqual(self.service.request.operation, LWAccountLogout);
    XCTAssertEqual(self.service.attempts, 4u);
    [page close];
    [self reply:LWAccountSuccess profile:nil favorites:nil];
    XCTAssertEqual(self.service.request.operation, LWAccountSaveGuest);
    [self reply:LWAccountSuccess profile:nil favorites:nil];
    XCTAssertEqual(self.session.recovery, LWAccountSaveGuest);
    page = self.openSheet;
    XCTAssertGreaterThan(page.form.feedback.text.length, 0u);
    [page submit];
    XCTAssertEqual(self.service.request.operation, LWAccountSaveGuest);
    [self reply:LWAccountSuccess profile:nil favorites:NSSet.set];
    XCTAssertNil(self.session.profile);
    XCTAssertEqual(self.session.recovery, LWAccountIdle);
}

/// Expiration discards the old identity. A newer session always wins over a late guest save.
- (void)testExpiredSessionCannotReplaceNewIdentity {
    [self.session replaceProfile:self.member favorites:self.account];
    [self.session logout];
    [self reply:LWAccountSessionExpired profile:nil favorites:nil];
    XCTAssertNil(self.session.profile);
    XCTAssertEqual(self.session.favorites.count, 0u);
    XCTAssertEqual(self.session.pending, LWAccountSaveGuest);
    [self.session replaceProfile:self.member favorites:self.account];
    XCTAssertTrue(self.service.request.isCancelled);
    [self reply:LWAccountSuccess profile:nil favorites:self.guest];
    XCTAssertEqual(self.session.profile, self.member);
    XCTAssertEqualObjects(self.session.favorites, self.account);
    XCTAssertEqual(self.session.pending, LWAccountIdle);
}

/// A saved guest after expiration cannot turn an unconfirmed deletion into a successful one.
- (void)testExpirationDuringDeletionSurvivesGuestSaveRetry {
    [self.session replaceProfile:self.member favorites:self.account];
    /// A rejected deletion must end with an inline failure and no stale profile.
    LWAccountViewController *page = self.openSheet;
    [page secondaryAction];
    [page finishDeletionAlert:page.confirmation confirmedProfile:self.member];
    [self reply:LWAccountSessionExpired profile:nil favorites:nil];
    XCTAssertEqual(self.session.pending, LWAccountSaveGuest);
    [self reply:LWAccountNetworkFailure profile:nil favorites:nil];
    [page submit];
    XCTAssertEqual(self.service.request.operation, LWAccountSaveGuest);
    [self reply:LWAccountSuccess profile:nil favorites:NSSet.set];
    XCTAssertEqual(self.session.completed, LWAccountDelete);
    XCTAssertEqual(self.session.result, LWAccountSessionExpired);
    XCTAssertEqual(page.form.operation, LWAccountLogin);
    XCTAssertTrue(page.form.username.enabled);
    XCTAssertGreaterThan(page.form.feedback.text.length, 0u);
    XCTAssertEqual(self.service.attempts, 3u);
}

/// A saved guest still needs the deletion error on reopening. The next account must not inherit it.
- (void)testExpiredDeletionReopensOnGuestUntilAnotherAccountSignsIn {
    /// Keep the original account distinct from the one used by the login fixture.
    LWAccountProfile *original = [[LWAccountProfile alloc] initWithIdentifier:@"original" username:@"first" email:@"first@example.org" avatarURL:nil];
    [self.session replaceProfile:original favorites:NSSet.set];
    /// Close the sheet before the service rejects the confirmed deletion.
    LWAccountViewController *page = self.openSheet;
    [page secondaryAction];
    [page finishDeletionAlert:page.confirmation confirmedProfile:original];
    XCTAssertEqual(self.service.request.operation, LWAccountDelete);
    [page close];
    [self reply:LWAccountSessionExpired profile:nil favorites:nil];
    XCTAssertEqual(self.service.request.operation, LWAccountSaveGuest);
    [self reply:LWAccountSuccess profile:nil favorites:self.guest];
    XCTAssertNil(self.session.profile);
    XCTAssertEqual(self.session.recovery, LWAccountIdle);
    XCTAssertEqual(self.session.completed, LWAccountDelete);
    XCTAssertEqual(self.session.result, LWAccountSessionExpired);
    page = self.openSheet;
    XCTAssertEqual(self.service.attempts, 2u);
    XCTAssertEqual(page.form.operation, LWAccountLogin);
    XCTAssertTrue(page.form.username.enabled);
    XCTAssertNil(page.confirmation);
    XCTAssertEqualObjects(page.form.feedback.text, LWAccountText(@"Couldn’t delete your account. Try again.", @"Deletion failed"));
    [self fill:page];
    [page submit];
    XCTAssertEqual(self.service.request.operation, LWAccountLogin);
    [self reply:LWAccountSuccess profile:self.member favorites:self.account];
    page = self.openSheet;
    XCTAssertEqual(page.form.profile, self.member);
    XCTAssertEqual(page.form.feedback.text.length, 0u);
    XCTAssertEqual(self.service.attempts, 3u);
}

/// A deletion error that arrives during dismissal survives reopening until the listener changes forms.
- (void)testExpiredDeletionSurvivesCompletedSwipeUntilNavigationAndAccountChange {
    /// The account used for the later login must differ from the one selected for deletion.
    LWAccountProfile *original = [[LWAccountProfile alloc] initWithIdentifier:@"original" username:@"first" email:@"first@example.org" avatarURL:nil];
    [self.session replaceProfile:original favorites:NSSet.set];
    /// Keep the original sheet in transition until guest persistence finishes.
    LWAccountSwipePage *page = self.openSwipePage;
    [page secondaryAction];
    [page finishDeletionAlert:page.confirmation confirmedProfile:original];
    XCTAssertEqual(self.service.request.operation, LWAccountDelete);
    [page beginSwipe];
    [self reply:LWAccountSessionExpired profile:nil favorites:nil];
    XCTAssertEqual(self.service.request.operation, LWAccountSaveGuest);
    [self reply:LWAccountSuccess profile:nil favorites:self.guest];
    XCTAssertNil(self.session.profile);
    XCTAssertEqual(self.session.pending, LWAccountIdle);
    XCTAssertEqual(self.session.recovery, LWAccountIdle);
    XCTAssertEqual(self.session.completed, LWAccountDelete);
    XCTAssertEqual(self.session.result, LWAccountSessionExpired);
    [page endSwipeCanceled:NO];
    XCTAssertEqual(self.session.completed, LWAccountDelete);
    XCTAssertEqual(self.session.result, LWAccountSessionExpired);
    /// A fresh sheet reads the outcome from the same session without repeating the deletion.
    LWAccountViewController *next = self.openSheet;
    XCTAssertEqual(next.form.operation, LWAccountLogin);
    XCTAssertEqualObjects(next.form.feedback.text, LWAccountText(@"Couldn’t delete your account. Try again.", @"Deletion failed"));
    XCTAssertNil(next.confirmation);
    [next resetPassword];
    XCTAssertEqual(next.form.operation, LWAccountReset);
    XCTAssertEqual(next.form.feedback.text.length, 0u);
    XCTAssertEqual(self.session.completed, LWAccountIdle);
    [next secondaryAction];
    XCTAssertEqual(next.form.operation, LWAccountLogin);
    XCTAssertEqual(next.form.feedback.text.length, 0u);
    [next close];
    next = self.openSheet;
    XCTAssertEqual(next.form.feedback.text.length, 0u);
    XCTAssertEqual(self.service.attempts, 2u);
    [self fill:next];
    [next submit];
    XCTAssertEqual(self.service.request.operation, LWAccountLogin);
    [self reply:LWAccountSuccess profile:self.member favorites:self.account];
    next = self.openSheet;
    XCTAssertEqual(next.form.profile, self.member);
    XCTAssertEqual(next.form.feedback.text.length, 0u);
    XCTAssertEqual(self.service.attempts, 3u);
}

/// Focus starts on the first field, follows Return, and lands on the field that a rejection names.
- (void)testKeyboardFocusFollowsReturnNavigationAndRejections {
    NSMutableArray<UITextField *> *focused = self.recordFocus;
    /// A hidden window satisfies the production check without showing anything.
    UIWindow *host = [[UIWindow alloc] initWithFrame:CGRectMake(0, 0, 414, 896)];
    LWAccountViewController *page = self.openSheet;
    self.sheet.view.frame = host.bounds;
    [host addSubview:self.sheet.view];
    [self.sheet.view layoutIfNeeded];
    XCTAssertEqual(page.view.window, host);
    XCTAssertTrue(host.hidden);
    [page viewDidAppear:NO];
    XCTAssertEqual(focused.lastObject, page.form.username);
    [self fill:page];
    [self pressReturn:page.form.username];
    XCTAssertEqual(focused.lastObject, page.form.password);
    XCTAssertEqual(self.service.attempts, 0u);
    [self pressReturn:page.form.password];
    XCTAssertEqual(self.service.attempts, 1u);
    /// Neither Return nor a second appearance may move the cursor while a request is pending.
    NSUInteger moves = focused.count;
    [self pressReturn:page.form.username];
    [page viewDidAppear:NO];
    XCTAssertEqual(focused.count, moves);
    [self reply:LWAccountInvalidCredentials profile:nil favorites:nil];
    XCTAssertEqual(focused.count, moves + 1);
    XCTAssertEqual(focused.lastObject, page.form.password);
    [page secondaryAction];
    XCTAssertEqual(page.form.operation, LWAccountSignup);
    XCTAssertEqual(focused.lastObject, page.form.username);
    [self fill:page];
    [self pressReturn:page.form.username];
    XCTAssertEqual(focused.lastObject, page.form.password);
    [self pressReturn:page.form.password];
    XCTAssertEqual(focused.lastObject, page.form.email);
    XCTAssertEqual(self.service.attempts, 1u);
    [self pressReturn:page.form.email];
    XCTAssertEqual(self.service.request.operation, LWAccountSignup);
    [self reply:LWAccountUsernameTaken profile:nil favorites:nil];
    XCTAssertEqual(focused.lastObject, page.form.username);
    [page submit];
    [self reply:LWAccountEmailTaken profile:nil favorites:nil];
    XCTAssertEqual(focused.lastObject, page.form.email);
    /// A connection failure names no field.
    moves = focused.count;
    [page submit];
    [self reply:LWAccountNetworkFailure profile:nil favorites:nil];
    XCTAssertEqual(focused.count, moves);
    [page resetPassword];
    XCTAssertEqual(focused.count, moves + 1);
    XCTAssertEqual(focused.lastObject, page.form.email);
    [self fill:page];
    [self pressReturn:page.form.email];
    XCTAssertEqual(self.service.request.operation, LWAccountReset);
    [self reply:LWAccountUnknownEmail profile:nil favorites:nil];
    XCTAssertEqual(focused.count, moves + 2);
    XCTAssertEqual(focused.lastObject, page.form.email);
    /// A profile has no field to focus.
    [self.session replaceProfile:self.member favorites:self.account];
    [page viewDidAppear:NO];
    XCTAssertEqual(page.form.profile, self.member);
    XCTAssertEqual(focused.count, moves + 2);
    [self.sheet.view removeFromSuperview];
}

/// A signup that has reached the server cannot be canceled. Its outcome belongs to whichever sheet is open.
- (void)testSentSignupIgnoresNavigationAndReportsOnReopenedSheet {
    LWAccountViewController *page = self.openSheet;
    for (NSNumber *outcome in @[@(LWAccountUsernameTaken), @(LWAccountSuccess)]) {
        [page secondaryAction];
        XCTAssertEqual(page.form.operation, LWAccountSignup);
        XCTAssertEqual(page.form.feedback.text.length, 0u);
        [self fill:page];
        [page submit];
        /// Only the adapter's acceptance marks the point of no return.
        LWAccountRequest *sent = self.service.request;
        __block BOOL accepted = NO;
        [sent resolveIdentityWithDecision:^(BOOL decision) { accepted = decision; }];
        XCTAssertTrue(accepted);
        XCTAssertEqual(sent.password.length, 0u);
        /// Both ways back and the close action leave the request alone.
        LWAccountForm *signup = page.form;
        NSUInteger attempts = self.service.attempts;
        [page secondaryAction];
        [page resetPassword];
        XCTAssertEqual(page.form, signup);
        [page close];
        XCTAssertEqual(signup.password.text.length, 0u);
        XCTAssertEqual(self.session.pending, LWAccountSignup);
        XCTAssertFalse(sent.isCancelled);
        page = self.openSheet;
        XCTAssertTrue(page.form.primary.configuration.showsActivityIndicator);
        XCTAssertFalse(page.form.username.enabled);
        [page submit];
        [self.session submit:LWAccountLogin username:@"ab" password:@"pw" email:@""];
        XCTAssertEqual(self.service.attempts, attempts);
        /// The rejection leaves the guest able to register again in the next pass.
        BOOL registered = outcome.integerValue == LWAccountSuccess;
        [self reply:outcome.integerValue profile:registered ? self.member : nil favorites:nil];
        XCTAssertEqual(self.session.profile, registered ? self.member : nil);
        XCTAssertEqualObjects(self.session.favorites, self.guest);
        XCTAssertEqual(page.confirmation != nil, registered);
        XCTAssertEqual(page.form.feedback.text.length > 0, !registered);
        XCTAssertFalse(page.form.primary.configuration.showsActivityIndicator);
    }
}

/// A failure that arrives without a sheet is shown once, on the form it belongs to.
- (void)testFailedSignupIsReportedWhenTheSheetOpensAgain {
    LWAccountViewController *page = self.openSheet;
    [page secondaryAction];
    [self fill:page];
    [page submit];
    [self.service.request resolveIdentityWithDecision:^(BOOL accepted) { XCTAssertTrue(accepted); }];
    [page close];
    [self reply:LWAccountUsernameTaken profile:nil favorites:nil];
    page = self.openSheet;
    XCTAssertEqual(page.form.operation, LWAccountSignup);
    XCTAssertTrue(page.form.feedback.text.length > 0);
    XCTAssertTrue(page.form.username.enabled);
    [page close];
    page = self.openSheet;
    XCTAssertEqual(page.form.operation, LWAccountLogin);
    XCTAssertEqual(page.form.feedback.text.length, 0u);
}

/// A replacement account without an image must never leave the previous account's image visible.
- (void)testProfileImageFallbackAndReplacement {
    /// A cached image keeps the page off the network.
    NSURL *url = [NSURL URLWithString:@"https://avatar.invalid/account"];
    UIImage *photo = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(8, 8)] imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [UIColor.blueColor setFill];
        [context fillRect:CGRectMake(0, 0, 8, 8)];
    }];
    [[LWArtworkLoader.shared valueForKey:@"images"] setObject:photo forKey:@[url, @(LWAccountAvatarPixels)]];
    [self.session replaceProfile:self.member favorites:self.account];
    LWAccountViewController *page = self.openSheet;
    XCTAssertTrue(page.form.portrait.image.isSymbolImage);
    LWAccountProfile *other = [[LWAccountProfile alloc] initWithIdentifier:@"replacement" username:@"other" email:@"other@example.org" avatarURL:url];
    [self.session replaceProfile:other favorites:NSSet.set];
    XCTAssertEqual(page.form.portrait.image, photo);
    [self.session replaceProfile:self.member favorites:self.account];
    XCTAssertTrue(page.form.portrait.image.isSymbolImage);
}

/// The hostless test target must carry its own localized account table in both languages.
- (void)testAccountTableLivesInClassBundle {
    /// Look up the class bundle exactly as production does, independent of the runner's language.
    NSBundle *bundle = [NSBundle bundleForClass:LWAccountForm.class];
    for (NSString *locale in @[@"en", @"de"]) {
        /// Reading a language-specific bundle prevents fallback from hiding a missing translation.
        NSURL *url = [bundle URLForResource:locale withExtension:@"lproj"];
        XCTAssertNotNil(url, @"Missing %@ resources", locale);
        if (!url) continue;
        /// A missing key must differ from the English source text as well.
        NSBundle *local = [NSBundle bundleWithURL:url];
        XCTAssertEqualObjects([local localizedStringForKey:@"Sign In" value:@"missing" table:@"Account"],
                              [locale isEqualToString:@"de"] ? @"Anmelden" : @"Sign In");
    }
}
@end
