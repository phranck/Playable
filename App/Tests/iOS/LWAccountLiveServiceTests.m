#import <XCTest/XCTest.h>
#import "../../iOS/Account/LWAccountLiveService.h"
#import "PFUser+Podlive.h"
#import "LWChannel.h"

/// Construct a detached manager without invoking its singleton accessor.
@interface LWUserManager (AccountFixture)
/// Initializes the production session queue with no SDK access.
- (instancetype)initSingleton;
@end

/// Local fields model the anonymous link, irreversible username mutation and separate server outcomes.
@interface LWAccountFixtureUser : PFUser
/// Anonymous until the accepted registration sets a username.
@property (nonatomic) BOOL anonymous;
/// Detached display fields bypass Parse's dynamic property forwarding.
@property (nonatomic, strong) NSString *username;
/// Absent for the guest, populated only on successful registration or login.
@property (nonatomic, strong) NSString *email;
/// Number of attempted deletes. Cleanup retries must leave this count unchanged.
@property (nonatomic) NSUInteger deletes;
/// Optional server rejection for deletion.
@property (nonatomic, strong) NSError *deletionError;
/// Guest persistence attempts, initially zero.
@property (nonatomic) NSUInteger saves;
/// Optional guest persistence failure.
@property (nonatomic, strong) NSError *saveError;
/// Hold a guest save to simulate a replacement before the SDK callback.
@property (nonatomic) BOOL delaySave;
/// Pending save reply. Tests consume it once.
@property (nonatomic, copy) PFBooleanResultBlock saved;
@end

@implementation LWAccountFixtureUser
@synthesize anonymous, username, email, deletes, deletionError, saves, saveError, delaySave, saved;
/// Avoid Parse initialization and keep every identity local to this test.
- (BOOL)isLinkedWithAuthType:(NSString *)type { return self.anonymous && [type isEqual:@"anonymous"]; }
/// A premature assignment destroys the guest's link, as in the pinned SDK.
- (void)setUsername:(NSString *)value { username = value; self.anonymous = NO; }
/// Only local anonymous credentials can establish continuity through a save.
- (NSMutableDictionary *)authData {
    return self.anonymous ? [@{@"anonymous":@{@"id":@"local-guest"}} mutableCopy] : NSMutableDictionary.new;
}
/// Count the confirmed operation without deleting any stored object.
- (void)deleteInBackgroundWithBlock:(PFBooleanResultBlock)block {
    self.deletes++;
    block(!self.deletionError, self.deletionError);
}
/// A successful first save installs a local ID before completion.
- (void)saveInBackgroundWithBlock:(PFBooleanResultBlock)block {
    self.saves++;
    if (self.delaySave) { self.saved = block; return; }
    if (!self.saveError && !self.objectId) self.objectId = @"replacement";
    block(!self.saveError, self.saveError);
}
@end

/// Detached push state. No fixture accesses the device installation.
@interface LWAccountFixtureInstallation : PFInstallation
/// Listener persisted by the latest write, initially absent.
@property (nonatomic, copy) NSString *storedID;
/// Snapshot of the last submitted channels.
@property (nonatomic, copy) NSArray *storedChannels;
/// Number of writes, including explicit clears.
@property (nonatomic) NSUInteger writes;
@end

@implementation LWAccountFixtureInstallation
@synthesize storedID, storedChannels, writes;
/// Keep the submitted values separate from subsequent local mutations.
- (void)saveInBackgroundWithBlock:(PFBooleanResultBlock)block {
    self.writes++;
    self.storedID = [self[kUserKeyPath] objectId];
    self.storedChannels = self[kChannelsKeyPath];
    block(YES, nil);
}
@end

/// Only SDK boundaries are replaced. Queueing, cleanup and installation handling stay in the manager.
@interface LWAccountFixtureManager : LWUserManager
/// Simulated SDK state, independent of the catalog's access to a retired account.
@property (nonatomic, strong) LWAccountFixtureUser *active;
/// Replacement installed by a successful local logout. Absent on local failure.
@property (nonatomic, strong) LWAccountFixtureUser *replacement;
/// Optional revocation failure, independent of local success.
@property (nonatomic, strong) NSError *logoutError;
/// Number of revocations, initially zero.
@property (nonatomic) NSUInteger logouts;
/// Number of actual queue entries, independent of the number of cleanup steps.
@property (nonatomic) NSUInteger entries;
/// Local installation initialized by each test.
@property (nonatomic, strong) LWAccountFixtureInstallation *installation;
/// Optional rejection from the password reset transport.
@property (nonatomic, strong) NSError *resetError;
@end

