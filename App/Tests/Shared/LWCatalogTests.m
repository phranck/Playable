#import <XCTest/XCTest.h>
#import "LWActivitySections.h"
#import "LWChannel+PodcastText.h"
#import "LWBackendSwitch.h"
#import "LWChannel.h"
#import "LWChannelManager.h"
#import "LWLiveQueryClient.h"
#import "LWUserManager.h"
#import "PFUser+Playable.h"
#import "Macros.h"

@interface LWChannelManager (CatalogTesting)
- (instancetype)initSingleton;
/// Delivers a config value the way a finished fetch does.
- (void)takeCorrections:(nullable id)corrections;
@end

@interface LWUserManager (CatalogTesting)
- (instancetype)initSingleton;
#if TARGET_OS_IOS
/// Enter immediately after Parse has replaced the old listener with a local guest.
- (void)startGuestAfterLogout:(PFUser *)guest signedOut:(dispatch_block_t)signedOut completion:(dispatch_block_t)done;
#endif
@end

@interface LWLiveQueryClient (CatalogTesting)
- (instancetype)initSingleton;
- (void)handleMessage:(NSURLSessionWebSocketMessage *)message;
@property (nonatomic, readonly) NSURLSession *session;
@end

/// Keep Parse's local field operations. No save, fetch or logout reaches the SDK's transport.
@interface LWFixtureUser : PFUser
@property (nonatomic) NSInteger saves;
@property (nonatomic) NSInteger fetches;
@property (nonatomic) NSInteger queuedSaves;
/// Lets every queued save end as one the server refuses for good.
@property (nonatomic, strong) NSError *refusal;
/// Delay a single save until the test supplies an explicit result.
@property (nonatomic) BOOL deferSave;
/// Captures only local fixture requests, never a Parse network task.
@property (nonatomic, copy) PFBooleanResultBlock reply;
@property (nonatomic, strong) NSError *saveError;
/// Simulates an unavailable subscription refresh for a guest with a server ID. Defaults to `nil`.
@property (nonatomic, strong) NSError *fetchError;
/// A local provider identity shared only by fixtures representing the same automatic guest.
@property (nonatomic, copy) NSString *anonymousID;
/// Optional server snapshot returned after Parse replays a removal on a missing field.
@property (nonatomic, copy) NSArray<NSString *> *fetchedChannels;
/// Parse forwards these accessors only after initialization. The fixture keeps all three fields in memory.
@property (nonatomic, strong) NSString *username;
/// An isolated value supplied by the test and never sent to Parse.
@property (nonatomic, strong) NSString *password;
/// An isolated registration address.
@property (nonatomic, strong) NSString *email;
/// The test controls when Parse finishes converting a guest to a registered listener.
@property (nonatomic, copy) PFBooleanResultBlock signupReply;
/// Simulates a server that refuses to delete the account. Defaults to `nil`.
@property (nonatomic, strong) NSError *deletionError;
@end

@implementation LWFixtureUser
@synthesize saves, fetches, queuedSaves, refusal, saveError, fetchError, deferSave, reply, anonymousID, fetchedChannels;
@synthesize signupReply, username, password, email, deletionError;

/// Parse strips the anonymous link as soon as the registration name is set.
- (void)setUsername:(NSString *)value {
    username = value;
    self.anonymousID = nil;
}

/// Accept credentials only on the instance that actually reaches the signup call.
- (void)signUpInBackgroundWithBlock:(PFBooleanResultBlock)block {
    self.signupReply = block;
}

/// Drop a submitted field as Parse does, without restoring the anonymous link.
- (void)revertObjectForKey:(NSString *)key {
    if ([key isEqual:@"username"]) username = nil;
    else if ([key isEqual:@"password"]) password = nil;
    else if ([key isEqual:@"email"]) email = nil;
    else [super revertObjectForKey:key];
}

/// Only the provider read before the signup can link the guest again.
- (void)restoreAnonymity:(id)provider { self.anonymousID = provider[@"id"]; }

/// The fixture has no session token. Only its address tells a listener from a guest.
- (BOOL)isAuthenticated { return YES; }

/// Answer without deleting any stored object.
- (void)deleteInBackgroundWithBlock:(PFBooleanResultBlock)block { block(!self.deletionError, self.deletionError); }

/// The fixture has no external authentication providers or Parse session.
- (BOOL)isLinkedWithAuthType:(NSString *)authType {
    return [authType isEqualToString:@"anonymous"] && self.anonymousID.length > 0;
}

/// Return the provider shape used by Parse's local automatic user.
- (NSMutableDictionary *)authData {
    return self.anonymousID ? [@{@"anonymous": @{@"id": self.anonymousID}} mutableCopy] : NSMutableDictionary.new;
}


- (void)saveInBackgroundWithBlock:(PFBooleanResultBlock)block {
    self.saves++;
    if (self.deferSave) {
        self.reply = block;
        return;
    }
    if (!self.saveError && !self.objectId) self.objectId = @"fixture-guest";
    block(!self.saveError, self.saveError);
}
- (void)fetchInBackgroundWithBlock:(PFObjectResultBlock)block {
    self.fetches++;
    if (!self.fetchError && self.fetchedChannels) self[kChannelsKeyPath] = self.fetchedChannels;
    block(self.fetchError ? nil : self, self.fetchError);
}
- (BFTask<NSNumber *> *)saveEventually {
    self.queuedSaves++;
    return self.refusal ? [BFTask taskWithError:self.refusal] : [BFTask taskWithResult:@YES];
}
@end

/// Exercise Parse's local installation fields without consulting the device installation or its transport.
@interface LWFixtureInstallation : PFInstallation
/// Number of explicit clears, independent of how often the installation is saved.
@property (nonatomic) NSInteger clears;
/// Number of attempted writes to the simulated installation store.
@property (nonatomic) NSInteger writes;
/// Owner and channels from the last successful write, independent of later local edits.
@property (nonatomic, copy) NSString *storedUserID;
/// A copy distinguishes a persisted empty list from an absent field.
@property (nonatomic, copy) NSArray<NSString *> *storedChannels;
/// Device token from the last successful write.
@property (nonatomic, copy) NSString *storedToken;
/// An injected write failure leaves the prior snapshot untouched.
@property (nonatomic, strong) NSError *failure;
@end

@implementation LWFixtureInstallation
@synthesize clears, writes, storedUserID, storedChannels, storedToken, failure;

/// Read the SDK field directly because the offline test has no dynamic Parse property forwarding.
- (NSArray<NSString *> *)channels {
    return self[kChannelsKeyPath];
}

/// Count an explicit empty array as a request to drop subscriptions.
- (void)setChannels:(NSArray<NSString *> *)channels {
    if (channels && !channels.count) self.clears++;
    [super setChannels:channels];
}

/// Capture exactly the fields that the session submits for persistence.
- (void)saveInBackgroundWithBlock:(PFBooleanResultBlock)block {
    self.writes++;
    if (!self.failure) {
        self.storedUserID = [self[kUserKeyPath] objectId];
        self.storedChannels = self.channels;
        self.storedToken = self[@"deviceToken"];
    }
    if (block) block(!self.failure, self.failure);
}
@end

@interface LWFixtureSession : LWUserManager
@property (nonatomic, strong) LWFixtureUser *guest;
@property (nonatomic) NSInteger resets;
/// A local sign-out can succeed before the server rejects token revocation.
@property (nonatomic, strong) LWFixtureUser *nextGuest;
/// The result of remote revocation, independent of the local replacement.
@property (nonatomic, strong) NSError *logoutError;
/// In-memory push state with its own simulated persistence.
@property (nonatomic, strong) LWFixtureInstallation *installation;
#if TARGET_OS_IOS
/// Counts reads to catch installation access during ordinary foreground initialization.
@property (nonatomic) NSUInteger installationReads;
/// A pending login cannot change the active user until the test supplies a response.
@property (nonatomic, copy) PFUserResultBlock loginReply;
/// The identity that Parse sees when logout actually starts.
@property (nonatomic, strong) PFUser *logoutListener;
#endif
@end

@implementation LWFixtureSession
/// The manager's own getter still hides a deleted account.
- (PFUser *)accountSessionUser { return self.guest; }
- (void)resetAutomaticUser:(LWSessionHandler)completion {
    self.resets++;
#if TARGET_OS_IOS
    self.logoutListener = self.currentUser;
#endif
    if (self.nextGuest) self.guest = self.nextGuest;
    completion(self.logoutError);
}
/// Every installation operation must go through this detached object.
- (PFInstallation *)currentInstallation {
#if TARGET_OS_IOS
    self.installationReads++;
#endif
    if (!self.installation) self.installation = [[LWFixtureInstallation alloc] initWithClassName:PFInstallation.parseClassName];
    return self.installation;
}

#if TARGET_OS_IOS
/**
 Builds the installation reference directly because the offline session has no Parse subclass registry.
 @param objectID The confirmed listener's nonempty server ID.
 @return A separate fixture user with only the supplied ID.
 */
- (PFUser *)installationUserReferenceWithID:(NSString *)objectID {
    /// The installation must never retain the active listener or its pending changes.
    LWFixtureUser *reference = [[LWFixtureUser alloc] initWithClassName:PFUser.parseClassName];
    reference.objectId = objectID;
    return reference;
}

/// Hold the SDK callback so the test can simulate a login or a rejected password.
- (void)authenticateUsername:(NSString *)username password:(NSString *)password completion:(PFUserResultBlock)completion {
    self.loginReply = completion;
}

/**
 Models PFCurrentUserController assigning the saved user before Parse delivers the Boolean callback.
 @param local The guest with the outstanding request.
 @return The replacement that the SDK has already made current.
 */
- (LWFixtureUser *)installSavedGuestBeforeReply:(LWFixtureUser *)local {
    /// A retry can recover a guest with an existing subscription from an earlier request.
    LWFixtureUser *saved = [[LWFixtureUser alloc] initWithClassName:PFUser.parseClassName];
    saved.anonymousID = local.anonymousID;
    saved.objectId = @"saved-guest";
    saved[kChannelsKeyPath] = @[@"existing"];
    self.guest = saved;
    return saved;
}
#endif
@end

/// Accept protocol messages in memory and leave the socket closed throughout the test.
@interface LWFixtureClient : LWLiveQueryClient
@property (nonatomic) NSInteger registrations;
@end

@implementation LWFixtureClient
- (void)connect {}
- (void)subscribeToClassName:(NSString *)name where:(NSDictionary *)where subscribed:(dispatch_block_t)subscribed handler:(LWLiveQueryEventHandler)handler {
    self.registrations++;
    [super subscribeToClassName:name where:where subscribed:subscribed handler:handler];
}
- (void)deliver:(NSString *)json {
    [self handleMessage:[[NSURLSessionWebSocketMessage alloc] initWithString:json]];
}
@end

@interface LWFixtureCatalog : LWChannelManager
@property (nonatomic, strong) LWFixtureSession *session;
@property (nonatomic, strong) LWFixtureClient *client;
@property (nonatomic, copy) PFQueryArrayResultBlock reply;
@property (nonatomic) NSInteger requests;
/// Signals the start of the queued request before its reply is delivered.
@property (nonatomic, copy) dispatch_block_t onRequest;
@end

@implementation LWFixtureCatalog
- (LWUserManager *)userManager { return self.session; }
- (LWLiveQueryClient *)liveClient { return self.client; }
- (void)fetchChannels:(PFQueryArrayResultBlock)completion {
    self.requests++;
    self.reply = completion;
    if (self.onRequest) self.onRequest();
}
@end

/// Exercise backend selection with local dictionaries.
@interface LWBackendSwitch (CatalogTesting)
+ (nullable NSDictionary *)previewBackendForConfiguration:(nullable NSDictionary *)configuration
                                         bundleIdentifier:(nullable NSString *)bundleIdentifier;
@end

#if TARGET_OS_IOS
/// The test version on this platform, and the one on the other.
static NSString *const LWStagingBundle = @"work.layered.playable-ios.staging";
static NSString *const LWOtherStagingBundle = @"work.layered.playable-mac.staging";
#else
/// The test version on this platform, and the one on the other.
static NSString *const LWStagingBundle = @"work.layered.playable-mac.staging";
static NSString *const LWOtherStagingBundle = @"work.layered.playable-ios.staging";
#endif

/// A list with one entry, and the list of the old Mac app with a second one.
@interface LWStagingFixture : LWBackendSwitch
@end
@implementation LWStagingFixture
+ (NSArray *)backends { return @[ @{ @"ParseApplicationId": @"fixture-staging", @"ParseClientKey": @"fixture-key", @"ParseServerUrl": @"https://fixture.invalid/parse" } ]; }
@end
@interface LWTwoBackendFixture : LWStagingFixture
@end
@implementation LWTwoBackendFixture
+ (NSArray *)backends { return [[super backends] arrayByAddingObject:@{ @"ParseApplicationId": @"fixture-second" }]; }
@end

@interface LWCatalogTests : XCTestCase
@property (nonatomic, strong) LWFixtureCatalog *catalog;
@property (nonatomic, strong) NSError *offline;
@end

@implementation LWCatalogTests


- (void)setUp {
    [super setUp];
    self.catalog = [[LWFixtureCatalog alloc] initSingleton];
    self.catalog.session = [[LWFixtureSession alloc] initSingleton];
    // Supply the SDK's own class name to construct local state without initializing Parse.
    self.catalog.session.guest = [[LWFixtureUser alloc] initWithClassName:PFUser.parseClassName];
    self.catalog.client = [[LWFixtureClient alloc] initSingleton];
    self.offline = [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorNotConnectedToInternet userInfo:nil];
}

- (void)tearDown {
    [self.catalog stopListening];
    [self.catalog.client.session invalidateAndCancel];
    self.catalog.reply = nil;
    self.catalog = nil;
    [super tearDown];
}

- (PFObject *)podcast:(NSString *)name state:(NSString *)state followers:(NSInteger)count {
    let object = [PFObject objectWithClassName:kLWChannelClassName dictionary:@{
        LWChannelFieldName: name, LWChannelFieldState: state, LWChannelFieldFollowerCount: @(count),
        LWChannelFieldIsEnabled: @YES, LWChannelFieldListenerCount: @3
    }];
    object.objectId = name.lowercaseString;
    return object;
}

- (void)answer:(NSArray *)objects error:(NSError *)error {
    let loaded = [self expectationForNotification:LWCatalogDidFinishLoadingNotification object:self.catalog handler:nil];
    let reply = self.catalog.reply;
    self.catalog.reply = nil;
    XCTAssertNotNil(reply);
    if (reply) reply(objects, error);
    [self waitForExpectations:@[loaded] timeout:3];
    XCTAssertEqualObjects(self.catalog.lastError, error);
}

