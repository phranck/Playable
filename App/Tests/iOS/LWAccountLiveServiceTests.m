#import <XCTest/XCTest.h>
#import "../../iOS/Account/LWAccountLiveService.h"
#import "PFUser+Playable.h"
#import "LWCatalogNotifications.h"
#import "LWChannel.h"

/// Construct a detached manager without invoking its singleton accessor.
@interface LWUserManager (AccountFixture)
/// Initializes the production session queue with no SDK access.
- (instancetype)initSingleton;
@end

/// Local fields model the anonymous link, irreversible username mutation and separate server outcomes.
@interface LWAccountFixtureUser : PFUser
/// Anonymous until a signup sets the username, and again after its failure.
@property (nonatomic) BOOL anonymous;
/// Detached display fields bypass Parse's dynamic property forwarding.
@property (nonatomic, strong) NSString *username;
/// Absent for the guest, populated by a signup or login.
@property (nonatomic, strong) NSString *email;
/// Submitted by a signup only, absent again after its failure.
@property (nonatomic, strong) NSString *password;
/// Number of signups that reached the SDK, initially zero.
@property (nonatomic) NSUInteger signups;
/// Outstanding SDK signup. Tests consume it once.
@property (nonatomic, copy) PFBooleanResultBlock signupReply;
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
@synthesize anonymous, username, email, password, signups, signupReply, deletes, deletionError, saves, saveError, delaySave, saved;
/// Avoid Parse initialization and keep every identity local to this test.
- (BOOL)isLinkedWithAuthType:(NSString *)type { return self.anonymous && [type isEqual:@"anonymous"]; }
/// A premature assignment destroys the guest's link, as in the pinned SDK.
- (void)setUsername:(NSString *)value { username = value; self.anonymous = NO; }
/// Only local anonymous credentials can establish continuity through a save.
- (NSMutableDictionary *)authData {
    return self.anonymous ? [@{@"anonymous":@{@"id":@"local-guest"}} mutableCopy] : NSMutableDictionary.new;
}
/// The signup is irrevocable once it gets here. Tests decide its outcome later.
- (void)signUpInBackgroundWithBlock:(PFBooleanResultBlock)block {
    self.signups++;
    self.signupReply = block;
}
/// Drop a submitted field as Parse does, without restoring the anonymous link.
- (void)revertObjectForKey:(NSString *)key {
    if ([key isEqual:@"username"]) username = nil;
    else if ([key isEqual:@"email"]) self.email = nil;
    else if ([key isEqual:@"password"]) self.password = nil;
    else [super revertObjectForKey:key];
}
/// Only the provider read before the signup can link the guest again.
- (void)restoreAnonymity:(id)provider { self.anonymous = [provider[@"id"] isEqual:@"local-guest"]; }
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
/// Reads the field directly, because the offline test has no dynamic Parse properties.
- (NSArray<NSString *> *)channels { return self[kChannelsKeyPath]; }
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
    self.service = [[LWAccountFixtureService alloc] initWithUsers:self.users favorites:self.favorites];
    self.session = self.service.accountSession;
    self.offline = [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorNotConnectedToInternet userInfo:nil];
}

/// Release captured replies and notification observers between tests.
- (void)tearDown {
    self.service.login = nil;
    self.service.installationReply = nil;
    self.users.replacement.saved = nil;
    self.guest.signupReply = nil;
    self.session = nil;
    self.service = nil;
    self.favorites = nil;
    self.users = nil;
    self.guest = nil;
    self.account = nil;
    self.offline = nil;
    [super tearDown];
}