@implementation LWAccountFixtureManager
/// The manager's public getter still applies the retirement rule.
- (PFUser *)accountSessionUser { return self.active; }
/// Count queue entries without replacing serialization.
- (void)performSessionOperation:(LWSessionOperation)operation {
    self.entries++;
    [super performSessionOperation:operation];
}
/// Publish the local replacement before the simulated revocation callback.
- (void)resetAutomaticUser:(LWSessionHandler)completion {
    self.logouts++;
    if (self.replacement) self.active = self.replacement;
    completion(self.logoutError);
}
/// The manager writes only to the fixture installation.
- (PFInstallation *)currentInstallation { return self.installation; }
/// Create a pointer without using the Parse subclass registry.
- (PFUser *)installationUserReferenceWithID:(NSString *)identifier {
    LWAccountFixtureUser *reference = [[LWAccountFixtureUser alloc] initWithClassName:PFUser.parseClassName];
    reference.objectId = identifier;
    return reference;
}
/// Never send a password reset email.
- (void)resetPasswordForEmail:(NSString *)email success:(LWResetPasswordSuccessHandler)success failure:(LWResetPasswordFailureHandler)failure {
    if (self.resetError) failure(self.resetError);
    else success();
}
@end

/// Replace the two network boundaries while retaining the adapter's real decision block.
@interface LWAccountFixtureService : LWAccountLiveService
/// Reply from the detached login command, absent until it reaches the queue.
@property (nonatomic, copy) PFStringResultBlock login;
/// Reply from SDK installation, absent until the session accepts a login.
@property (nonatomic, copy) PFUserResultBlock installationReply;
/// Number of discarded tokens, initially zero.
@property (nonatomic) NSUInteger discards;
@end

@implementation LWAccountFixtureService
/// Discard and sign-in use the same transport but affect different local counters.
- (void)sendCredentials:(NSDictionary *)credentials revoke:(NSString *)token completion:(PFStringResultBlock)completion {
    if (token) { self.discards++; completion(nil, nil); }
    else self.login = completion;
}
/// Tests switch the simulated SDK user before invoking this callback.
- (void)installToken:(NSString *)token completion:(PFUserResultBlock)completion { self.installationReply = completion; }
@end

/// Simulate a reversible server reservation without mutating the SDK user during preparation.
@interface LWAccountFixtureRegistration : NSObject <LWAccountRegistration>
/// Optional failure before acceptance.
@property (nonatomic, strong) NSError *failure;
/// All choices seen when the queue reaches registration.
@property (nonatomic, copy) NSSet *selection;
/// Number of committed registrations, initially zero.
@property (nonatomic) NSUInteger commits;
@end
@implementation LWAccountFixtureRegistration
- (void)prepareRegistration:(LWAccountRequest *)request guest:(PFUser *)guest favorites:(NSSet *)favorites prepared:(LWAccountPrepared)prepared {
    self.selection = favorites;
    if (self.failure) { prepared(nil, self.failure); return; }
    prepared(^(BOOL accepted, PFUserResultBlock completion) {
        if (accepted) {
            self.commits++;
            guest.username = request.username;
            guest.email = request.email;
        }
        completion(accepted ? guest : nil, nil);
    }, nil);
}
@end

/// All accounts, callbacks, installation fields and pending favorites belong to one test.
@interface LWAccountLiveServiceTests : XCTestCase
/// Real serialized manager with detached SDK dependencies.
@property (nonatomic, strong) LWAccountFixtureManager *users;
/// Guest selected at setup, distinct from the guest created by logout.
@property (nonatomic, strong) LWAccountFixtureUser *guest;
/// Existing account with a disjoint selection.
@property (nonatomic, strong) LWAccountFixtureUser *account;
/// Shared selection with persistence disabled.
@property (nonatomic, strong) LWPodcastFavorites *favorites;
/// Real live service with offline transport overrides.
@property (nonatomic, strong) LWAccountFixtureService *service;
/// Registration reservation with no actual account creation.
@property (nonatomic, strong) LWAccountFixtureRegistration *registration;
/// Session shared across simulated presentations.
@property (nonatomic, strong) LWAccountSession *session;
/// Connection error independent of Parse business errors.
@property (nonatomic, strong) NSError *offline;
@end