- (void)testIdenticalSectionsOrderIdentityAndSubscriptions {
    [self.catalog refreshWithCompletion:nil];
    [self answer:@[ [self podcast:@"Zebra" state:@"online" followers:80],
                    [self podcast:@"Bravo" state:@"live" followers:7],
                    [self podcast:@"Alpha" state:@"test" followers:7],
                    [self podcast:@"Delta" state:@"offline" followers:80],
                    [self podcast:@"Echo" state:@"break" followers:9],
                    [self podcast:@"Foxtrot" state:@"offline" followers:81] ] error:nil];
    let sections = self.catalog.channelsForCurrentFilterCriteria;
    XCTAssertEqualObjects([sections[@(LWChannelSectionLive)] valueForKey:@"channelId"], (@[ @"echo", @"alpha", @"bravo" ]));
    XCTAssertEqualObjects([sections[@(LWChannelSectionOffline)] valueForKey:@"channelId"], (@[ @"foxtrot", @"delta", @"zebra" ]));
    let alpha = [self.catalog loadedChannelWithId:@"alpha"];
    XCTAssertTrue(alpha.isLive);
    XCTAssertFalse([self.catalog loadedChannelWithId:@"zebra"].isLive);
    let user = self.catalog.session.guest;
    XCTAssertFalse(user.hasSubscribedChannels);
    [user toggleSubscriptionForChannel:alpha];
    XCTAssertTrue([user isSubscribedToChannel:alpha]);
    self.catalog.channelFilterCriteria = LWChannelFilterCriteriaSubscribed;
    XCTAssertNil([self.catalog channelWithId:@"bravo"]);
    XCTAssertEqual([self.catalog channelWithId:@"alpha"], alpha);
    [self.catalog refreshWithCompletion:nil];
    [self answer:@[ [self podcast:@"Alpha" state:@"offline" followers:8] ] error:nil];
    XCTAssertEqual([self.catalog channelWithId:@"alpha"], alpha);
    XCTAssertFalse(alpha.isLive);
    XCTAssertEqual(user.queuedSaves, 1);

    // Load the saved field into a fresh object. The in-memory save leaves Parse's pending add intact.
    let returning = [[LWFixtureUser alloc] initWithClassName:PFUser.parseClassName];
    returning[kChannelsKeyPath] = user.channelIds.copy;
    self.catalog.session.guest = returning;
    XCTAssertEqual([self.catalog channelWithId:@"alpha"], alpha);
    [returning toggleSubscriptionForChannel:alpha];
    XCTAssertNil([self.catalog channelWithId:@"alpha"]);
    XCTAssertEqual(returning.queuedSaves, 1);
}

/// Parse drops a change the server refuses for good. The screen must not go on showing it.
- (void)testARefusedSubscriptionIsTakenBack {
    [self.catalog refreshWithCompletion:nil];
    [self answer:@[ [self podcast:@"Alpha" state:@"offline" followers:8] ] error:nil];
    let alpha = [self.catalog loadedChannelWithId:@"alpha"];
    let user = self.catalog.session.guest;
    user.refusal = [NSError errorWithDomain:PFParseErrorDomain code:kPFErrorOperationForbidden userInfo:nil];
    for (NSNumber *wasSubscribed in @[@NO, @YES]) {
        user[kChannelsKeyPath] = wasSubscribed.boolValue ? @[@"alpha"] : @[];
        let refused = [self expectationForNotification:LWChannelSubscriptionRefusedNotification object:alpha handler:nil];
        [user toggleSubscriptionForChannel:alpha];
        XCTAssertNotEqual([user isSubscribedToChannel:alpha], wasSubscribed.boolValue);
        [self waitForExpectations:@[refused] timeout:2];
        XCTAssertEqual([user isSubscribedToChannel:alpha], wasSubscribed.boolValue);
        XCTAssertEqualObjects(user.channelIds, wasSubscribed.boolValue ? @[@"alpha"] : @[]);
    }
}

/// Search and Favorites read the same identities without changing a different view's scope.
- (void)testCatalogSearchIgnoresCaseAccentsAndOtherFilters {
    let show = [self podcast:@"Música" state:@"live" followers:2];
    let recording = [self podcast:@"Offline" state:@"offline" followers:10];
    recording[LWChannelFieldCreator] = @"MÜSICA Studio";
    [self.catalog refreshWithCompletion:nil];
    [self answer:@[recording, show] error:nil];
    self.catalog.session.guest[kChannelsKeyPath] = @[show.objectId];
    self.catalog.channelFilterCriteria = LWChannelFilterCriteriaSubscribed;
    self.catalog.searchTerm = @" studio ";
    XCTAssertNil([self.catalog channelWithId:recording.objectId]);
    let results = [self.catalog channelsMatchingSearchTerm:@"  mUSicA\n" favoriteIDs:nil];
    XCTAssertEqual(results[@(LWChannelSectionLive)].firstObject, [self.catalog loadedChannelWithId:show.objectId]);
    XCTAssertEqual(results[@(LWChannelSectionOffline)].firstObject, [self.catalog loadedChannelWithId:recording.objectId]);
    let cleared = [self.catalog channelsMatchingSearchTerm:@"  " favoriteIDs:nil];
    XCTAssertEqualObjects(results, cleared);
    XCTAssertEqualObjects(self.catalog.searchTerm, @"studio");
    XCTAssertEqual(self.catalog.channelFilterCriteria, LWChannelFilterCriteriaSubscribed);
    XCTAssertEqual(self.catalog.channelsForCurrentFilterCriteria[@(LWChannelSectionOffline)].count, 0u);
}

/// Restart from an isolated preference suite with a new instance of the same anonymous listener.
- (void)testPendingFavoritesSurviveGuestRelaunchAndRetry {
    let suite = [@"LWPodcastFavoritesTests." stringByAppendingString:NSUUID.UUID.UUIDString];
    let defaults = [[NSUserDefaults alloc] initWithSuiteName:suite];
    [self addTeardownBlock:^{ [defaults removePersistentDomainForName:suite]; }];
    let session = self.catalog.session;
    session.guest.objectId = @"saved-guest";
    session.guest.saveError = self.offline;
    let show = [LWChannel channelWithObject:[self podcast:@"Local" state:@"offline" followers:7]];
    @autoreleasepool {
        let first = [[LWPodcastFavorites alloc] initWithUsers:session defaults:defaults];
        [first toggleChannel:show];
        XCTAssertEqualObjects(first.saveError, self.offline);
        XCTAssertTrue(first.hasPendingChanges);
        XCTAssertTrue([first.channelIDs containsObject:show.channelId]);
    }
    session.guest = [[LWFixtureUser alloc] initWithClassName:PFUser.parseClassName];
    session.guest.objectId = @"saved-guest";
    session.guest.saveError = self.offline;
    let restored = [[LWPodcastFavorites alloc] initWithUsers:session defaults:[[NSUserDefaults alloc] initWithSuiteName:suite]];
    [restored reload];
    XCTAssertTrue([restored.channelIDs containsObject:show.channelId]);
    XCTAssertEqualObjects(restored.saveError, self.offline);
    session.guest.saveError = nil;
    [restored retry];
    [restored retry];
    XCTAssertEqual(session.guest.saves, 2);
    XCTAssertTrue([session.guest isSubscribedToChannel:show]);
    XCTAssertFalse(restored.hasPendingChanges);
    XCTAssertNil(restored.saveError);
    let returning = [[LWFixtureUser alloc] initWithClassName:PFUser.parseClassName];
    returning.objectId = session.guest.objectId;
    returning[kChannelsKeyPath] = session.guest.channelIds.copy;
    session.guest = returning;
    let reopened = [[LWPodcastFavorites alloc] initWithUsers:session defaults:defaults];
    [reopened reload];
    XCTAssertEqualObjects(reopened.channelIDs, restored.channelIDs);
    XCTAssertEqual(returning.saves, 0);
}

/// Only the last tap survives a delayed failure. An observer can read the same result as details.
- (void)testFavoriteRetrySendsLatestChoiceAfterOppositeTaps {
    let guest = self.catalog.session.guest;
    guest.objectId = @"saved-guest";
    guest.deferSave = YES;
    let show = [LWChannel channelWithObject:[self podcast:@"Local" state:@"offline" followers:7]];
    let favorites = [[LWPodcastFavorites alloc] initWithUsers:self.catalog.session defaults:nil];
    [favorites toggleChannel:show];
    [favorites toggleChannel:show];
    XCTAssertEqual(guest.saves, 1);
    XCTAssertEqual(favorites.channelIDs.count, 0u);
    XCTAssertTrue(favorites.hasPendingChanges);
    let failed = [self expectationForNotification:LWPodcastFavoritesDidChangeNotification object:favorites handler:^BOOL(NSNotification *note) {
        return favorites.saveError == self.offline && !favorites.channelIDs.count;
    }];
    guest.deferSave = NO;
    guest.reply(NO, self.offline);
    guest.reply = nil;
    [self waitForExpectations:@[failed] timeout:3];
    XCTAssertNil(guest[kChannelsKeyPath]);
    [favorites retry];
    XCTAssertEqual(guest.saves, 2);
    XCTAssertEqual(guest.fetches, 0);
    XCTAssertEqualObjects(guest.channelIds, @[]);
    XCTAssertEqual(favorites.channelIDs.count, 0u);
    XCTAssertFalse(favorites.hasPendingChanges);
    XCTAssertNil(favorites.saveError);
    XCTAssertFalse([guest isSubscribedToChannel:show]);
    XCTAssertEqual(show.followerCount, 7);
}

/// A save response without a channels array can make Parse replay the merged Remove on nil.
- (void)testFavoriteRemovalReconcilesAReplayedRemoveWithTheSavedGuest {
    let guest = self.catalog.session.guest;
    guest.objectId = @"saved-guest";
    guest.deferSave = YES;
    let show = [LWChannel channelWithObject:[self podcast:@"Local" state:@"offline" followers:7]];
    let favorites = [[LWPodcastFavorites alloc] initWithUsers:self.catalog.session defaults:nil];
    [favorites toggleChannel:show];
    [favorites toggleChannel:show];
    let failed = guest.reply;
    guest.reply = nil;
    failed(NO, self.offline);
    [favorites retry];
    XCTAssertEqualObjects(guest.channelIds, @[]);
    XCTAssertTrue(favorites.hasPendingChanges);
    guest[kChannelsKeyPath] = @[show.channelId];
    guest.fetchedChannels = @[@"other-device"];
    let saved = guest.reply;
    guest.reply = nil;
    saved(YES, nil);
    XCTAssertEqual(guest.saves, 2);
    XCTAssertEqual(guest.fetches, 1);
    XCTAssertEqualObjects(guest.channelIds, guest.fetchedChannels);
    XCTAssertEqualObjects(favorites.channelIDs, [NSSet setWithArray:guest.fetchedChannels]);
    XCTAssertFalse(favorites.hasPendingChanges);
    XCTAssertNil(favorites.saveError);
}

#if TARGET_OS_IOS
/**
 Starts a deferred retry after a lost guest creation response.
 @param show The pending choice made before the first save succeeds.
 @returns The selection whose owner is still the unsaved guest.
 */
- (LWPodcastFavorites *)retryingGuestFollowing:(LWChannel *)show {
    let session = self.catalog.session;
    session.guest.anonymousID = NSUUID.UUID.UUIDString;
    session.guest.saveError = self.offline;
    [session startGuestAfterLogout:session.guest signedOut:^{} completion:^{}];
    let favorites = [[LWPodcastFavorites alloc] initWithUsers:session defaults:nil];
    [favorites toggleChannel:show];
    XCTAssertEqualObjects(favorites.saveError, self.offline);
    session.guest.saveError = nil;
    session.guest.deferSave = YES;
    [favorites retry];
    XCTAssertTrue(session.isRecoveringSession);
    XCTAssertEqual(session.guest.saves, 2);
    XCTAssertTrue(favorites.hasPendingChanges);
    XCTAssertNotNil(session.guest.reply);
    return favorites;
}

/// The retry authenticates the same anonymous ID on another instance. The original stays unsaved.
- (void)testGuestRetryTransfersPendingChoiceToConfirmedReplacement {
    let session = self.catalog.session;
    let local = session.guest;
    let show = [LWChannel channelWithObject:[self podcast:@"Local" state:@"live" followers:2]];
    let favorites = [self retryingGuestFollowing:show];
    let saved = [session installSavedGuestBeforeReply:local];
    [favorites reload];
    XCTAssertEqualObjects(favorites.channelIDs, [NSSet setWithObject:show.channelId]);
    XCTAssertTrue(favorites.hasPendingChanges);
    XCTAssertEqual(saved.saves, 0);
    let recovered = [self expectationForNotification:LWUserSessionRecoveredNotification object:nil handler:nil];
    local.reply(YES, nil);
    local.reply = nil;
    [self waitForExpectations:@[recovered] timeout:3];
    XCTAssertNil(local.objectId);
    XCTAssertEqual(session.currentUser, saved);
    XCTAssertFalse(session.isRecoveringSession);
    XCTAssertNil(session.sessionRecoveryError);
    XCTAssertEqual(saved.saves, 1);
    XCTAssertEqualObjects(session.installation.storedUserID, saved.objectId);
    XCTAssertEqualObjects(session.installation.storedChannels, @[]);
    XCTAssertEqualObjects(saved.channelIds, (@[@"existing", show.channelId]));
    XCTAssertEqualObjects(favorites.channelIDs, [NSSet setWithArray:saved.channelIds]);
    XCTAssertFalse(favorites.hasPendingChanges);
    XCTAssertNil(favorites.saveError);
}

/// A new account or a different automatic guest never receives a successful late retry's selection.
- (void)testGuestRetryCannotTransferFavoritesToLoginOrForeignGuest {
    for (NSNumber *account in @[@YES, @NO]) {
        let session = self.catalog.session;
        let local = [[LWFixtureUser alloc] initWithClassName:PFUser.parseClassName];
        session.guest = local;
        let show = [LWChannel channelWithObject:[self podcast:@"Local" state:@"offline" followers:2]];
        let favorites = [self retryingGuestFollowing:show];
        let other = [[LWFixtureUser alloc] initWithClassName:PFUser.parseClassName];
        other.objectId = @"unrelated";
        if (!account.boolValue) other.anonymousID = NSUUID.UUID.UUIDString;
        other[kChannelsKeyPath] = @[@"own"];
        session.guest = other;
        if (account.boolValue) [NSNotificationCenter.defaultCenter postNotificationName:LWLogInSuccessNotification object:other];
        local.reply(YES, nil);
        local.reply = nil;
        XCTAssertEqual(session.currentUser, other);
        XCTAssertFalse(session.isRecoveringSession);
        XCTAssertNil(session.sessionRecoveryError);
        XCTAssertEqual(other.saves, 0);
        XCTAssertNil(session.installation.storedUserID);
        XCTAssertEqualObjects(favorites.channelIDs, [NSSet setWithObject:@"own"]);
        XCTAssertFalse(favorites.hasPendingChanges);
        XCTAssertNil(favorites.saveError);
    }
}

