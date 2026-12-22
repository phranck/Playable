#import <XCTest/XCTest.h>
#import "LWBackendSwitch.h"
#import "LWChannel.h"
#import "LWChannelManager.h"
#import "LWLiveQueryClient.h"
#import "LWUserManager.h"
#import "PFUser+Podlive.h"
#import "Macros.h"

@interface LWChannelManager (CatalogTesting)
- (instancetype)initSingleton;
@end

@interface LWUserManager (CatalogTesting)
- (instancetype)initSingleton;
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
@property (nonatomic, strong) NSError *saveError;
/// Simulates an unavailable subscription refresh for a guest with a server ID. Defaults to `nil`.
@property (nonatomic, strong) NSError *fetchError;
@end

@implementation LWFixtureUser
@synthesize saves, fetches, queuedSaves, saveError, fetchError;


- (void)saveInBackgroundWithBlock:(PFBooleanResultBlock)block {
    self.saves++;
    if (!self.saveError) self.objectId = @"fixture-guest";
    block(!self.saveError, self.saveError);
}
- (void)fetchInBackgroundWithBlock:(PFObjectResultBlock)block {
    self.fetches++;
    block(self.fetchError ? nil : self, self.fetchError);
}
- (BFTask<NSNumber *> *)saveEventually {
    self.queuedSaves++;
    return [BFTask taskWithResult:@YES];
}
@end

@interface LWFixtureSession : LWUserManager
@property (nonatomic, strong) LWFixtureUser *guest;
@property (nonatomic) NSInteger resets;
@end

@implementation LWFixtureSession
- (PFUser *)currentUser { return self.guest; }
- (void)resetAutomaticUser:(LWSessionHandler)completion {
    self.resets++;
    completion(nil);
}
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
@end

@implementation LWFixtureCatalog
- (LWUserManager *)userManager { return self.session; }
- (LWLiveQueryClient *)liveClient { return self.client; }
- (void)fetchChannels:(PFQueryArrayResultBlock)completion {
    self.requests++;
    self.reply = completion;
}
@end

/// Exercise iPhone backend selection with local dictionaries on both platforms.
@interface LWBackendSwitch (CatalogTesting)
+ (nullable NSDictionary *)previewBackendForConfiguration:(nullable NSDictionary *)configuration
                                         bundleIdentifier:(nullable NSString *)bundleIdentifier;
@end

/// A bundle with staging alone, and a Mac bundle with a second entry.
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
    let bundle = @"work.layered.playable-ios";
    /// The fixture starts with an unrelated server and contains only synthetic credentials.
    NSMutableDictionary *entry = [LWStagingFixture.backends.firstObject mutableCopy];
    /// Mutating the single entry exercises each invalid field in isolation.
    let configuration = @{ @"Backends": @[ entry ] };
    XCTAssertNil([LWBackendSwitch previewBackendForConfiguration:configuration bundleIdentifier:bundle]);
    entry[@"ParseServerUrl"] = @"https://parse-server.podlive.eu/parse";
    XCTAssertEqualObjects([LWBackendSwitch previewBackendForConfiguration:configuration bundleIdentifier:bundle], entry);
    XCTAssertNil([LWBackendSwitch previewBackendForConfiguration:configuration bundleIdentifier:@"work.layered.playable-ios.staging"]);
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

/// Staging requires the exact Debug preview identity and a single matching entry.
- (void)testStagingBackendRequiresSeparateDebugBundle {
    /// A suffix alone must never authorize a different app.
    let bundle = @"work.layered.playable-ios.staging";
    /// Only the URL matches the real service. The fixture never opens a connection.
    NSMutableDictionary *entry = [LWStagingFixture.backends.firstObject mutableCopy];
    entry[@"ParseServerUrl"] = @"https://parse-server-staging.podlive.eu/parse";
    /// A single entry lets the test vary the bundle independently of the server.
    let configuration = @{ @"Backends": @[ entry ] };
#if DEBUG
    XCTAssertEqualObjects([LWBackendSwitch previewBackendForConfiguration:configuration bundleIdentifier:bundle], entry);
#else
    XCTAssertNil([LWBackendSwitch previewBackendForConfiguration:configuration bundleIdentifier:bundle]);
#endif
    XCTAssertNil([LWBackendSwitch previewBackendForConfiguration:configuration bundleIdentifier:@"work.layered.playable-ios"]);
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
#if TARGET_OS_IOS
    XCTAssertFalse(LWBackendSwitch.isStaging);
    XCTAssertNil(LWStagingFixture.applicationId);
    XCTAssertNil(LWTwoBackendFixture.applicationId);
#else
    XCTAssertEqualObjects(LWTwoBackendFixture.applicationId, LWBackendSwitch.isStaging ? @"fixture-staging" : @"fixture-second");
#endif
}

@end