@implementation LWAccountLiveServiceTests
/// Start with an already saved guest and no queued work.
- (void)setUp {
    [super setUp];
    self.users = [[LWAccountFixtureManager alloc] initSingleton];
    self.users.installation = [[LWAccountFixtureInstallation alloc] initWithClassName:PFInstallation.parseClassName];
    self.users.installation.channels = @[@"old"];
    self.guest = [[LWAccountFixtureUser alloc] initWithClassName:PFUser.parseClassName];
    self.guest.objectId = @"guest";
    self.guest.anonymous = YES;
    self.guest[kChannelsKeyPath] = @[@"guest-show"];
    self.users.active = self.guest;
    self.account = [[LWAccountFixtureUser alloc] initWithClassName:PFUser.parseClassName];
    self.account.objectId = @"account";
    self.account.username = @"listener";
    self.account.email = @"listener@example.test";
    self.account[kChannelsKeyPath] = @[@"own"];
    self.users.replacement = [[LWAccountFixtureUser alloc] initWithClassName:PFUser.parseClassName];
    self.users.replacement.anonymous = YES;
    self.favorites = [[LWPodcastFavorites alloc] initWithUsers:self.users defaults:nil];
    self.registration = LWAccountFixtureRegistration.new;
    self.service = [[LWAccountFixtureService alloc] initWithUsers:self.users favorites:self.favorites registration:self.registration];
    self.session = self.service.accountSession;
    self.offline = [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorNotConnectedToInternet userInfo:nil];
}

/// Release captured replies and notification observers between tests.
- (void)tearDown {
    self.service.login = nil;
    self.service.installationReply = nil;
    self.users.replacement.saved = nil;
    self.session = nil;
    self.service = nil;
    self.favorites = nil;
    self.users = nil;
    self.guest = nil;
    self.account = nil;
    self.registration = nil;
    self.offline = nil;
    [super tearDown];
}

/// Exercise form validation with synthetic inputs only.
- (void)submit:(LWAccountOperation)operation {
    XCTAssertTrue(LWAccountCanSubmit(operation, self.account.username, @"fixture", self.account.email));
    [self.session submit:operation username:self.account.username password:@"fixture" email:self.account.email];
}

/// Consume the response before the adapter can initiate the next transport operation.
- (void)answerLogin {
    PFStringResultBlock response = self.service.login;
    self.service.login = nil;
    XCTAssertNotNil(response);
    if (response) response(@"provisional", nil);
}

/// Replace the guest through the same selection that the catalog publishes.
- (void)selectAccount {
    self.users.active = self.account;
    [self.favorites reload];
    XCTAssertEqualObjects(self.session.profile.identifier, self.account.objectId);
}

/// A buffered reply and a reply arriving after closure both discard their token outside Parse.
- (void)testCanceledLoginNeverInstallsHeldOrLateToken {
    for (NSNumber *held in @[@YES, @NO]) {
        [self submit:LWAccountLogin];
        [self.session deferFormReply:YES];
        if (held.boolValue) [self answerLogin];
        XCTAssertNil(self.service.installationReply);
        [self.session leaveForm];
        if (!held.boolValue) [self answerLogin];
        XCTAssertNil(self.service.installationReply);
        XCTAssertEqual(self.users.accountSessionUser, self.guest);
        XCTAssertEqualObjects(self.session.favorites, [NSSet setWithObject:@"guest-show"]);
        XCTAssertEqual(self.users.installation.writes, 0u);
    }
    XCTAssertEqual(self.service.discards, 2u);
}