/// Logout must run against the guest Parse installs before delivering its retry callback.
- (void)testLogoutInvalidatesGuestRetryBeforeItsReply {
    let session = self.catalog.session;
    let local = session.guest;
    let show = [LWChannel channelWithObject:[self podcast:@"Local" state:@"live" followers:2]];
    let favorites = [self retryingGuestFollowing:show];
    let other = [[LWFixtureUser alloc] initWithClassName:PFUser.parseClassName];
    other.anonymousID = NSUUID.UUID.UUIDString;
    other.deferSave = YES;
    session.nextGuest = other;
    let signedOut = [self expectationWithDescription:@"Local logout precedes the replacement guest save"];
    [session logOutInBackgroundWithCompletion:^(NSError *error) {
        XCTAssertNil(error);
        XCTAssertEqual(favorites.channelIDs.count, 0u);
        XCTAssertFalse(favorites.hasPendingChanges);
        XCTAssertEqual(other.saves, 0);
        [signedOut fulfill];
    }];
    XCTAssertEqual(session.resets, 0);
    let saved = [session installSavedGuestBeforeReply:local];
    XCTAssertEqual(session.currentUser, saved);
    XCTAssertEqual(session.resets, 0);
    XCTAssertEqual(other.saves, 0);
    local.reply(YES, nil);
    local.reply = nil;
    [self waitForExpectations:@[signedOut] timeout:3];
    XCTAssertEqual(session.resets, 1);
    XCTAssertEqual(session.logoutListener, saved);
    XCTAssertEqual(session.currentUser, other);
    XCTAssertEqual(saved.saves, 0);
    XCTAssertTrue(session.isRecoveringSession);
    XCTAssertEqual(other.saves, 1);
    XCTAssertFalse(favorites.hasPendingChanges);
    XCTAssertEqual(favorites.channelIDs.count, 0u);
    other.objectId = @"next-guest";
    XCTAssertNotNil(other.reply);
    if (other.reply) other.reply(YES, nil);
    other.reply = nil;
    XCTAssertFalse(session.isRecoveringSession);
    XCTAssertEqual(other.saves, 1);
    XCTAssertFalse([other isSubscribedToChannel:show]);
    XCTAssertEqualObjects(session.installation.storedUserID, other.objectId);
    XCTAssertEqualObjects(session.installation.storedChannels, @[]);
}

/// An existing account can start login only after the SDK finishes replacing the anonymous listener.
- (void)testLoginWaitsForGuestRetryAndKeepsOnlyAccountFavorites {
    let session = self.catalog.session;
    let local = session.guest;
    let show = [LWChannel channelWithObject:[self podcast:@"Local" state:@"live" followers:2]];
    let favorites = [self retryingGuestFollowing:show];
    let account = [[LWFixtureUser alloc] initWithClassName:PFUser.parseClassName];
    account.objectId = @"account";
    account[kChannelsKeyPath] = @[@"own"];
    __block NSUInteger callbacks = 0;
    [session loginInBackgroundWithUsername:@"fixture" password:@"fixture" success:^(PFUser *user) {
        XCTAssertEqual(user, account);
        callbacks++;
    } failure:^(NSError *error) { XCTFail(@"Unexpected login failure: %@", error); }];
    XCTAssertNil(session.loginReply);
    let saved = [session installSavedGuestBeforeReply:local];
    XCTAssertEqual(session.currentUser, saved);
    XCTAssertNil(session.loginReply);
    let recovered = [self expectationForNotification:LWUserSessionRecoveredNotification object:nil handler:nil];
    local.reply(YES, nil);
    local.reply = nil;
    [self waitForExpectations:@[recovered] timeout:3];
    XCTAssertNotNil(session.loginReply);
    XCTAssertEqual(callbacks, 0u);
    XCTAssertEqual(saved.saves, 0);
    XCTAssertEqualObjects(session.installation.storedUserID, saved.objectId);
    session.guest = account;
    if (session.loginReply) session.loginReply(account, nil);
    session.loginReply = nil;
    XCTAssertEqual(callbacks, 1u);
    XCTAssertEqual(session.currentUser, account);
    XCTAssertEqualObjects(favorites.channelIDs, [NSSet setWithObject:@"own"]);
    XCTAssertFalse(favorites.hasPendingChanges);
    XCTAssertEqual(account.saves, 0);
    XCTAssertEqual(saved.saves, 0);
    XCTAssertEqualObjects(session.installation.storedUserID, account.objectId);
}

/// The guest must keep its anonymous ID until the SDK has confirmed the instance to register.
- (void)testSignupWaitsForGuestRetryAndRegistersTheConfirmedGuest {
    let session = self.catalog.session;
    let local = session.guest;
    let show = [LWChannel channelWithObject:[self podcast:@"Local" state:@"live" followers:2]];
    let favorites = [self retryingGuestFollowing:show];
    __block NSUInteger callbacks = 0;
    [session signupInBackgroundWithUsername:@"fixture" password:@"fixture" email:@"guest@example.invalid" success:^(PFUser *user) {
        XCTAssertEqual(user, session.currentUser);
        callbacks++;
    } failure:^(NSError *error) { XCTFail(@"Unexpected signup failure: %@", error); }];
    XCTAssertNil(local.signupReply);
    XCTAssertNil(local.username);
    XCTAssertNil(local.email);
    let saved = [session installSavedGuestBeforeReply:local];
    XCTAssertEqual(session.currentUser, saved);
    XCTAssertNil(saved.signupReply);
    XCTAssertNil(saved.username);
    let recovered = [self expectationForNotification:LWUserSessionRecoveredNotification object:nil handler:nil];
    local.reply(YES, nil);
    local.reply = nil;
    [self waitForExpectations:@[recovered] timeout:3];
    XCTAssertNil(local.signupReply);
    XCTAssertNotNil(saved.signupReply);
    XCTAssertEqualObjects(saved.username, @"fixture");
    XCTAssertEqualObjects(saved.email, @"guest@example.invalid");
    XCTAssertEqual(saved.saves, 0);
    XCTAssertEqual(callbacks, 0u);
    XCTAssertNil(saved.anonymousID);
    if (saved.signupReply) saved.signupReply(YES, nil);
    saved.signupReply = nil;
    XCTAssertEqual(callbacks, 1u);
    XCTAssertEqual(session.currentUser, saved);
    XCTAssertEqual(saved.saves, 1);
    XCTAssertEqualObjects(favorites.channelIDs, ([NSSet setWithArray:@[@"existing", show.channelId]]));
    XCTAssertFalse(favorites.hasPendingChanges);
    XCTAssertEqualObjects(session.installation.storedUserID, saved.objectId);
}

/// Foreground preparation queued during login must fetch the account instead of saving the old guest.
- (void)testGuestPreparationWaitsForLoginAndResolvesTheCurrentListener {
    let session = self.catalog.session;
    let guest = session.guest;
    guest.anonymousID = @"local";
    let account = [[LWFixtureUser alloc] initWithClassName:PFUser.parseClassName];
    account.objectId = @"registered";
    [session loginInBackgroundWithUsername:@"fixture" password:@"fixture" success:^(PFUser *user) {
        XCTAssertEqual(user, account);
    } failure:^(NSError *error) { XCTFail(@"Unexpected login failure: %@", error); }];
    __block NSUInteger callbacks = 0;
    [session prepareSessionWithCompletion:^(NSError *error) {
        XCTAssertNil(error);
        callbacks++;
    }];
    XCTAssertEqual(callbacks, 0u);
    XCTAssertEqual(guest.saves, 0);
    XCTAssertNotNil(session.loginReply);
    session.guest = account;
    if (session.loginReply) session.loginReply(account, nil);
    session.loginReply = nil;
    XCTAssertEqual(callbacks, 1u);
    XCTAssertEqual(guest.saves, 0);
    XCTAssertEqual(account.fetches, 1);
    XCTAssertEqual(session.currentUser, account);
}

/// The logout callback can submit a login before the new guest's first save has even started.
- (void)testLoginRequestedAtLogoutWaitsForGuestSaveAndReleasesOnFailure {
    let session = self.catalog.session;
    session.guest.objectId = @"account";
    session.guest[kChannelsKeyPath] = @[@"previous"];
    let favorites = [[LWPodcastFavorites alloc] initWithUsers:session defaults:nil];
    [favorites reload];
    XCTAssertEqual(favorites.channelIDs.count, 1u);
    let local = [[LWFixtureUser alloc] initWithClassName:PFUser.parseClassName];
    local.anonymousID = @"new-guest";
    local.deferSave = YES;
    session.nextGuest = local;
    __block NSUInteger failures = 0;
    [session logOutInBackgroundWithCompletion:^(NSError *error) {
        XCTAssertNil(error);
        XCTAssertEqual(favorites.channelIDs.count, 0u);
        XCTAssertEqual(local.saves, 0);
        [session loginInBackgroundWithUsername:@"fixture" password:@"fixture" success:^(PFUser *user) {
            XCTFail(@"The fixture rejects this login.");
        } failure:^(NSError *failure) {
            XCTAssertEqual(failure, self.offline);
            failures++;
        }];
    }];
    XCTAssertEqual(local.saves, 1);
    XCTAssertNotNil(local.reply);
    XCTAssertNil(session.loginReply);
    let saved = [session installSavedGuestBeforeReply:local];
    XCTAssertEqual(session.currentUser, saved);
    XCTAssertNil(session.loginReply);
    if (local.reply) local.reply(YES, nil);
    local.reply = nil;
    XCTAssertNotNil(session.loginReply);
    XCTAssertEqualObjects(session.installation.storedUserID, saved.objectId);
    [session prepareSessionWithCompletion:^(NSError *error) { XCTAssertNil(error); }];
    XCTAssertEqual(saved.fetches, 0);
    if (session.loginReply) session.loginReply(nil, self.offline);
    session.loginReply = nil;
    XCTAssertEqual(failures, 1u);
    XCTAssertEqual(saved.fetches, 1);
    XCTAssertEqual(session.currentUser, saved);
    XCTAssertEqualObjects(favorites.channelIDs, [NSSet setWithObject:@"existing"]);
    XCTAssertEqualObjects(session.installation.storedUserID, saved.objectId);
}

/// A failed revocation still reports the error while publishing a completed local logout immediately.
- (void)testRevocationErrorAfterLocalLogoutStartsGuestAndPreservesError {
    let session = self.catalog.session;
    session.guest.objectId = @"previous";
    session.guest[kChannelsKeyPath] = @[@"previous-show"];
    let installation = [session currentInstallation];
    installation.channels = @[@"previous-show"];
    installation[kUserKeyPath] = session.guest;
    let favorites = [[LWPodcastFavorites alloc] initWithUsers:session defaults:nil];
    [favorites reload];
    XCTAssertEqual(favorites.channelIDs.count, 1u);
    let guest = [[LWFixtureUser alloc] initWithClassName:PFUser.parseClassName];
    guest.anonymousID = NSUUID.UUID.UUIDString;
    guest.deferSave = YES;
    session.nextGuest = guest;
    session.logoutError = self.offline;
    let logout = [self expectationForNotification:LWLogOutNotification object:nil handler:nil];
    __block NSUInteger callbacks = 0;
    [session logOutInBackgroundWithCompletion:^(NSError *error) {
        callbacks++;
        XCTAssertEqual(error, self.offline);
        XCTAssertEqual(favorites.channelIDs.count, 0u);
        XCTAssertTrue(session.isRecoveringSession);
    }];
    [self waitForExpectations:@[logout] timeout:3];
    XCTAssertEqual(callbacks, 1u);
    XCTAssertEqual(session.installation.clears, 1);
    XCTAssertEqualObjects(installation.channels, @[]);
    XCTAssertNil(installation[kUserKeyPath]);
    XCTAssertEqual(session.currentUser, guest);
    XCTAssertEqual(guest.saves, 1);
    let recovered = [self expectationForNotification:LWUserSessionRecoveredNotification object:nil handler:nil];
    guest.objectId = @"next-guest";
    XCTAssertNotNil(guest.reply);
    if (guest.reply) guest.reply(YES, nil);
    guest.reply = nil;
    [self waitForExpectations:@[recovered] timeout:3];
    XCTAssertFalse(session.isRecoveringSession);
    XCTAssertNil(session.sessionRecoveryError);
    XCTAssertEqual(callbacks, 1u);
    XCTAssertEqual(session.installation.writes, 1);
    XCTAssertEqualObjects(session.installation.storedUserID, guest.objectId);
    XCTAssertEqualObjects(session.installation.storedChannels, @[]);
}

/// A failed first save still detaches the installation. Retry must bind only the confirmed replacement.
- (void)testLogoutPersistsClearedChannelsAndRebindsInstallationOnGuestRetry {
    let session = self.catalog.session;
    session.guest.objectId = @"account";
    let installation = [session currentInstallation];
    installation.channels = @[@"previous"];
    installation[kUserKeyPath] = session.guest;
    [installation saveInBackgroundWithBlock:nil];
    XCTAssertEqualObjects(session.installation.storedUserID, @"account");
    XCTAssertEqualObjects(session.installation.storedChannels, @[@"previous"]);
    let local = [[LWFixtureUser alloc] initWithClassName:PFUser.parseClassName];
    local.anonymousID = @"replacement";
    local.saveError = self.offline;
    session.nextGuest = local;
    [session logOutInBackgroundWithCompletion:^(NSError *error) { XCTAssertNil(error); }];
    XCTAssertEqual(session.sessionRecoveryError, self.offline);
    XCTAssertEqual(session.installation.writes, 2);
    XCTAssertNil(session.installation.storedUserID);
    XCTAssertEqualObjects(session.installation.storedChannels, @[]);
    local.saveError = nil;
    local.deferSave = YES;
    [session retrySessionRecovery];
    XCTAssertNotNil(local.reply);
    let saved = [session installSavedGuestBeforeReply:local];
    XCTAssertNil(session.installation.storedUserID);
    XCTAssertEqual(session.installation.writes, 2);
    let recovered = [self expectationForNotification:LWUserSessionRecoveredNotification object:nil handler:nil];
    if (local.reply) local.reply(YES, nil);
    local.reply = nil;
    [self waitForExpectations:@[recovered] timeout:3];
    XCTAssertEqual(session.currentUser, saved);
    XCTAssertEqual(session.installation.writes, 3);
    XCTAssertEqualObjects(session.installation.storedUserID, saved.objectId);
    XCTAssertEqualObjects(session.installation.storedChannels, @[]);
    XCTAssertEqual(session.installation.clears, 1);
    XCTAssertEqual(local.saves, 2);
    XCTAssertEqual(saved.saves, 0);
}