/// Build the error Parse returns for a revoked or expired token.
- (NSError *)expiredToken {
    return [NSError errorWithDomain:PFParseErrorDomain code:kPFErrorInvalidSessionToken userInfo:nil];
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

/**
 Consume the signup before its result can start the next attempt.
 @param error Rejection or connection failure, or `nil` for a registered guest.
 */
- (void)answerSignup:(NSError *)error {
    PFBooleanResultBlock response = self.guest.signupReply;
    self.guest.signupReply = nil;
    XCTAssertNotNil(response);
    if (response) response(!error, error);
}

/**
 Create a catalog entry that exists only in memory.
 @param identifier Channel ID to follow.
 @returns A channel accepted by the shared selection.
 */
- (LWChannel *)channel:(NSString *)identifier {
    PFObject *podcast = [[PFObject alloc] initWithClassName:kLWChannelClassName];
    podcast.objectId = identifier;
    return [LWChannel channelWithObject:podcast];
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

/// The guest keeps its identity, choices and push channels, including a choice made while Parse is working.
- (void)testSignupKeepsGuestIdentityFavoritesAndInstallation {
    LWChannel *channel = [self channel:@"during-signup"];
    [self submit:LWAccountSignup];
    XCTAssertEqualObjects(self.guest.password, @"fixture");
    [self.favorites toggleChannel:channel];
    XCTAssertNil(self.session.profile);
    XCTAssertEqual(self.guest.saves, 0u);
    [self answerSignup:nil];
    XCTAssertEqual(self.session.result, LWAccountSuccess);
    XCTAssertEqual(self.session.completed, LWAccountSignup);
    XCTAssertEqual(self.users.currentUser, self.guest);
    XCTAssertEqualObjects(self.session.profile.identifier, @"guest");
    XCTAssertEqualObjects(self.session.profile.username, self.account.username);
    /// SHA-256 of `listener@example.test`, independent of the implementation.
    XCTAssertEqualObjects(self.session.profile.avatarURL.absoluteString,
                          @"https://www.gravatar.com/avatar/bd2681d6fb78c2199ebe1f6b47e30b47c80744cb0e2d5ab045109e5ee90f15d9?s=256&d=404");
    XCTAssertEqualObjects(self.session.favorites, ([NSSet setWithObjects:@"guest-show", channel.channelId, nil]));
    XCTAssertEqualObjects(self.users.installation.storedID, @"guest");
    XCTAssertEqualObjects(self.users.installation.storedChannels, @[@"old"]);
    XCTAssertEqual(self.guest.saves, 1u);
    XCTAssertFalse(self.favorites.hasPendingChanges);
}

/// Parse does not restore a saved guest. Without that, a favorite would send the rejected name and a retry would fail.
- (void)testFailedSignupRestoresGuestForFavoritesAndRetry {
    NSArray<NSError *> *failures = @[[NSError errorWithDomain:PFParseErrorDomain code:kPFErrorUsernameTaken userInfo:nil],
                                    [NSError errorWithDomain:PFParseErrorDomain code:kPFErrorUserEmailTaken userInfo:nil], self.offline];
    NSArray<NSNumber *> *results = @[@(LWAccountUsernameTaken), @(LWAccountEmailTaken), @(LWAccountNetworkFailure)];
    [failures enumerateObjectsUsingBlock:^(NSError *failure, NSUInteger index, BOOL *stop) {
        [self submit:LWAccountSignup];
        [self answerSignup:failure];
        XCTAssertEqual(self.session.result, results[index].integerValue);
        XCTAssertNil(self.session.profile);
        XCTAssertTrue(self.guest.anonymous);
        XCTAssertNil(self.guest.username);
        XCTAssertNil(self.guest.email);
        XCTAssertNil(self.guest.password);
    }];
    XCTAssertEqual(self.users.installation.writes, 0u);
    XCTAssertEqual(self.users.logouts, 0u);
    LWChannel *channel = [self channel:@"after-failure"];
    [self.favorites toggleChannel:channel];
    XCTAssertEqual(self.guest.saves, 1u);
    [self submit:LWAccountSignup];
    [self answerSignup:nil];
    XCTAssertEqual(self.guest.signups, 4u);
    XCTAssertEqualObjects(self.session.profile.identifier, @"guest");
    XCTAssertEqualObjects(self.session.favorites, ([NSSet setWithObjects:@"guest-show", channel.channelId, nil]));
}

/// A sent signup ignores the dismissal and still reaches the session that the next form opens with.
- (void)testSignupFinishesAfterFormCloses {
    [self submit:LWAccountSignup];
    [self.session deferFormReply:YES];
    [self.session leaveForm];
    XCTAssertEqual(self.session.pending, LWAccountSignup);
    XCTAssertEqual(self.guest.signups, 1u);
    [self answerSignup:nil];
    XCTAssertEqual(self.session.pending, LWAccountIdle);
    XCTAssertEqualObjects(self.service.accountSession.profile.identifier, @"guest");
    XCTAssertEqualObjects(self.session.favorites, [NSSet setWithObject:@"guest-show"]);
    XCTAssertEqualObjects(self.users.installation.storedID, @"guest");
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
    self.account.deletionError = self.expiredToken;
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

/// A token rejected by the catalog ends the account everywhere. The old deletion consent dies with it.
- (void)testSessionExpiredOutsideAccountPageLeavesOnlyNewGuest {
    [self selectAccount];
    LWAccountProfile *confirmed = self.session.profile;
    XCTestExpectation *recovered = [self expectationForNotification:LWUserSessionRecoveredNotification object:nil handler:nil];
    XCTAssertTrue([self.users recoverFromInvalidSessionError:self.expiredToken]);
    /// The page loses the profile before the new guest has finished saving.
    XCTAssertNil(self.session.profile);
    XCTAssertEqual(self.session.favorites.count, 0u);
    [self waitForExpectations:@[recovered] timeout:5];
    [self.session deleteConfirmedProfile:confirmed];
    XCTAssertEqual(self.session.pending, LWAccountIdle);
    XCTAssertEqual(self.account.deletes, 0u);
    XCTAssertEqual(self.users.logouts, 1u);
    XCTAssertEqual(self.users.currentUser, self.users.replacement);
    XCTAssertEqual(self.users.replacement.saves, 1u);
    XCTAssertEqualObjects(self.users.installation.storedID, @"replacement");
    XCTAssertEqualObjects(self.users.installation.storedChannels, @[]);
}

/// A guest saved by the foreground retry also finishes the logout that was waiting for it.
- (void)testForegroundGuestRetryCompletesPendingLogout {
    [self selectAccount];
    self.users.replacement.saveError = self.offline;
    [self.session logout];
    XCTAssertEqual(self.session.recovery, LWAccountSaveGuest);
    XCTAssertEqual(self.users.sessionRecoveryError, self.offline);
    self.users.replacement.saveError = nil;
    XCTestExpectation *recovered = [self expectationForNotification:LWUserSessionRecoveredNotification object:nil handler:nil];
    [self.users retrySessionRecovery];
    [self waitForExpectations:@[recovered] timeout:5];
    XCTAssertEqual(self.session.recovery, LWAccountIdle);
    XCTAssertEqual(self.session.pending, LWAccountIdle);
    XCTAssertEqual(self.session.completed, LWAccountSaveGuest);
    XCTAssertEqual(self.session.result, LWAccountSuccess);
    XCTAssertEqual(self.users.logouts, 1u);
    XCTAssertEqual(self.users.replacement.saves, 2u);
    XCTAssertEqualObjects(self.users.installation.storedID, @"replacement");
}

/// A name or favorite changed on another device reaches the session. Consent for the old name does not carry over.
- (void)testRefreshedAccountUpdatesProfileAndFavorites {
    [self selectAccount];
    LWAccountProfile *previous = self.session.profile;
    self.account[kChannelsKeyPath] = @[@"own", @"elsewhere"];
    [self.favorites reload];
    XCTAssertEqual(self.session.profile, previous);
    XCTAssertEqualObjects(self.session.favorites, ([NSSet setWithObjects:@"own", @"elsewhere", nil]));
    self.account.username = @"renamed";
    [self.favorites reload];
    XCTAssertEqualObjects(self.session.profile.identifier, previous.identifier);
    XCTAssertEqualObjects(self.session.profile.username, @"renamed");
    XCTAssertEqualObjects(self.session.favorites, ([NSSet setWithObjects:@"own", @"elsewhere", nil]));
    [self.session deleteConfirmedProfile:previous];
    XCTAssertEqual(self.account.deletes, 0u);
}

/// A logout or deletion that never reached the server changes nothing. Each can be repeated.
- (void)testOfflineLogoutAndDeletionKeepAccountUntilRetry {
    [self selectAccount];
    LWAccountFixtureUser *guest = self.users.replacement;
    self.users.replacement = nil;
    self.users.logoutError = self.offline;
    [self.session logout];
    XCTAssertEqual(self.session.completed, LWAccountLogout);
    XCTAssertEqual(self.session.result, LWAccountNetworkFailure);
    XCTAssertEqual(self.users.logouts, 1u);
    self.account.deletionError = self.offline;
    [self.session deleteConfirmedProfile:self.session.profile];
    XCTAssertEqual(self.session.completed, LWAccountDelete);
    XCTAssertEqual(self.session.result, LWAccountNetworkFailure);
    XCTAssertEqual(self.users.logouts, 1u);
    XCTAssertEqual(self.session.recovery, LWAccountIdle);
    XCTAssertEqualObjects(self.session.profile.identifier, self.account.objectId);
    XCTAssertEqualObjects(self.session.favorites, [NSSet setWithObject:@"own"]);
    XCTAssertEqual(self.users.currentUser, self.account);
    XCTAssertEqual(self.users.installation.writes, 0u);
    self.users.replacement = guest;
    self.users.logoutError = nil;
    self.account.deletionError = nil;
    [self.session deleteConfirmedProfile:self.session.profile];
    XCTAssertEqual(self.account.deletes, 2u);
    XCTAssertEqual(self.users.logouts, 2u);
    XCTAssertEqual(self.session.result, LWAccountSuccess);
    XCTAssertNil(self.session.profile);
    XCTAssertEqual(self.users.currentUser, guest);
}

/// An expired guest cannot be registered. The failure stays visible and the replacement guest can register.
- (void)testExpiredGuestSignupReportsFailureAndAllowsRetry {
    [self submit:LWAccountSignup];
    [self answerSignup:self.expiredToken];
    XCTAssertEqual(self.session.completed, LWAccountSignup);
    XCTAssertEqual(self.session.result, LWAccountSessionExpired);
    XCTAssertEqual(self.session.recovery, LWAccountIdle);
    XCTAssertNil(self.session.profile);
    LWAccountFixtureUser *guest = self.users.replacement;
    XCTAssertEqual(self.users.currentUser, guest);
    XCTAssertEqual(guest.saves, 1u);
    [self submit:LWAccountSignup];
    XCTAssertEqual(self.guest.signups, 1u);
    XCTAssertEqual(guest.signups, 1u);
    PFBooleanResultBlock response = guest.signupReply;
    guest.signupReply = nil;
    if (response) response(YES, nil);
    XCTAssertEqual(self.session.result, LWAccountSuccess);
    XCTAssertEqualObjects(self.session.profile.identifier, @"replacement");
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

/// The guest's queued edit survives a signup canceled before it was sent. A later login cannot write it to the account.
- (void)testPendingFavoriteSurvivesCanceledSignupAndStaysOffOtherAccount {
    LWChannel *channel = [self channel:@"pending"];
    [self.users performSessionOperation:^(dispatch_block_t done) {
        [self submit:LWAccountSignup];
        [self.session deferFormReply:YES];
        [self.favorites toggleChannel:channel];
        done();
    }];
    XCTAssertTrue(self.favorites.hasPendingChanges);
    XCTAssertEqual(self.guest.saves, 0u);
    [self.session leaveForm];
    XCTAssertEqual(self.guest.signups, 0u);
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