/// The SDK switches before its callback. No queued operation may see an unconfirmed transition.
- (void)testReversedSwipeAdoptsLoginBeforeReleasingQueue {
    [self submit:LWAccountLogin];
    [self.session deferFormReply:YES];
    [self answerLogin];
    __block BOOL advanced = NO;
    [self.users performSessionOperation:^(dispatch_block_t done) { advanced = YES; done(); }];
    XCTAssertFalse(advanced);
    XCTAssertNil(self.service.installationReply);
    [self.session deferFormReply:NO];
    PFUserResultBlock installed = self.service.installationReply;
    self.service.installationReply = nil;
    XCTAssertNotNil(installed);
    self.users.active = self.account;
    [self.session leaveForm];
    XCTAssertEqual(self.session.pending, LWAccountLogin);
    XCTAssertNil(self.session.profile);
    XCTAssertFalse(advanced);
    if (installed) installed(self.account, nil);
    XCTAssertTrue(advanced);
    XCTAssertEqualObjects(self.session.profile.identifier, self.account.objectId);
    XCTAssertEqualObjects(self.favorites.channelIDs, [NSSet setWithObject:@"own"]);
    XCTAssertEqualObjects(self.session.favorites, self.favorites.channelIDs);
    XCTAssertEqualObjects(self.users.installation.storedID, self.account.objectId);
    XCTAssertEqualObjects(self.users.installation.storedChannels, @[]);
}

/// A new listener wins even if a successful response was already buffered.
- (void)testExternalReplacementDiscardsPreparedLogin {
    [self submit:LWAccountLogin];
    [self.session deferFormReply:YES];
    [self answerLogin];
    [self selectAccount];
    [self.session deferFormReply:NO];
    XCTAssertEqual(self.service.discards, 1u);
    XCTAssertNil(self.service.installationReply);
    XCTAssertEqualObjects(self.session.favorites, [NSSet setWithObject:@"own"]);
    XCTAssertEqual(self.users.installation.writes, 0u);
}

/// A failed or canceled upgrade cannot strip the provider or leave submitted fields on the guest.
- (void)testRegistrationOnlyMutatesGuestAfterAcceptance {
    self.registration.failure = [NSError errorWithDomain:PFParseErrorDomain code:kPFErrorUsernameTaken userInfo:nil];
    [self submit:LWAccountSignup];
    XCTAssertEqual(self.session.result, LWAccountUsernameTaken);
    self.registration.failure = [NSError errorWithDomain:PFParseErrorDomain code:kPFErrorUserEmailTaken userInfo:nil];
    [self submit:LWAccountSignup];
    XCTAssertEqual(self.session.result, LWAccountEmailTaken);
    self.registration.failure = nil;
    [self.users performSessionOperation:^(dispatch_block_t done) {
        [self submit:LWAccountSignup];
        [self.session deferFormReply:YES];
        done();
    }];
    [self.session leaveForm];
    XCTAssertEqual(self.registration.commits, 0u);
    XCTAssertTrue(self.guest.anonymous);
    XCTAssertNil(self.guest.username);
    XCTAssertNil(self.guest.email);
    XCTAssertEqual(self.users.installation.writes, 0u);
    XCTAssertEqualObjects(self.session.favorites, [NSSet setWithObject:@"guest-show"]);
    [self submit:LWAccountSignup];
    XCTAssertEqual(self.registration.commits, 1u);
    XCTAssertEqual(self.users.currentUser, self.guest);
    XCTAssertEqualObjects(self.session.profile.identifier, self.guest.objectId);
    XCTAssertEqualObjects(self.session.favorites, self.registration.selection);
    XCTAssertEqualObjects(self.users.installation.storedID, self.guest.objectId);
}

/// A late rejection of remote revocation cannot resurrect a detached account or its push channels.
- (void)testLocalLogoutKeepsRevocationErrorAndRetriesOnlyGuestSave {
    [self selectAccount];
    self.users.logoutError = self.offline;
    self.users.replacement.saveError = self.offline;
    [self.session logout];
    XCTAssertEqual(self.users.entries, 1u);
    XCTAssertEqual(self.service.revocationError, self.offline);
    XCTAssertNil(self.session.profile);
    XCTAssertEqual(self.favorites.channelIDs.count, 0u);
    XCTAssertEqual(self.session.recovery, LWAccountSaveGuest);
    XCTAssertNil(self.users.installation.storedID);
    XCTAssertEqualObjects(self.users.installation.storedChannels, @[]);
    self.users.replacement.saveError = nil;
    [self.session retryRecovery];
    XCTAssertEqual(self.users.logouts, 1u);
    XCTAssertEqual(self.users.replacement.saves, 2u);
    XCTAssertEqual(self.session.recovery, LWAccountIdle);
    XCTAssertEqualObjects(self.users.installation.storedID, @"replacement");
}