/// Earlier test versions stored a token. Other channels stay as they are.
- (void)testStoredDeviceTokenIsRemovedOnce {
    let session = self.catalog.session;
    let installation = [session currentInstallation];
    [session removeDeviceToken];
    XCTAssertEqual(session.installation.writes, 0);
    installation[@"deviceToken"] = @"aa";
    installation.channels = @[LWParseRealtimeNotifications, @"other"];
    [session removeDeviceToken];
    [session removeDeviceToken];
    XCTAssertEqualObjects(session.installation.storedToken, @"");
    XCTAssertEqualObjects(session.installation.storedChannels, @[@"other"]);
    XCTAssertEqual(session.installation.writes, 1);
}

/// Installation persistence can retry at the next foreground entry without saving the guest twice.
- (void)testInstallationFailureRetriesOnlyTheAssociationOnForeground {
    let session = self.catalog.session;
    session.guest.objectId = @"account";
    let guest = [[LWFixtureUser alloc] initWithClassName:PFUser.parseClassName];
    guest.anonymousID = @"guest";
    session.nextGuest = guest;
    [session currentInstallation];
    session.installation.failure = self.offline;
    [session logOutInBackgroundWithCompletion:^(NSError *error) { XCTAssertNil(error); }];
    XCTAssertEqual(session.installation.writes, 1);
    XCTAssertNil(session.installation.storedUserID);
    XCTAssertNil(session.sessionRecoveryError);
    session.installation.failure = nil;
    [session prepareSessionWithCompletion:^(NSError *error) { XCTAssertNil(error); }];
    [session prepareSessionWithCompletion:^(NSError *error) { XCTAssertNil(error); }];
    XCTAssertEqual(session.installation.writes, 2);
    XCTAssertEqualObjects(session.installation.storedUserID, guest.objectId);
    XCTAssertEqualObjects(session.installation.storedChannels, @[]);
    XCTAssertEqual(guest.saves, 1);
    XCTAssertEqual(guest.fetches, 2);
}

/// A failed local logout leaves both the active listener and the installation intact.
- (void)testLogoutErrorWithActiveListenerDoesNotStartGuest {
    let session = self.catalog.session;
    let account = session.guest;
    account.objectId = @"active";
    account[kChannelsKeyPath] = @[@"own"];
    let favorites = [[LWPodcastFavorites alloc] initWithUsers:session defaults:nil];
    [favorites reload];
    session.logoutError = self.offline;
    id observer = [NSNotificationCenter.defaultCenter addObserverForName:LWLogOutNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
        XCTFail(@"The listener is still signed in.");
    }];
    __block NSUInteger callbacks = 0;
    [session logOutInBackgroundWithCompletion:^(NSError *error) {
        callbacks++;
        XCTAssertEqual(error, self.offline);
    }];
    [NSNotificationCenter.defaultCenter removeObserver:observer];
    XCTAssertEqual(callbacks, 1u);
    XCTAssertEqual(session.installation.clears, 0);
    XCTAssertEqual(session.installationReads, 0u);
    XCTAssertEqual(session.currentUser, account);
    XCTAssertEqualObjects(favorites.channelIDs, [NSSet setWithObject:@"own"]);
    XCTAssertEqual(account.saves, 0);
    XCTAssertFalse(session.isRecoveringSession);
}

/// Logout finishes before the new guest receives its ID. Neither save uses a real session.
- (void)testLogoutKeepsPendingGuestFavoritesAcrossFailureAndIgnoresOldReply {
    let session = self.catalog.session;
    let previous = session.guest;
    previous.objectId = @"previous";
    previous.deferSave = YES;
    let show = [LWChannel channelWithObject:[self podcast:@"Local" state:@"live" followers:2]];
    let favorites = [[LWPodcastFavorites alloc] initWithUsers:session defaults:nil];
    [favorites toggleChannel:show];
    XCTAssertTrue([favorites.channelIDs containsObject:show.channelId]);
    let guest = [[LWFixtureUser alloc] initWithClassName:PFUser.parseClassName];
    guest.deferSave = YES;
    session.guest = guest;
    [session startGuestAfterLogout:guest signedOut:^{} completion:^{}];
    XCTAssertEqual(favorites.channelIDs.count, 0u);
    XCTAssertFalse(favorites.hasPendingChanges);
    [favorites toggleChannel:show];
    XCTAssertEqual(guest.saves, 1);
    XCTAssertTrue(favorites.hasPendingChanges);
    guest.reply(NO, self.offline);
    guest.reply = nil;
    XCTAssertEqualObjects(favorites.saveError, self.offline);
    XCTAssertTrue([favorites.channelIDs containsObject:show.channelId]);
    previous.reply(NO, [NSError errorWithDomain:PFParseErrorDomain code:kPFErrorInvalidSessionToken userInfo:nil]);
    previous.reply = nil;
    XCTAssertEqualObjects(favorites.saveError, self.offline);
    guest.deferSave = NO;
    let recovered = [self expectationForNotification:LWUserSessionRecoveredNotification object:nil handler:nil];
    [favorites retry];
    [favorites retry];
    [self waitForExpectations:@[recovered] timeout:3];
    XCTAssertEqual(session.currentUser, guest);
    XCTAssertEqual(session.resets, 0);
    XCTAssertEqual(guest.saves, 3);
    XCTAssertEqualObjects(session.installation.storedUserID, guest.objectId);
    XCTAssertEqualObjects(session.installation.storedChannels, @[]);
    XCTAssertTrue([guest isSubscribedToChannel:show]);
    XCTAssertFalse(favorites.hasPendingChanges);
    XCTAssertNil(favorites.saveError);
}
#endif

// MARK: - Account

/// A session with a listener who can sign out, and the guest that Parse has ready for afterwards.
- (LWFixtureSession *)signedInSession {
    let session = self.catalog.session;
    session.guest.objectId = @"account";
    session.guest.email = @"listener@example.invalid";
    let installation = [[LWFixtureInstallation alloc] initWithClassName:PFInstallation.parseClassName];
    installation.channels = @[@"previous"];
    session.installation = installation;
    session.nextGuest = [[LWFixtureUser alloc] initWithClassName:PFUser.parseClassName];
    session.nextGuest.anonymousID = @"next";
    XCTAssertTrue(session.userIsAuthenticated);
    return session;
}

/// The guest would otherwise look like an account, and its next save would send the password.
- (void)testARejectedSignupLeavesTheGuestAsItWas {
    let session = self.catalog.session;
    let taken = [NSError errorWithDomain:PFParseErrorDomain code:kPFErrorUserEmailTaken userInfo:nil];
    for (NSString *identifier in @[@"", @"saved-guest"]) {
        let guest = [[LWFixtureUser alloc] initWithClassName:PFUser.parseClassName];
        if (identifier.length) guest.objectId = identifier;
        guest.anonymousID = @"guest";
        session.guest = guest;
        __block NSError *failure = nil;
        [session signupInBackgroundWithUsername:@"fixture" password:@"fixture" email:@"taken@example.invalid" success:^(PFUser *user) {
            XCTFail(@"The server refused.");
        } failure:^(NSError *error) { failure = error; }];
        XCTAssertEqualObjects(guest.password, @"fixture");
        guest.signupReply(NO, taken);
        guest.signupReply = nil;
        XCTAssertEqual(failure, taken);
        XCTAssertNil(guest.username);
        XCTAssertNil(guest.password);
        XCTAssertNil(guest.email);
        XCTAssertEqualObjects(guest.anonymousID, @"guest");
        XCTAssertFalse(session.userIsAuthenticated);
        XCTAssertNil(session.userEmail);
    }
}

/// Parse signs out locally even when the server cannot revoke the session.
- (void)testAFailedRevocationStillSignsOut {
    let session = [self signedInSession];
    session.logoutError = self.offline;
    let signedOut = [self expectationForNotification:LWLogOutNotification object:nil handler:nil];
    __block NSError *failure = nil;
    [session logOutInBackgroundWithCompletion:^(NSError *error) { failure = error; }];
    [self waitForExpectations:@[signedOut] timeout:3];
    XCTAssertEqual(failure, self.offline);
    XCTAssertFalse(session.userIsAuthenticated);
    XCTAssertEqual(session.currentUser, session.nextGuest);
    XCTAssertEqual(session.nextGuest.saves, 1);
    XCTAssertEqualObjects(session.installation.channels, @[]);
}

- (void)testALogoutThatKeepsTheListenerChangesNothing {
    let session = [self signedInSession];
    session.nextGuest = nil;
    session.logoutError = self.offline;
    let signedOut = [self expectationForNotification:LWLogOutNotification object:nil handler:nil];
    signedOut.inverted = YES;
    __block NSError *failure = nil;
    [session logOutInBackgroundWithCompletion:^(NSError *error) { failure = error; }];
    [self waitForExpectations:@[signedOut] timeout:0.1];
    XCTAssertEqual(failure, self.offline);
    XCTAssertTrue(session.userIsAuthenticated);
    XCTAssertEqualObjects(session.installation.channels, @[@"previous"]);
}

- (void)testARefusedDeletionKeepsTheAccount {
    let session = [self signedInSession];
    session.guest.deletionError = self.offline;
    __block NSNumber *deleted = nil;
    [session deleteAccountWithCompletion:^(Boolean isDeleted) { deleted = @(isDeleted != 0); }];
    XCTAssertEqualObjects(deleted, @NO);
    XCTAssertTrue(session.userIsAuthenticated);
    XCTAssertEqual(session.resets, 0);
}

/// The account is gone, whether only the server or also the device refuses the sign-out after it.
- (void)testADeletedAccountIsGoneEvenWhenTheLogoutFails {
    for (NSNumber *isLocal in @[@NO, @YES]) {
        [self setUp];
        let session = [self signedInSession];
        if (isLocal.boolValue) session.nextGuest = nil;
        session.logoutError = self.offline;
        let signedOut = [self expectationForNotification:LWLogOutNotification object:nil handler:nil];
        __block NSNumber *deleted = nil;
        [session deleteAccountWithCompletion:^(Boolean isDeleted) { deleted = @(isDeleted != 0); }];
        [self waitForExpectations:@[signedOut] timeout:3];
        XCTAssertEqualObjects(deleted, @YES);
        XCTAssertFalse(session.userIsAuthenticated);
        XCTAssertNil(session.userEmail);
        XCTAssertEqual(session.currentUser, session.nextGuest);
    }
}

- (void)testFailedFirstLoadThenSuccessfulEmptyList {
    __block NSUInteger callbacks = 0;
    for (NSUInteger i = 0; i < 2; i++) {
        [self.catalog refreshWithCompletion:^(NSError *error) {
            XCTAssertTrue(NSThread.isMainThread);
            XCTAssertEqualObjects(error, self.offline);
            callbacks++;
        }];
    }
    XCTAssertEqual(self.catalog.requests, 1);
    [self answer:nil error:self.offline];
    XCTAssertEqual(callbacks, 2u);
    XCTAssertNil(self.catalog.liveChannels);
    [self.catalog refreshWithCompletion:nil];
    [self answer:@[] error:nil];
    XCTAssertEqualObjects(self.catalog.liveChannels, @[]);
}

- (void)testFailedRefreshCannotMutateThePreviousResult {
    [self.catalog refreshWithCompletion:nil];
    [self answer:@[ [self podcast:@"Alpha" state:@"test" followers:7] ] error:nil];
    let previous = self.catalog.liveChannels;
    [self.catalog refreshWithCompletion:nil];
    [self answer:@[ [self podcast:@"Alpha" state:@"online" followers:0] ] error:self.offline];
    XCTAssertEqual(self.catalog.liveChannels, previous);
    XCTAssertTrue(previous.firstObject.isLive);
    XCTAssertEqual(previous.firstObject.followerCount, 7);
}

- (void)testGuestStartupSavesOnceAndFetchesReturningSubscriptions {
    let session = self.catalog.session;
    __block NSInteger callbacks = 0;
    for (NSInteger i = 0; i < 2; i++) {
        [session prepareSessionWithCompletion:^(NSError *error) {
            XCTAssertNil(error);
            callbacks++;
        }];
    }
    XCTAssertEqual(callbacks, 2);
    XCTAssertEqual(session.guest.saves, 1);
    XCTAssertEqual(session.guest.fetches, 1);
#if TARGET_OS_IOS
    XCTAssertEqual(session.installationReads, 0u);
#endif
}

/// An offline first save must offer a retry even though the server never rejected a token.
- (void)testOfflineFirstGuestSaveRetriesTheSameGuestBeforeCatalogLoading {
    let session = self.catalog.session;
    let guest = session.guest;
    guest.saveError = self.offline;
    let failed = [self expectationForNotification:LWUserSessionRecoveryFailedNotification object:self.offline handler:^BOOL(NSNotification *note) {
        XCTAssertTrue(NSThread.isMainThread);
        XCTAssertEqualObjects(session.sessionRecoveryError, note.object);
        return YES;
    }];
    [session prepareSessionWithCompletion:^(NSError *error) {
        XCTAssertEqualObjects(error, self.offline);
        XCTAssertEqualObjects(session.sessionRecoveryError, error);
    }];
    [self waitForExpectations:@[failed] timeout:3];
    XCTAssertNil(guest.objectId);
    XCTAssertEqual(guest.saves, 1);
    XCTAssertEqual(self.catalog.requests, 0);
    XCTAssertEqualObjects(session.sessionRecoveryError, self.offline);

    guest.saveError = nil;
    /// The foreground scene starts loading only when the guest has a server identity.
    let recovered = [self expectationForNotification:LWUserSessionRecoveredNotification object:nil handler:^BOOL(NSNotification *note) {
        XCTAssertTrue(NSThread.isMainThread);
        XCTAssertNil(session.sessionRecoveryError);
        XCTAssertEqual(session.currentUser, guest);
        XCTAssertGreaterThan(guest.objectId.length, 0u);
        [self.catalog refreshWithCompletion:nil];
        return YES;
    }];
    [session retrySessionRecovery];
    [session retrySessionRecovery];
    [self waitForExpectations:@[recovered] timeout:3];
    XCTAssertEqual(session.resets, 0);
    XCTAssertEqual(guest.saves, 2);
    XCTAssertEqual(guest.fetches, 0);
    XCTAssertEqual(self.catalog.requests, 1);
#if TARGET_OS_IOS
    XCTAssertEqual(session.installationReads, 0u);
#endif
    [self answer:@[] error:nil];
}

