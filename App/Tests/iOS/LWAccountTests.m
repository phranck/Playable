#import <XCTest/XCTest.h>
#import "../../iOS/Account/LWAccountViewController.h"
#import "../../iOS/Account/LWAccountForm.h"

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
    self.member = [[LWAccountProfile alloc] initWithIdentifier:@"member" username:@"listener" email:@"listener@example.org" avatarData:nil];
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
    self.sheet = [LWAccountViewController sheetWithSession:self.session appIcon:[UIImage systemImageNamed:@"waveform"]];
    /// A window is intentionally absent so the tests never present a keyboard or an alert.
    LWAccountViewController *page = (LWAccountViewController *)self.sheet.topViewController;
    [page loadViewIfNeeded];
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
    LWAccountProfile *updated = [[LWAccountProfile alloc] initWithIdentifier:self.member.identifier username:@"changed" email:self.member.email avatarData:nil];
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

/// A corrupt replacement avatar must never leave the previous account's image visible.
- (void)testProfileImageFallbackAndReplacement {
    [self.session replaceProfile:self.member favorites:self.account];
    /// The missing image path uses a symbol.
    LWAccountViewController *page = self.openSheet;
    XCTAssertTrue(page.form.portrait.image.isSymbolImage);
    /// Render a private raster in memory so decoding cannot depend on application assets.
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(8, 8)];
    /// A solid square is sufficient to distinguish real image data from a symbol.
    NSData *image = [renderer PNGDataWithActions:^(UIGraphicsImageRendererContext *context) {
        [UIColor.blueColor setFill];
        [context fillRect:renderer.format.bounds];
    }];
    for (NSData *bytes in @[image, [@"broken" dataUsingEncoding:NSUTF8StringEncoding]]) {
        /// Every update replaces the visible identity and its image together.
        LWAccountProfile *profile = [[LWAccountProfile alloc] initWithIdentifier:@"replacement" username:@"other" email:@"other@example.org" avatarData:bytes];
        [self.session replaceProfile:profile favorites:NSSet.set];
        XCTAssertNotNil(page.form.portrait.image);
        XCTAssertEqual(page.form.portrait.image.isSymbolImage, bytes != image);
    }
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