/// A confirmed deletion immediately retires the account even when the SDK cannot sign it out.
- (void)testDeletedProfileStaysRetiredAcrossLogoutRetry {
    [self selectAccount];
    LWAccountFixtureUser *guest = self.users.replacement;
    self.users.replacement = nil;
    self.users.logoutError = self.offline;
    [self.session deleteConfirmedProfile:self.session.profile];
    XCTAssertEqual(self.session.recovery, LWAccountLogout);
    XCTAssertNil(self.users.currentUser);
    XCTAssertNil(self.session.profile);
    XCTAssertEqual(self.favorites.channelIDs.count, 0u);
    XCTAssertEqual(self.users.entries, 1u);
    self.users.replacement = guest;
    self.users.logoutError = nil;
    [self.session retryRecovery];
    XCTAssertEqual(self.account.deletes, 1u);
    XCTAssertEqual(self.users.logouts, 2u);
    XCTAssertEqual(guest.saves, 1u);
    XCTAssertEqual(self.session.recovery, LWAccountIdle);
    XCTAssertEqualObjects(self.users.installation.storedID, guest.objectId);
}

/// An expired delete recovers the actual replacement guest without confirming deletion.
- (void)testExpiredDeleteWaitsForConfirmedReplacementGuest {
    [self selectAccount];
    self.account.deletionError = [NSError errorWithDomain:PFParseErrorDomain code:kPFErrorInvalidSessionToken userInfo:nil];
    self.users.replacement.delaySave = YES;
    [self.session deleteConfirmedProfile:self.session.profile];
    XCTAssertEqual(self.session.pending, LWAccountSaveGuest);
    XCTAssertEqual(self.users.entries, 1u);
    PFBooleanResultBlock saved = self.users.replacement.saved;
    self.users.replacement.saved = nil;
    XCTAssertNotNil(saved);
    self.users.active = self.guest;
    if (saved) saved(YES, nil);
    XCTAssertTrue(self.session.deletionFailedDueToExpiration);
    XCTAssertEqualObjects(self.session.favorites, [NSSet setWithObject:@"guest-show"]);
    XCTAssertEqualObjects(self.users.installation.storedID, self.guest.objectId);
    XCTAssertEqual(self.account.deletes, 1u);
    XCTAssertEqual(self.users.logouts, 1u);
}

/// A queued deletion can never inherit a new listener, even if its display name matches.
- (void)testQueuedDeletionRejectsReplacementOwner {
    [self selectAccount];
    [self.users performSessionOperation:^(dispatch_block_t done) {
        [self.session deleteConfirmedProfile:self.session.profile];
        self.users.active = self.guest;
        done();
    }];
    XCTAssertEqual(self.account.deletes, 0u);
    XCTAssertEqual(self.guest.deletes, 0u);
    XCTAssertEqual(self.users.logouts, 0u);
    XCTAssertNil(self.session.profile);
    XCTAssertEqualObjects(self.session.favorites, [NSSet setWithObject:@"guest-show"]);
}

/// Parse errors and connection failures must remain distinct without changing the guest.
- (void)testLoginAndResetClassifyTransportAndParseFailures {
    [self submit:LWAccountLogin];
    PFStringResultBlock login = self.service.login;
    self.service.login = nil;
    XCTAssertNotNil(login);
    if (login) login(nil, [NSError errorWithDomain:PFParseErrorDomain code:kPFErrorObjectNotFound userInfo:nil]);
    XCTAssertEqual(self.session.result, LWAccountInvalidCredentials);
    self.users.resetError = [NSError errorWithDomain:PFParseErrorDomain code:kPFErrorUserWithEmailNotFound userInfo:nil];
    [self submit:LWAccountReset];
    XCTAssertEqual(self.session.result, LWAccountUnknownEmail);
    self.users.resetError = self.offline;
    [self submit:LWAccountReset];
    XCTAssertEqual(self.session.result, LWAccountNetworkFailure);
    XCTAssertEqual(self.users.currentUser, self.guest);
    XCTAssertEqual(self.users.installation.writes, 0u);
}