/// A failed subscription refresh leaves the stored identity usable for the public catalog.
- (void)testOfflineReturningGuestDoesNotRequireRecovery {
    let session = self.catalog.session;
    session.guest.objectId = @"returning-guest";
    session.guest.fetchError = self.offline;
    [session prepareSessionWithCompletion:^(NSError *error) {
        XCTAssertEqualObjects(error, self.offline);
        XCTAssertFalse([session recoverFromInvalidSessionError:error]);
        XCTAssertNil(session.sessionRecoveryError);
    }];
    [session retrySessionRecovery];
    XCTAssertFalse(session.isRecoveringSession);
    XCTAssertEqual(session.resets, 0);
    XCTAssertEqual(session.guest.saves, 0);
    XCTAssertEqual(session.guest.fetches, 1);
    XCTAssertEqualObjects(session.guest.objectId, @"returning-guest");
}

/// A rejection from a public query sent before logout cannot invalidate the next guest.
- (void)testExpiredCatalogRequestCannotReplaceANewListener {
    let session = self.catalog.session;
    session.guest.objectId = @"previous";
    let rejected = [NSError errorWithDomain:PFParseErrorDomain code:kPFErrorInvalidSessionToken userInfo:nil];
#if TARGET_OS_IOS
    let discarded = [self expectationWithDescription:@"Release the previous listener's waiter without a catalog publication"];
    [self.catalog refreshWithCompletion:^(NSError *error) {
        XCTAssertNil(error);
        [discarded fulfill];
    }];
#else
    [self.catalog refreshWithCompletion:nil];
#endif
    let guest = [[LWFixtureUser alloc] initWithClassName:PFUser.parseClassName];
    session.guest = guest;
#if TARGET_OS_IOS
    id observer = [NSNotificationCenter.defaultCenter addObserverForName:LWCatalogDidFinishLoadingNotification object:self.catalog queue:nil usingBlock:^(NSNotification *note) {
        XCTFail(@"A discarded response must not update the catalog.");
    }];
    self.catalog.reply(nil, rejected);
    self.catalog.reply = nil;
    [self waitForExpectations:@[discarded] timeout:3];
    [NSNotificationCenter.defaultCenter removeObserver:observer];
    XCTAssertNil(self.catalog.lastError);
    XCTAssertEqual(self.catalog.requests, 1);
#else
    [self answer:nil error:rejected];
#endif
    XCTAssertEqual(session.currentUser, guest);
    XCTAssertEqual(session.resets, 0);
    XCTAssertFalse(session.isRecoveringSession);
}

#if TARGET_OS_IOS
/// The scene's refresh can arrive before a delayed response for the signed-out account.
- (void)testNewGuestRefreshCoalescesBehindExpiredRequestWithoutPublishingItsError {
    let session = self.catalog.session;
    session.guest.objectId = @"previous";
    [self.catalog refreshWithCompletion:nil];
    [self answer:@[[self podcast:@"Visible" state:@"live" followers:1]] error:nil];
    let visible = self.catalog.liveChannels;
    __block NSUInteger callbacks = 0;
    LWCatalogResultHandler completion = ^(NSError *error) {
        XCTAssertNil(error);
        XCTAssertEqualObjects(self.catalog.liveChannels.firstObject.name, @"Fresh");
        callbacks++;
    };
    [self.catalog refreshWithCompletion:completion];
    let guest = [[LWFixtureUser alloc] initWithClassName:PFUser.parseClassName];
    guest.objectId = @"guest";
    session.guest = guest;
    [self.catalog refreshWithCompletion:nil];
    [self.catalog refreshWithCompletion:completion];
    XCTAssertEqual(self.catalog.requests, 2);
    let started = [self expectationWithDescription:@"One fresh request for the current guest"];
    self.catalog.onRequest = ^{ [started fulfill]; };
    __block NSUInteger publications = 0;
    id observer = [NSNotificationCenter.defaultCenter addObserverForName:LWCatalogDidFinishLoadingNotification object:self.catalog queue:nil usingBlock:^(NSNotification *note) {
        publications++;
    }];
    let stale = self.catalog.reply;
    self.catalog.reply = nil;
    stale(nil, [NSError errorWithDomain:PFParseErrorDomain code:kPFErrorInvalidSessionToken userInfo:nil]);
    [self waitForExpectations:@[started] timeout:3];
    self.catalog.onRequest = nil;
    XCTAssertEqual(self.catalog.requests, 3);
    XCTAssertNil(self.catalog.lastError);
    XCTAssertEqual(self.catalog.liveChannels, visible);
    XCTAssertEqual(callbacks, 0u);
    XCTAssertEqual(publications, 0u);
    XCTAssertEqual(session.resets, 0);
    [self answer:@[[self podcast:@"Fresh" state:@"live" followers:2]] error:nil];
    [NSNotificationCenter.defaultCenter removeObserver:observer];
    XCTAssertEqual(callbacks, 2u);
    XCTAssertEqual(publications, 1u);
    XCTAssertEqual(self.catalog.requests, 3);
    XCTAssertNil(self.catalog.reply);
    XCTAssertEqual(session.currentUser, guest);
}

/// The new guest can fail in its own right. Only that failure should remain, with no automatic loop.
- (void)testCurrentGuestFailureEndsQueuedRefreshWithoutAnotherRequest {
    let session = self.catalog.session;
    session.guest.objectId = @"previous";
    [self.catalog refreshWithCompletion:nil];
    [self answer:nil error:self.offline];
    [self.catalog refreshWithCompletion:nil];
    session.guest = [[LWFixtureUser alloc] initWithClassName:PFUser.parseClassName];
    session.guest.objectId = @"guest";
    XCTAssertNil(self.catalog.lastError);
    [self.catalog refreshWithCompletion:nil];
    let started = [self expectationWithDescription:@"Refresh the new guest after a stale success"];
    self.catalog.onRequest = ^{ [started fulfill]; };
    self.catalog.reply(@[[self podcast:@"Stale" state:@"live" followers:1]], nil);
    [self waitForExpectations:@[started] timeout:3];
    self.catalog.onRequest = nil;
    XCTAssertNil(self.catalog.liveChannels);
    [self answer:nil error:self.offline];
    XCTAssertEqual(self.catalog.requests, 3);
    XCTAssertNil(self.catalog.reply);
    XCTAssertEqual(session.resets, 0);
}
#endif

- (void)testFailedGuestRecoveryKeepsTheListAndAllowsAnotherAttempt {
    let session = self.catalog.session;
    session.guest.saveError = self.offline;
    [self.catalog refreshWithCompletion:nil];
    [self answer:@[ [self podcast:@"Alpha" state:@"live" followers:1] ] error:nil];
    let previous = self.catalog.liveChannels;
    let rejected = [NSError errorWithDomain:PFParseErrorDomain code:kPFErrorInvalidSessionToken userInfo:nil];
    __block NSInteger successes = 0;
    id token = [NSNotificationCenter.defaultCenter addObserverForName:LWUserSessionRecoveredNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
        successes++;
    }];
    let failed = [self expectationForNotification:LWUserSessionRecoveryFailedNotification object:self.offline handler:nil];
    [self.catalog refreshWithCompletion:nil];
    [self answer:nil error:rejected];
    [self waitForExpectations:@[failed] timeout:3];
    XCTAssertEqual(successes, 0);
    XCTAssertEqual(self.catalog.liveChannels, previous);
    session.guest.saveError = nil;
    let recovered = [self expectationForNotification:LWUserSessionRecoveredNotification object:nil handler:nil];
    XCTAssertTrue([session recoverFromInvalidSessionError:rejected]);
    XCTAssertTrue([session recoverFromInvalidSessionError:rejected]);
    [self waitForExpectations:@[recovered] timeout:3];
    XCTAssertEqual(successes, 1);
    XCTAssertEqual(session.resets, 2);
    [NSNotificationCenter.defaultCenter removeObserver:token];
}

/// A rejected startup session has no catalog request to report a failed guest save.
- (void)testStartupRecoveryCanRetryTheSameGuestWithoutAnotherForegroundTransition {
    let session = self.catalog.session;
    let rejected = [NSError errorWithDomain:PFParseErrorDomain code:kPFErrorInvalidSessionToken userInfo:nil];
    session.guest.saveError = self.offline;
    let failed = [self expectationForNotification:LWUserSessionRecoveryFailedNotification object:self.offline handler:nil];
    XCTAssertTrue([session recoverFromInvalidSessionError:rejected]);
    [self waitForExpectations:@[failed] timeout:3];
    XCTAssertNil(self.catalog.liveChannels);
    XCTAssertEqual(self.catalog.requests, 0);
    XCTAssertEqualObjects(session.sessionRecoveryError, self.offline);
    session.guest.saveError = nil;
    let recovered = [self expectationForNotification:LWUserSessionRecoveredNotification object:nil handler:nil];
    [session retrySessionRecovery];
    XCTAssertTrue(session.isRecoveringSession);
    [session retrySessionRecovery];
    [self waitForExpectations:@[recovered] timeout:3];
    XCTAssertFalse(session.isRecoveringSession);
    XCTAssertNil(session.sessionRecoveryError);
    XCTAssertEqual(session.resets, 1);
    XCTAssertEqual(session.guest.saves, 2);
    XCTAssertNotNil(session.guest.objectId);
    [session retrySessionRecovery];
    XCTAssertEqual(session.guest.saves, 2);
    XCTAssertEqual(session.guest.fetches, 0);
}

- (void)testReconnectCatchesUpAndLiveEventsWorkWithoutViews {
    let client = self.catalog.client;
    [self.catalog startListening];
    [client deliver:@"{\"op\":\"subscribed\",\"requestId\":1}"];
    [self answer:@[] error:nil];
    [self.catalog stopListening];
    [self.catalog startListening];
    XCTAssertEqual(client.registrations, 1);
    [client deliver:@"{\"op\":\"subscribed\",\"requestId\":1}"];
    [self answer:@[ [self podcast:@"Alpha" state:@"live" followers:5], [self podcast:@"Beta" state:@"live" followers:6] ] error:nil];
    let alpha = [self.catalog loadedChannelWithId:@"alpha"];
    XCTAssertEqualObjects(self.catalog.liveChannels.firstObject.name, @"Beta");
    [client deliver:@"{\"op\":\"update\",\"requestId\":1,\"object\":{\"objectId\":\"alpha\",\"followerCount\":7}}"];
    XCTAssertEqual(self.catalog.liveChannels.firstObject, alpha);
    XCTAssertEqual(alpha.listenerCount, 3);
    [client deliver:@"{\"op\":\"update\",\"requestId\":1,\"object\":{\"objectId\":\"alpha\",\"state\":\"offline\"}}"];
    [self answer:@[ [self podcast:@"Alpha" state:@"offline" followers:7] ] error:nil];
    XCTAssertEqual(self.catalog.liveChannels.count, 0u);
    XCTAssertFalse(alpha.isLive);
    [client deliver:@"{\"op\":\"subscribed\",\"requestId\":1}"];
    [self answer:@[] error:nil];
    XCTAssertNil([self.catalog loadedChannelWithId:@"alpha"]);
}

- (void)testLiveCountsSurviveAnOlderResponseDuringReconnect {
    let client = self.catalog.client;
    [self.catalog startListening];
    [client deliver:@"{\"op\":\"subscribed\",\"requestId\":1}"];
    [self answer:@[ [self podcast:@"Alpha" state:@"live" followers:5], [self podcast:@"Beta" state:@"live" followers:6] ] error:nil];
    let alpha = [self.catalog loadedChannelWithId:@"alpha"];
    [client deliver:@"{\"op\":\"subscribed\",\"requestId\":1}"];
    [client deliver:@"{\"op\":\"update\",\"requestId\":1,\"object\":{\"objectId\":\"alpha\",\"listenerCount\":12}}"];
    [client deliver:@"{\"op\":\"update\",\"requestId\":1,\"object\":{\"objectId\":\"alpha\",\"followerCount\":8}}"];
    XCTAssertEqual(self.catalog.liveChannels.firstObject, alpha);
    [self answer:@[ [self podcast:@"Alpha" state:@"live" followers:5], [self podcast:@"Beta" state:@"live" followers:7] ] error:nil];
    XCTAssertEqual(alpha.listenerCount, 12);
    XCTAssertEqual(alpha.followerCount, 8);
    XCTAssertEqual(self.catalog.liveChannels.firstObject, alpha);
    XCTAssertEqual([self.catalog loadedChannelWithId:@"beta"].followerCount, 7);
    [self.catalog refreshWithCompletion:nil];
    [self answer:@[ [self podcast:@"Alpha" state:@"live" followers:4] ] error:nil];
    XCTAssertEqual(alpha.followerCount, 4);
    XCTAssertEqual(alpha.listenerCount, 3);
}

/// The offline transition happened during the gap. Only the return to live reaches the subscription.
- (void)testSingleLiveEventDuringReconnectOverridesAnOlderOfflineSnapshot {
    let client = self.catalog.client;
    [self.catalog startListening];
    [client deliver:@"{\"op\":\"subscribed\",\"requestId\":1}"];
    [self answer:@[ [self podcast:@"Alpha" state:@"live" followers:5] ] error:nil];
    let alpha = self.catalog.liveChannels.firstObject;
    [self.catalog stopListening];
    [self.catalog startListening];
    [client deliver:@"{\"op\":\"subscribed\",\"requestId\":1}"];
    [client deliver:@"{\"op\":\"update\",\"requestId\":1,\"object\":{\"objectId\":\"alpha\",\"state\":\"live\"}}"];
    XCTAssertEqual(self.catalog.requests, 2);
    [self answer:@[ [self podcast:@"Alpha" state:@"offline" followers:5] ] error:nil];
    XCTAssertTrue(alpha.isLive);
    XCTAssertEqual(self.catalog.liveChannels.firstObject, alpha);
    XCTAssertEqual(self.catalog.requests, 3);
    [self answer:@[ [self podcast:@"Alpha" state:@"live" followers:6] ] error:nil];
    XCTAssertEqual(alpha.followerCount, 6);
    XCTAssertEqual(self.catalog.requests, 3);
    XCTAssertNil(self.catalog.reply);
}

/// Count updates can include the current state on every request without requiring another fetch.
- (void)testMatchingStateDuringCatchUpDoesNotQueueAnotherFetch {
    let client = self.catalog.client;
    [self.catalog startListening];
    [client deliver:@"{\"op\":\"subscribed\",\"requestId\":1}"];
    [self answer:@[ [self podcast:@"Alpha" state:@"live" followers:5] ] error:nil];
    [client deliver:@"{\"op\":\"subscribed\",\"requestId\":1}"];
    [client deliver:@"{\"op\":\"update\",\"requestId\":1,\"object\":{\"objectId\":\"alpha\",\"state\":\"live\",\"listenerCount\":12}}"];
    [self answer:@[ [self podcast:@"Alpha" state:@"live" followers:5] ] error:nil];
    XCTAssertEqual(self.catalog.liveChannels.firstObject.listenerCount, 12);
    XCTAssertEqual(self.catalog.requests, 2);
    XCTAssertNil(self.catalog.reply);
}

/// The second event matches the displayed state while the first request still has an older snapshot.
- (void)testLiveReversalDuringFetchNeedsNoNewSubscription {
    let client = self.catalog.client;
    [self.catalog startListening];
    [client deliver:@"{\"op\":\"subscribed\",\"requestId\":1}"];
    [self answer:@[ [self podcast:@"Alpha" state:@"live" followers:5] ] error:nil];
    let alpha = self.catalog.liveChannels.firstObject;
    /// A listener must see both changes even when the final state matches the displayed one.
    let states = NSMutableArray.new;
    id token = [NSNotificationCenter.defaultCenter addObserverForName:LWPushNotificationChannelStateUpdated object:nil queue:nil usingBlock:^(NSNotification *note) {
        [states addObject:note.userInfo[kUserInfoChannelStateKey]];
    }];
    [client deliver:@"{\"op\":\"update\",\"requestId\":1,\"object\":{\"objectId\":\"alpha\",\"state\":\"offline\"}}"];
    [client deliver:@"{\"op\":\"update\",\"requestId\":1,\"object\":{\"objectId\":\"alpha\",\"state\":\"live\"}}"];
    XCTAssertEqual(self.catalog.requests, 2);
    [self answer:@[ [self podcast:@"Alpha" state:@"offline" followers:5] ] error:nil];
    XCTAssertEqual(self.catalog.requests, 3);
    XCTAssertTrue(alpha.isLive);
    [self answer:@[ [self podcast:@"Alpha" state:@"live" followers:5] ] error:nil];
    XCTAssertEqual(self.catalog.liveChannels.firstObject, alpha);
    XCTAssertTrue(alpha.isLive);
    XCTAssertNil(self.catalog.reply);
    [NSNotificationCenter.defaultCenter removeObserver:token];
    XCTAssertEqualObjects(states, (@[ @"offline", @"live" ]));
}

/// Only the first event of a finished broadcast says so, whatever was on before. A loaded state never does.
- (void)testObservedEndOfABroadcastIsMarked {
    let client = self.catalog.client;
    [self.catalog startListening];
    [client deliver:@"{\"op\":\"subscribed\",\"requestId\":1}"];
    [self answer:@[ [self podcast:@"Alpha" state:@"live" followers:5] ] error:nil];
    let marks = NSMutableArray.new;
    id token = [NSNotificationCenter.defaultCenter addObserverForName:LWPushNotificationChannelStateUpdated object:nil queue:nil usingBlock:^(NSNotification *note) {
        [marks addObject:note.userInfo[kUserInfoBroadcastEndedKey] ?: @NO];
    }];
    for (NSString *state in @[@"postshow", @"offline", @"online"]) {
        [client deliver:[NSString stringWithFormat:@"{\"op\":\"update\",\"requestId\":1,\"object\":{\"objectId\":\"alpha\",\"state\":\"%@\",\"updatedAt\":\"2026-12-23T01:42:16.054Z\"}}", state]];
    }
    [NSNotificationCenter.defaultCenter removeObserver:token];
    XCTAssertEqualObjects(marks, (@[@NO, @YES, @NO]));
}

- (void)testStateChangeDuringRefreshTriggersOneCatchUp {
    let client = self.catalog.client;
    [self.catalog startListening];
    [client deliver:@"{\"op\":\"subscribed\",\"requestId\":1}"];
    [self answer:@[ [self podcast:@"Alpha" state:@"live" followers:5] ] error:nil];
    let alpha = self.catalog.liveChannels.firstObject;
    [self.catalog refreshWithCompletion:nil];
    [client deliver:@"{\"op\":\"update\",\"requestId\":1,\"object\":{\"objectId\":\"alpha\",\"state\":\"offline\"}}"];
    [client deliver:@"{\"op\":\"subscribed\",\"requestId\":1}"];
    [self answer:@[ [self podcast:@"Alpha" state:@"live" followers:5] ] error:nil];
    XCTAssertEqual(self.catalog.requests, 3);
    [self answer:@[ [self podcast:@"Alpha" state:@"offline" followers:5] ] error:nil];
    XCTAssertFalse(alpha.isLive);
    XCTAssertEqual(self.catalog.requests, 3);
    XCTAssertNil(self.catalog.reply);
}

/// The standard app requires one complete entry with the exact production endpoint.
- (void)testPreviewBackendRequiresOneProductionConfiguration {
    /// Both Debug and Release use this identifier for the standard app.
    let bundle = @"work.layered.Playable";
    /// The fixture starts with an unrelated server and contains only synthetic credentials.
    NSMutableDictionary *entry = [LWStagingFixture.backends.firstObject mutableCopy];
    /// Mutating the single entry exercises each invalid field in isolation.
    let configuration = @{ @"Backends": @[ entry ] };
    XCTAssertNil([LWBackendSwitch previewBackendForConfiguration:configuration bundleIdentifier:bundle]);
    entry[@"ParseServerUrl"] = @"https://parse-server.podlive.eu/parse";
    XCTAssertEqualObjects([LWBackendSwitch previewBackendForConfiguration:configuration bundleIdentifier:bundle], entry);
    XCTAssertNil([LWBackendSwitch previewBackendForConfiguration:configuration bundleIdentifier:LWStagingBundle]);
    XCTAssertNil([LWBackendSwitch previewBackendForConfiguration:configuration bundleIdentifier:nil]);
    XCTAssertNil([LWBackendSwitch previewBackendForConfiguration:@{} bundleIdentifier:bundle]);
    XCTAssertNil([LWBackendSwitch previewBackendForConfiguration:@{ @"Backends": @[] } bundleIdentifier:bundle]);
    XCTAssertNil(([LWBackendSwitch previewBackendForConfiguration:@{ @"Backends": @[ entry, entry ] } bundleIdentifier:bundle]));
    XCTAssertNil([LWBackendSwitch previewBackendForConfiguration:@{ @"Backends": @[ NSNull.null ] } bundleIdentifier:bundle]);
    entry[@"ParseClientKey"] = @"";
    XCTAssertNil([LWBackendSwitch previewBackendForConfiguration:configuration bundleIdentifier:bundle]);
    entry[@"ParseClientKey"] = @"fixture-key";
    entry[@"ParseServerUrl"] = @"https://parse-server.podlive.eu/parse/";
    XCTAssertNil([LWBackendSwitch previewBackendForConfiguration:configuration bundleIdentifier:bundle]);
}

/// Debug and Release both require the exact Playable Test identity and a single staging entry.
- (void)testStagingBackendRequiresSeparateBundle {
    /// A suffix alone must never authorize a different app.
    let bundle = LWStagingBundle;
    /// Only the URL matches the real service. The fixture never opens a connection.
    NSMutableDictionary *entry = [LWStagingFixture.backends.firstObject mutableCopy];
    entry[@"ParseServerUrl"] = @"https://parse-server-staging.podlive.eu/parse";
    /// A single entry lets the test vary the bundle independently of the server.
    let configuration = @{ @"Backends": @[ entry ] };
    XCTAssertEqualObjects([LWBackendSwitch previewBackendForConfiguration:configuration bundleIdentifier:bundle], entry);
    XCTAssertNil([LWBackendSwitch previewBackendForConfiguration:configuration bundleIdentifier:@"work.layered.Playable"]);
    XCTAssertNil([LWBackendSwitch previewBackendForConfiguration:configuration bundleIdentifier:LWOtherStagingBundle]);
    XCTAssertNil([LWBackendSwitch previewBackendForConfiguration:configuration bundleIdentifier:@"com.cocoanaut.Podlive"]);
    XCTAssertNil([LWBackendSwitch previewBackendForConfiguration:configuration bundleIdentifier:@"other.staging"]);
    XCTAssertNil(([LWBackendSwitch previewBackendForConfiguration:@{ @"Backends": @[ entry, entry ] } bundleIdentifier:bundle]));
    entry[@"ParseServerUrl"] = [entry[@"ParseServerUrl"] stringByAppendingString:@"/"];
    XCTAssertNil([LWBackendSwitch previewBackendForConfiguration:configuration bundleIdentifier:bundle]);
}

- (void)testBackendSelection {
    XCTAssertNil(LWBackendSwitch.applicationId);
    XCTAssertNil(LWBackendSwitch.clientKey);
    XCTAssertNil(LWBackendSwitch.serverUrl);
    XCTAssertFalse([self.catalog.session configureBackend]);
    XCTAssertFalse(LWBackendSwitch.isStaging);
    XCTAssertNil(LWStagingFixture.applicationId);
    XCTAssertNil(LWTwoBackendFixture.applicationId);
}

// MARK: - Several Registrations of One Podcast

/**
 Builds a registration whose identifier differs from its name.
 @param identifier Invented `objectId`.
 @param name Podcast name, shared between registrations of one podcast.
 @param state Parse state.
 @param followers Follower count of this registration alone.
 @returns A local object without a website or feed.
 */
- (PFObject *)registration:(NSString *)identifier name:(NSString *)name state:(NSString *)state followers:(NSInteger)followers {
    PFObject *object = [self podcast:name state:state followers:followers];
    object.objectId = identifier;
    return object;
}

/**
 Publishes a catalog through the normal fetch.
 @param objects Every registration of the new catalog.
 */
- (void)publish:(NSArray<PFObject *> *)objects {
    [self.catalog refreshWithCompletion:nil];
    [self answer:objects error:nil];
}

/**
 Reads the visible order.
 @param section Live or offline.
 @returns The identifier of each card.
 */
- (NSArray<NSString *> *)cardsInSection:(LWChannelListSection)section {
    return [self.catalog.channelsForCurrentFilterCriteria[@(section)] valueForKey:@"channelId"];
}

/// One card adds up the followers, reads its text from the leader and its broadcast from the member on air.
- (void)testRegistrationsOfOnePodcastShareOneCard {
    PFObject *small = [self registration:@"small" name:@"Evening Talk Live" state:@"live" followers:5];
    small[LWChannelFieldListenerCount] = @42;
    small[LWChannelFieldStreamUrl] = @"https://stream.invalid/small";
    small[LWChannelFieldDescription] = @"Small";
    PFObject *large = [self registration:@"large" name:@"Evening Talk" state:@"offline" followers:20];
    large[LWChannelFieldStreamUrl] = @"https://stream.invalid/large";
    large[LWChannelFieldDescription] = @"Large";
    [self publish:@[[self podcast:@"Other" state:@"live" followers:22], large, small]];
    XCTAssertEqualObjects([self cardsInSection:LWChannelSectionLive], (@[@"large", @"other"]));
    XCTAssertEqual(self.catalog.channelsForCurrentFilterCriteria[@(LWChannelSectionOffline)].count, 0u);
    LWChannel *card = self.catalog.liveChannels.firstObject;
    XCTAssertEqual(card.followerCount, 25);
    XCTAssertEqual(card.listenerCount, 42);
    XCTAssertEqual(card.state, LWChannelStateLive);
    XCTAssertEqualObjects(card.name, @"Evening Talk");
    XCTAssertEqualObjects(card.channelDescription, @"Large");
    XCTAssertEqualObjects(card.streamURL.lastPathComponent, @"small");
    XCTAssertEqual(card.playbackChannel, [self.catalog loadedChannelWithId:@"small"]);
    XCTAssertEqual(card.leader, [self.catalog loadedChannelWithId:@"large"]);
    for (NSString *identifier in @[@"small", @"large"]) {
        XCTAssertEqual([self.catalog podcastWithId:identifier], card);
        XCTAssertEqual([self.catalog channelWithId:identifier], card);
    }
    XCTAssertNil([self.catalog podcastWithId:@"missing"]);
    XCTAssertNil([self.catalog podcastWithId:nil]);
}

/// Another leader changes the text and nothing that lists, details or selections hold on to.
- (void)testCardKeepsItsIdentityWhenAnotherRegistrationLeads {
    [self publish:@[[self registration:@"a" name:@"Evening Talk" state:@"offline" followers:20],
                    [self registration:@"b" name:@"Evening Talk Live" state:@"offline" followers:19],
                    [self podcast:@"Other" state:@"offline" followers:40]]];
    LWChannel *card = [self.catalog podcastWithId:@"a"];
    XCTAssertEqualObjects([self cardsInSection:LWChannelSectionOffline], (@[@"other", @"a"]));
    [self.catalog startListening];
    [self.catalog.client deliver:@"{\"op\":\"connected\"}"];
    [self.catalog.client deliver:@"{\"op\":\"update\",\"requestId\":1,\"object\":{\"objectId\":\"b\",\"followerCount\":21}}"];
    XCTAssertEqual(card.leader.channelId, [self.catalog loadedChannelWithId:@"b"].channelId);
    XCTAssertEqualObjects(card.name, @"Evening Talk Live");
    XCTAssertEqualObjects(card.channelId, @"a");
    XCTAssertEqual(card.followerCount, 41);
    XCTAssertEqualObjects([self cardsInSection:LWChannelSectionOffline], (@[@"a", @"other"]));
    [self publish:@[[self registration:@"a" name:@"Evening Talk" state:@"live" followers:2],
                    [self registration:@"b" name:@"Evening Talk Live" state:@"offline" followers:30]]];
    XCTAssertEqual(self.catalog.liveChannels.firstObject, card);
    XCTAssertEqualObjects(card.channelId, @"a");
}