/// Even an expiration reply must wait for the dismissal decision before it replaces the guest.
- (void)testCanceledSignupDiscardsBufferedExpiration {
    self.registration.failure = [NSError errorWithDomain:PFParseErrorDomain code:kPFErrorInvalidSessionToken userInfo:nil];
    [self.users performSessionOperation:^(dispatch_block_t done) {
        [self submit:LWAccountSignup];
        [self.session deferFormReply:YES];
        done();
    }];
    XCTAssertEqual(self.session.pending, LWAccountSignup);
    XCTAssertEqual(self.users.currentUser, self.guest);
    [self.session leaveForm];
    XCTAssertEqual(self.users.logouts, 0u);
    XCTAssertEqual(self.users.installation.writes, 0u);
    XCTAssertEqualObjects(self.session.favorites, [NSSet setWithObject:@"guest-show"]);
    [self submit:LWAccountSignup];
    XCTAssertEqual(self.users.logouts, 1u);
    XCTAssertEqual(self.users.currentUser, self.users.replacement);
    XCTAssertEqual(self.session.result, LWAccountSessionExpired);
    XCTAssertEqual(self.session.completed, LWAccountSignup);
}

/// An absent reservation provider must never fall back to mutating the live guest.
- (void)testUnavailableRegistrationLeavesSavedGuestUntouched {
    self.service = [[LWAccountFixtureService alloc] initWithUsers:self.users favorites:self.favorites registration:nil];
    self.session = self.service.accountSession;
    [self submit:LWAccountSignup];
    XCTAssertEqual(self.session.result, LWAccountFailure);
    XCTAssertTrue(self.guest.anonymous);
    XCTAssertNil(self.guest.username);
    XCTAssertNil(self.guest.email);
    XCTAssertEqual(self.guest.saves, 0u);
    XCTAssertEqual(self.users.installation.writes, 0u);
    XCTAssertEqualObjects(self.session.favorites, [NSSet setWithObject:@"guest-show"]);
}

/// The guest's queued edit survives a canceled upgrade. A later login cannot write it to the account.
- (void)testPendingFavoriteSurvivesCanceledSignupAndStaysOffOtherAccount {
    PFObject *podcast = [[PFObject alloc] initWithClassName:kLWChannelClassName];
    podcast.objectId = @"pending";
    LWChannel *channel = [LWChannel channelWithObject:podcast];
    [self.users performSessionOperation:^(dispatch_block_t done) {
        [self submit:LWAccountSignup];
        [self.session deferFormReply:YES];
        [self.favorites toggleChannel:channel];
        done();
    }];
    XCTAssertTrue(self.favorites.hasPendingChanges);
    XCTAssertTrue([self.registration.selection containsObject:channel.channelId]);
    XCTAssertEqual(self.guest.saves, 0u);
    [self.session leaveForm];
    XCTAssertEqual(self.registration.commits, 0u);
    XCTAssertTrue(self.guest.anonymous);
    XCTAssertEqual(self.guest.saves, 1u);
    XCTAssertTrue([self.session.favorites containsObject:channel.channelId]);
    [self submit:LWAccountLogin];
    [self.favorites toggleChannel:channel];
    XCTAssertTrue(self.favorites.hasPendingChanges);
    [self answerLogin];
    PFUserResultBlock installed = self.service.installationReply;
    self.service.installationReply = nil;
    XCTAssertNotNil(installed);
    self.users.active = self.account;
    if (installed) installed(self.account, nil);
    XCTAssertFalse(self.favorites.hasPendingChanges);
    XCTAssertEqual(self.guest.saves, 1u);
    XCTAssertEqual(self.account.saves, 0u);
    XCTAssertEqualObjects(self.session.favorites, [NSSet setWithObject:@"own"]);
}

/// The session may lose its presenter while Parse is already installing an accepted identity.
- (void)testAcceptedLoginFinishesWhenPresenterReleasesSession {
    __weak LWAccountSession *accepted = self.session;
    @autoreleasepool {
        [self submit:LWAccountLogin];
        [self answerLogin];
        self.session = nil;
    }
    XCTAssertNotNil(accepted);
    PFUserResultBlock installed = self.service.installationReply;
    self.service.installationReply = nil;
    XCTAssertNotNil(installed);
    self.users.active = self.account;
    if (installed) installed(self.account, nil);
    XCTAssertEqualObjects(self.users.installation.storedID, self.account.objectId);
    XCTAssertEqualObjects(self.favorites.channelIDs, [NSSet setWithObject:@"own"]);
    XCTAssertEqualObjects(self.service.accountSession.profile.identifier, self.account.objectId);
}
@end