/// Registrations appear, change their name and disappear whilst the app runs.
- (void)testCatalogRegroupsWhenRegistrationsChange {
    [self publish:@[[self registration:@"a" name:@"Evening Talk" state:@"offline" followers:5]]];
    LWChannel *single = [self.catalog podcastWithId:@"a"];
    XCTAssertEqual(single, [self.catalog loadedChannelWithId:@"a"]);
    [self publish:@[[self registration:@"a" name:@"Evening Talk" state:@"offline" followers:5],
                    [self registration:@"b" name:@"Evening Talk Podcast" state:@"offline" followers:9]]];
    LWChannel *card = [self.catalog podcastWithId:@"a"];
    XCTAssertEqualObjects(card.channelId, @"a");
    XCTAssertEqual(card.members.count, 2u);
    XCTAssertEqual([self.catalog loadedChannelWithId:@"a"], single);
    [self publish:@[[self registration:@"a" name:@"Evening Talk" state:@"offline" followers:5],
                    [self registration:@"b" name:@"Morning Talk" state:@"offline" followers:9]]];
    XCTAssertEqual([self.catalog podcastWithId:@"a"], single);
    XCTAssertEqualObjects([self cardsInSection:LWChannelSectionOffline], (@[@"b", @"a"]));
    [self publish:@[[self registration:@"a" name:@"Evening Talk" state:@"offline" followers:5],
                    [self registration:@"b" name:@"Evening Talk" state:@"offline" followers:9]]];
    NSString *shown = [self.catalog podcastWithId:@"a"].channelId, *other = [shown isEqual:@"a"] ? @"b" : @"a";
    [self publish:@[[self registration:other name:@"Evening Talk" state:@"offline" followers:5]]];
    XCTAssertNil([self.catalog loadedChannelWithId:shown]);
    XCTAssertEqualObjects([self.catalog podcastWithId:shown].channelId, other);
}

/// Two registrations can broadcast at once. The card stays with the first until it ends, and afterward with the last.
- (void)testCardStaysWithTheBroadcastItShows {
    PFObject *(^talk)(NSString *, NSString *, NSInteger) = ^(NSString *identifier, NSString *state, NSInteger listeners) {
        PFObject *object = [self registration:identifier name:@"Evening Talk" state:state followers:[identifier isEqual:@"a"] ? 9 : 5];
        object[LWChannelFieldListenerCount] = @(listeners);
        return object;
    };
    [self publish:@[talk(@"a", @"offline", 0), talk(@"b", @"live", 3)]];
    LWChannel *card = [self.catalog podcastWithId:@"a"];
    XCTAssertEqualObjects(card.playbackChannel.channelId, @"b");
    [self publish:@[talk(@"a", @"live", 80), talk(@"b", @"live", 3)]];
    XCTAssertEqualObjects(card.playbackChannel.channelId, @"b");
    [self publish:@[talk(@"a", @"live", 80), talk(@"b", @"postshow", 3)]];
    XCTAssertEqualObjects(card.playbackChannel.channelId, @"a");
    [self publish:@[talk(@"a", @"offline", 0), talk(@"b", @"preshow", 3)]];
    XCTAssertEqual(card.state, LWChannelStatePreshow);
    [self publish:@[talk(@"a", @"offline", 0), talk(@"b", @"offline", 0)]];
    XCTAssertEqualObjects(card.playbackChannel.channelId, @"b");
    XCTAssertEqual(self.catalog.channelsForCurrentFilterCriteria[@(LWChannelSectionOffline)].firstObject, card);
}

/// The first list stands without the config. Its arrival regroups once, and a repeated or broken value does nothing.
- (void)testCorrectionsRegroupTheLoadedCatalogOnce {
    __block NSInteger regroups = 0;
    id token = [NSNotificationCenter.defaultCenter addObserverForName:LWCatalogDidRegroupNotification object:self.catalog queue:nil
                                                          usingBlock:^(NSNotification *note) { regroups++; }];
    [self addTeardownBlock:^{ [NSNotificationCenter.defaultCenter removeObserver:token]; }];
    [self.catalog takeCorrections:@"broken"];
    [self publish:@[[self registration:@"a" name:@"Alpha" state:@"offline" followers:5],
                    [self registration:@"b" name:@"Bravo" state:@"live" followers:9],
                    [self registration:@"c" name:@"Bravo Live" state:@"offline" followers:1]]];
    XCTAssertEqualObjects([self cardsInSection:LWChannelSectionLive], @[@"b"]);
    XCTAssertEqualObjects([self cardsInSection:LWChannelSectionOffline], @[@"a"]);
    [self.catalog takeCorrections:@{@"merge": @7}];
    XCTAssertEqual(regroups, 0);
    NSDictionary *corrections = @{@"merge": @[@[@"a", @"b"]], @"split": @[@"c"]};
    [self.catalog takeCorrections:corrections];
    [self.catalog takeCorrections:corrections.copy];
    XCTAssertEqual(regroups, 1);
    XCTAssertEqualObjects([self cardsInSection:LWChannelSectionLive], @[@"b"]);
    XCTAssertEqualObjects([self cardsInSection:LWChannelSectionOffline], @[@"c"]);
    XCTAssertEqual([self.catalog podcastWithId:@"a"], self.catalog.liveChannels.firstObject);
    [self.catalog takeCorrections:nil];
    XCTAssertEqual(regroups, 2);
    XCTAssertEqualObjects([self cardsInSection:LWChannelSectionOffline], @[@"a"]);
}

/// The name of a small registration and a follow stored under it both find the card.
- (void)testSearchAndFavoritesFindCardsThroughAnyRegistration {
    PFObject *first = [self registration:@"a" name:@"Evening Talk" state:@"offline" followers:20];
    PFObject *second = [self registration:@"b" name:@"Studio Seven" state:@"offline" followers:3];
    first[LWChannelFieldWebsiteUrl] = second[LWChannelFieldWebsiteUrl] = @"https://talk.invalid/";
    [self publish:@[first, second, [self podcast:@"Other" state:@"offline" followers:1]]];
    LWChannel *card = [self.catalog podcastWithId:@"a"];
    XCTAssertEqualObjects([self.catalog channelsMatchingSearchTerm:@"seven" favoriteIDs:nil][@(LWChannelSectionOffline)], @[card]);
    XCTAssertEqualObjects([self.catalog channelsMatchingSearchTerm:nil favoriteIDs:[NSSet setWithObject:@"b"]][@(LWChannelSectionOffline)], @[card]);
    self.catalog.session.guest[kChannelsKeyPath] = @[@"b"];
    self.catalog.channelFilterCriteria = LWChannelFilterCriteriaSubscribed;
    XCTAssertEqualObjects([self cardsInSection:LWChannelSectionOffline], @[@"a"]);
    XCTAssertTrue([self.catalog.session.guest isSubscribedToChannel:card]);
    [self.catalog.session.guest toggleSubscriptionForChannel:card];
    XCTAssertEqualObjects(self.catalog.session.guest.channelIds, @[]);
    [self.catalog.session.guest toggleSubscriptionForChannel:card];
    XCTAssertEqualObjects(self.catalog.session.guest.channelIds, @[@"a"]);
}

/// Following writes one identifier. Unfollowing removes all of them, also after a failed save and a retry.
- (void)testFavoritesFollowTheLeaderAndRemoveEveryRegistration {
    [self publish:@[[self registration:@"a" name:@"Evening Talk" state:@"offline" followers:20],
                    [self registration:@"b" name:@"Evening Talk Live" state:@"offline" followers:3],
                    [self registration:@"c" name:@"Evening Talk Stream" state:@"offline" followers:2]]];
    LWChannel *card = [self.catalog podcastWithId:@"c"];
    LWFixtureUser *guest = self.catalog.session.guest;
    guest.objectId = @"saved-guest";
    LWPodcastFavorites *favorites = [[LWPodcastFavorites alloc] initWithUsers:self.catalog.session defaults:nil];
    [favorites toggleChannel:card];
    XCTAssertEqual(guest.saves, 1);
    XCTAssertEqualObjects(guest.channelIds, @[@"a"]);

    /// A fresh object has no unsaved operation left from the follow above.
    LWFixtureUser *returning = [[LWFixtureUser alloc] initWithClassName:PFUser.parseClassName];
    returning.objectId = guest.objectId;
    returning[kChannelsKeyPath] = @[@"b", @"other", @"c"];
    returning.saveError = self.offline;
    self.catalog.session.guest = returning;
    [favorites reload];
    XCTAssertTrue([card isFollowedInChannelIds:favorites.channelIDs]);
    [favorites toggleChannel:card];
    XCTAssertFalse([card isFollowedInChannelIds:favorites.channelIDs]);
    XCTAssertEqualObjects(favorites.saveError, self.offline);
    XCTAssertEqual(returning.saves, 1);
    /// The server still has both registrations when the listener comes back.
    [returning setObject:@[@"b", @"other", @"c"] forKey:kChannelsKeyPath];
    [favorites reload];
    XCTAssertEqualObjects(favorites.channelIDs, [NSSet setWithObject:@"other"]);
    returning.saveError = nil;
    [favorites retry];
    XCTAssertFalse(favorites.hasPendingChanges);
    XCTAssertEqual(returning.saves, 3);
    XCTAssertEqualObjects(returning.channelIds, @[@"other"]);
}

/// A follow that is still waiting for its save cannot bring the podcast back after it was removed.
- (void)testUnfollowingAlsoRemovesUnsavedFollows {
    [self publish:@[[self registration:@"a" name:@"Evening Talk" state:@"offline" followers:20],
                    [self registration:@"b" name:@"Evening Talk Live" state:@"offline" followers:19]]];
    LWChannel *card = [self.catalog podcastWithId:@"a"];
    LWFixtureUser *guest = self.catalog.session.guest;
    guest.objectId = @"saved-guest";
    guest[kChannelsKeyPath] = @[@"b"];
    guest.deferSave = YES;
    LWPodcastFavorites *favorites = [[LWPodcastFavorites alloc] initWithUsers:self.catalog.session defaults:nil];
    [favorites toggleChannel:card];
    [favorites toggleChannel:card];
    XCTAssertTrue([favorites.channelIDs containsObject:@"a"]);
    [favorites toggleChannel:card];
    XCTAssertEqual(favorites.channelIDs.count, 0u);
    for (NSInteger attempt = 0; favorites.hasPendingChanges && attempt < 5; attempt++) {
        PFBooleanResultBlock reply = guest.reply;
        guest.reply = nil;
        reply(YES, nil);
    }
    XCTAssertFalse(favorites.hasPendingChanges);
    XCTAssertEqual(guest.channelIds.count, 0u);
}

// MARK: - Sections by Activity

/**
 Builds a podcast off air.
 @param name Podcast name. Its lowercase form is the identifier.
 @param activity Value of the activity field, or `nil` to leave the field out.
 @returns A local object with one follower.
 */
- (PFObject *)podcast:(NSString *)name activity:(id)activity {
    PFObject *object = [self podcast:name state:@"offline" followers:1];
    if (activity) object[LWChannelFieldLastActivityAt] = activity;
    return object;
}

/**
 Divides the published catalog.
 @param now Moment the ages are measured from.
 @param order The listener's choice.
 @returns The identifiers of each section in order.
 */
- (NSArray<NSArray<NSString *> *> *)sectionsAt:(NSDate *)now by:(LWActivityOrder)order {
    NSDictionary *sections = [LWActivitySections sectionsForCatalog:[self.catalog channelsMatchingSearchTerm:nil favoriteIDs:nil]
                                                                now:now order:order];
    XCTAssertEqual(sections.count, (NSUInteger)LWActivitySectionCount);
    NSMutableArray *identifiers = NSMutableArray.new;
    for (NSInteger section = 0; section < LWActivitySectionCount; section++) {
        [identifiers addObject:[sections[@(section)] valueForKey:@"channelId"]];
    }
    return identifiers;
}

/**
 Divides the published catalog in the order both apps start with.
 @param now Moment the ages are measured from.
 @returns The identifiers of each section in order.
 */
- (NSArray<NSArray<NSString *> *> *)sectionsAt:(NSDate *)now {
    return [self sectionsAt:now by:LWActivityOrderLatest];
}

/// Exactly 30 and 365 days still belong to the younger section. On air wins over any date.
- (void)testActivityDividesTheCatalogAtItsLimits {
    NSDate *now = [NSDate dateWithTimeIntervalSince1970:1800000000];
    NSDate *(^ago)(NSTimeInterval) = ^(NSTimeInterval seconds) { return [now dateByAddingTimeInterval:-seconds]; };
    NSTimeInterval day = 86400;
    PFObject *live = [self podcast:@"Live" state:@"live" followers:1], *break_ = [self podcast:@"Break" state:@"break" followers:9];
    live[LWChannelFieldLastActivityAt] = ago(900 * day);
    [self publish:@[live, break_,
        [self podcast:@"Zulu" activity:ago(400 * day)], [self podcast:@"alpha" activity:nil],
        [self podcast:@"Year" activity:ago(365 * day)], [self podcast:@"Over" activity:ago(365 * day + 1)],
        [self podcast:@"Month" activity:ago(30 * day)], [self podcast:@"Later" activity:ago(30 * day + 1)],
        [self podcast:@"Today" activity:ago(60)], [self podcast:@"Future" activity:ago(-5 * day)]]];
    XCTAssertEqualObjects([self sectionsAt:now], (@[@[@"live", @"break"], @[@"future", @"today", @"month"],
                                                   @[@"later", @"year"], @[@"over", @"zulu", @"alpha"]]));
    XCTAssertEqualObjects([self sectionsAt:[now dateByAddingTimeInterval:2 * day]][LWActivitySectionRecent], (@[@"future", @"today"]));
}

/// Equal dates fall back to the name, so the order never depends on the server's.
- (void)testActivityDateAcceptsEveryFormOfTheField {
    NSDate *now = [NSDate dateWithTimeIntervalSince1970:1800000000];
    NSString *text = @"2027-01-14T08:00:00.000Z";
    [self publish:@[[self podcast:@"Text" activity:text], [self podcast:@"Plain" activity:@"2027-01-14T08:00:00Z"],
                    [self podcast:@"Event" activity:@{@"__type": @"Date", @"iso": text}],
                    [self podcast:@"Date" activity:[now dateByAddingTimeInterval:-86400]],
                    [self podcast:@"Null" activity:NSNull.null], [self podcast:@"Broken" activity:@"yesterday"],
                    [self podcast:@"Number" activity:@5]]];
    XCTAssertEqualObjects([self sectionsAt:now], (@[@[], @[@"date", @"event", @"plain", @"text"], @[], @[@"broken", @"null", @"number"]]));
}

/// The server writes null into fields nobody filled in. Whoever asks for a text must never be handed anything else.
- (void)testAFieldWithoutATextReadsAsNone {
    for (id value in @[NSNull.null, @5]) {
        PFObject *object = [self podcast:@"Show" state:@"offline" followers:1];
        for (NSString *field in @[LWChannelFieldName, LWChannelFieldCreator, LWChannelFieldEmail, LWChannelFieldDescription, LWChannelFieldTwitterUsername]) object[field] = value;
        LWChannel *channel = [LWChannel channelWithObject:object];
        XCTAssertNil(channel.name);
        XCTAssertNil(channel.creator);
        XCTAssertNil(channel.email);
        XCTAssertNil(channel.channelDescription);
        XCTAssertNil(channel.twitterUsername);
        XCTAssertNil(channel.twitterURL);
    }
}

/// Sorting the catalog reads the followers of every podcast, so a single null would end the app at each start.
- (void)testAFieldWithoutANumberReadsAsZero {
    for (id value in @[NSNull.null, @"5", @{}]) {
        PFObject *object = [self podcast:@"Show" state:@"offline" followers:1];
        for (NSString *field in @[LWChannelFieldFollowerCount, LWChannelFieldListenerCount, LWChannelFieldIsEnabled]) object[field] = value;
        LWChannel *channel = [LWChannel channelWithObject:object];
        XCTAssertEqual(channel.followerCount, 0);
        XCTAssertEqual(channel.listenerCount, 0);
        XCTAssertFalse(channel.isEnabled);
    }
}

/// The leader has been silent for years while another registration of the same podcast was on air last week.
- (void)testCardIsAsRecentAsItsLatestRegistration {
    NSDate *now = NSDate.date;
    PFObject *leader = [self registration:@"a" name:@"Evening Talk" state:@"offline" followers:20];
    PFObject *other = [self registration:@"b" name:@"Evening Talk Live" state:@"offline" followers:2];
    leader[LWChannelFieldLastActivityAt] = [now dateByAddingTimeInterval:-900 * 86400.0];
    other[LWChannelFieldLastActivityAt] = [now dateByAddingTimeInterval:-7 * 86400.0];
    [self publish:@[leader, other]];
    XCTAssertEqualObjects([self sectionsAt:now], (@[@[], @[@"a"], @[], @[]]));
    XCTAssertEqualObjects([self.catalog podcastWithId:@"a"].lastActivityAt, other[LWChannelFieldLastActivityAt]);
}

/// The server's activity date still names the previous show when the event arrives, and with the fetch after it.
- (void)testBroadcastThatJustEndedLeadsTheRecentSection {
    NSDate *old = [NSDate dateWithTimeIntervalSinceNow:-500 * 86400.0], *recent = [NSDate dateWithTimeIntervalSinceNow:-3600];
    PFObject *(^show)(NSString *) = ^(NSString *state) {
        PFObject *object = [self podcast:@"Show" state:state followers:1];
        object[LWChannelFieldLastActivityAt] = old;
        return object;
    };
    [self publish:@[show(@"live"), [self podcast:@"Other" activity:recent]]];
    [self.catalog startListening];
    [self.catalog.client deliver:@"{\"op\":\"connected\"}"];
    [self.catalog.client deliver:@"{\"op\":\"update\",\"requestId\":1,\"object\":{\"objectId\":\"show\",\"state\":\"offline\"}}"];
    [self answer:@[show(@"offline"), [self podcast:@"Other" activity:recent]] error:nil];
    XCTAssertEqualObjects([self sectionsAt:NSDate.date], (@[@[], @[@"show", @"other"], @[], @[]]));
    [self publish:@[show(@"offline"), [self podcast:@"Other" activity:recent]]];
    XCTAssertEqualObjects([self sectionsAt:NSDate.date][LWActivitySectionRecent], (@[@"show", @"other"]));
}

/// The day in the details of both apps. It names days, never a time.
- (void)testLastActivityNamesTheDayAndHidesOnAir {
    NSLocale *german = [NSLocale localeWithLocaleIdentifier:@"de_DE"];
    NSDate *now = NSDate.date;
    NSDate *yesterday = [NSCalendar.currentCalendar dateByAddingUnit:NSCalendarUnitDay value:-1 toDate:now options:0];
    NSDateComponents *day = NSDateComponents.new;
    day.year = 2024; day.month = 3; day.day = 5; day.hour = 12;
    PFObject *live = [self podcast:@"Live" state:@"live" followers:1];
    live[LWChannelFieldLastActivityAt] = now;
    PFObject *leader = [self registration:@"a" name:@"Evening Talk" state:@"offline" followers:20];
    PFObject *other = [self registration:@"b" name:@"Evening Talk Live" state:@"offline" followers:2];
    leader[LWChannelFieldLastActivityAt] = [NSCalendar.currentCalendar dateFromComponents:day];
    other[LWChannelFieldLastActivityAt] = yesterday;
    [self publish:@[live, leader, other, [self podcast:@"Never" activity:nil], [self podcast:@"Today" activity:now],
                    [self podcast:@"Future" activity:[now dateByAddingTimeInterval:3 * 86400]],
                    [self podcast:@"Old" activity:[NSCalendar.currentCalendar dateFromComponents:day]]]];
    NSString *(^text)(NSString *, NSLocale *) = ^(NSString *identifier, NSLocale *locale) {
        return [[self.catalog podcastWithId:identifier] lastActivityDayWithLocale:locale];
    };
    XCTAssertNil(text(@"live", german));
    XCTAssertNil(text(@"never", german));
    XCTAssertEqualObjects(text(@"today", german), @"Heute");
    XCTAssertEqualObjects(text(@"future", german), @"Heute");
    XCTAssertEqualObjects(text(@"a", german), @"Gestern");
    XCTAssertEqualObjects(text(@"old", german), @"05.03.2024");
    XCTAssertEqualObjects(text(@"old", [NSLocale localeWithLocaleIdentifier:@"fr_FR"]), @"5 mars 2024");
}

/// Only the last section starts collapsed, each choice stands alone, and no store remembers nothing.
- (void)testEachCollapsibleSectionRemembersItsOwnChoice {
    NSString *suite = NSUUID.UUID.UUIDString;
    NSUserDefaults *defaults = [[NSUserDefaults alloc] initWithSuiteName:suite];
    [self addTeardownBlock:^{ [defaults removePersistentDomainForName:suite]; }];
    NSIndexSet *(^stored)(void) = ^{ return [LWActivitySections collapsedSectionsInDefaults:[[NSUserDefaults alloc] initWithSuiteName:suite]]; };
    NSIndexSet *start = [NSIndexSet indexSetWithIndex:LWActivitySectionSilent];
    XCTAssertEqualObjects(stored(), start);
    XCTAssertEqualObjects([LWActivitySections collapsedSectionsInDefaults:nil], start);

    NSIndexSet *collapsed = start;
    for (NSNumber *section in @[@(LWActivitySectionOnAir), @(LWActivitySectionEarlier), @(LWActivitySectionSilent), @(LWActivitySectionOnAir)]) {
        XCTAssertTrue([LWActivitySections canCollapseSection:section.integerValue]);
        NSIndexSet *before = collapsed;
        collapsed = [LWActivitySections sectionsAfterTogglingSection:section.integerValue inCollapsed:before defaults:defaults];
        XCTAssertNotEqual([collapsed containsIndex:section.integerValue], [before containsIndex:section.integerValue]);
        XCTAssertEqualObjects(stored(), collapsed);
    }
    XCTAssertEqualObjects(collapsed, [NSIndexSet indexSetWithIndex:LWActivitySectionEarlier]);

    XCTAssertFalse([LWActivitySections canCollapseSection:LWActivitySectionRecent]);
    XCTAssertEqualObjects([LWActivitySections sectionsAfterTogglingSection:LWActivitySectionRecent inCollapsed:collapsed defaults:defaults], collapsed);
    XCTAssertEqualObjects([LWActivitySections sectionsAfterTogglingSection:LWActivitySectionSilent inCollapsed:start defaults:nil], NSIndexSet.indexSet);
    XCTAssertEqualObjects(stored(), collapsed);
}

/// The first version stored a single choice, which still counts.
- (void)testTheEarlierChoiceForTheLastSectionStillCounts {
    NSString *suite = NSUUID.UUID.UUIDString;
    NSUserDefaults *defaults = [[NSUserDefaults alloc] initWithSuiteName:suite];
    [self addTeardownBlock:^{ [defaults removePersistentDomainForName:suite]; }];
    [defaults setBool:YES forKey:@"LWShowsSilentPodcasts"];
    XCTAssertEqualObjects([LWActivitySections collapsedSectionsInDefaults:defaults], NSIndexSet.indexSet);
}

/// Podcasts without a date come last by activity, equal ones follow their name, and capitals and umlauts sort like the listener reads them.
- (void)testEveryOrderSortsEverySection {
    NSDate *now = [NSDate dateWithTimeIntervalSince1970:1800000000];
    NSMutableArray<PFObject *> *podcasts = NSMutableArray.new;
    NSArray<NSNumber *> *ages = @[@1, @1, @100, @500];
    for (NSInteger section = 0; section < LWActivitySectionCount; section++) {
        NSDictionary<NSString *, NSArray<NSNumber *> *> *entries = @{@"Zulu": @[@0, @9], @"alpha": @[@2, @5], @"Ähre": @[@1, @5], @"bravo": @[@1, @20]};
        for (NSString *name in entries) {
            PFObject *object = [self podcast:[NSString stringWithFormat:@"%@ %ld", name, (long)section]
                                       state:section == LWActivitySectionOnAir ? @"live" : @"offline" followers:entries[name][1].integerValue];
            object[LWChannelFieldLastActivityAt] = [now dateByAddingTimeInterval:-86400.0 * (ages[section].integerValue + entries[name][0].integerValue)];
            [podcasts addObject:object];
        }
    }
    [podcasts addObject:[self podcast:@"Never" state:@"offline" followers:30]];
    [podcasts addObject:[self podcast:@"early" state:@"offline" followers:0]];
    [podcasts addObject:[self podcast:@"First" state:@"live" followers:30]];
    [self publish:podcasts];

    NSDictionary<NSNumber *, NSArray<NSString *> *> *expected = @{
        @(LWActivityOrderLatest): @[@"zulu", @"ähre", @"bravo", @"alpha"],
        @(LWActivityOrderName): @[@"ähre", @"alpha", @"bravo", @"zulu"],
        @(LWActivityOrderFollowers): @[@"bravo", @"zulu", @"ähre", @"alpha"]
    };
    NSDictionary<NSNumber *, NSArray<NSString *> *> *live = @{
        @(LWActivityOrderLatest): @[@"zulu 0", @"ähre 0", @"bravo 0", @"alpha 0", @"first"],
        @(LWActivityOrderName): @[@"ähre 0", @"alpha 0", @"bravo 0", @"first", @"zulu 0"],
        @(LWActivityOrderFollowers): @[@"first", @"bravo 0", @"zulu 0", @"ähre 0", @"alpha 0"]
    };
    NSDictionary<NSNumber *, NSArray<NSString *> *> *silent = @{
        @(LWActivityOrderLatest): @[@"zulu 3", @"ähre 3", @"bravo 3", @"alpha 3", @"early", @"never"],
        @(LWActivityOrderName): @[@"ähre 3", @"alpha 3", @"bravo 3", @"early", @"never", @"zulu 3"],
        @(LWActivityOrderFollowers): @[@"never", @"bravo 3", @"zulu 3", @"ähre 3", @"alpha 3", @"early"]
    };
    NSArray *published = [[self.catalog channelsMatchingSearchTerm:nil favoriteIDs:nil][@(LWChannelSectionOffline)] valueForKey:@"channelId"];
    for (NSNumber *order in expected) {
        NSArray<NSArray<NSString *> *> *sections = [self sectionsAt:now by:order.integerValue];
        XCTAssertEqualObjects(sections[LWActivitySectionOnAir], live[order]);
        for (NSNumber *section in @[@(LWActivitySectionRecent), @(LWActivitySectionEarlier)]) {
            NSMutableArray *names = NSMutableArray.new;
            for (NSString *name in expected[order]) [names addObject:[NSString stringWithFormat:@"%@ %@", name, section]];
            XCTAssertEqualObjects(sections[section.integerValue], names);
        }
        XCTAssertEqualObjects(sections[LWActivitySectionSilent], silent[order]);
    }
    XCTAssertEqualObjects([[self.catalog channelsMatchingSearchTerm:nil favoriteIDs:nil][@(LWChannelSectionOffline)] valueForKey:@"channelId"], published);
}

/// A podcast with two registrations counts the followers of both, as the published order does.
- (void)testCardSortsByTheFollowersOfAllItsRegistrations {
    NSDate *now = NSDate.date, *activity = [now dateByAddingTimeInterval:-86400];
    NSArray<PFObject *> *podcasts = @[[self registration:@"a" name:@"Evening Talk" state:@"offline" followers:20],
                                      [self registration:@"b" name:@"Evening Talk Live" state:@"offline" followers:15],
                                      [self podcast:@"Other" state:@"offline" followers:30]];
    for (PFObject *podcast in podcasts) podcast[LWChannelFieldLastActivityAt] = activity;
    [self publish:podcasts];
    NSArray<NSString *> *recent = [self sectionsAt:now by:LWActivityOrderFollowers][LWActivitySectionRecent];
    XCTAssertEqualObjects(recent, (@[@"a", @"other"]));
    XCTAssertEqualObjects(recent, [[self.catalog channelsMatchingSearchTerm:nil favoriteIDs:nil][@(LWChannelSectionOffline)] valueForKey:@"channelId"]);
}

/// Both apps start with the latest activity and return to it when the stored value means nothing.
- (void)testChosenOrderSurvivesTheNextLaunch {
    NSString *suite = NSUUID.UUID.UUIDString;
    NSUserDefaults *defaults = [[NSUserDefaults alloc] initWithSuiteName:suite];
    [self addTeardownBlock:^{ [defaults removePersistentDomainForName:suite]; }];
    LWActivityOrder (^stored)(void) = ^{ return [LWActivitySections orderInDefaults:[[NSUserDefaults alloc] initWithSuiteName:suite]]; };
    XCTAssertEqual(stored(), LWActivityOrderLatest);
    XCTAssertEqual([LWActivitySections orderInDefaults:nil], LWActivityOrderLatest);
    for (NSNumber *order in @[@(LWActivityOrderFollowers), @(LWActivityOrderName), @(LWActivityOrderLatest)]) {
        [LWActivitySections storeOrder:order.integerValue inDefaults:defaults];
        XCTAssertEqual(stored(), order.integerValue);
    }
    for (id value in @[@(LWActivityOrderCount), @-1, @"followers", @[@1]]) {
        [defaults setObject:value forKey:@"LWCatalogOrder"];
        XCTAssertEqual(stored(), LWActivityOrderLatest);
    }
}

@end
