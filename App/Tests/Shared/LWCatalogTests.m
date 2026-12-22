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
@end

@implementation LWFixtureUser
@synthesize saves, fetches, queuedSaves, saveError;


- (void)saveInBackgroundWithBlock:(PFBooleanResultBlock)block {
    self.saves++;
    if (!self.saveError) self.objectId = @"fixture-guest";
    block(!self.saveError, self.saveError);
}
- (void)fetchInBackgroundWithBlock:(PFObjectResultBlock)block {
    self.fetches++;
    block(self, nil);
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

- (void)testBackendSelection {
#if TARGET_OS_IOS
    XCTAssertTrue(LWBackendSwitch.isStaging);
    XCTAssertEqualObjects(LWStagingFixture.applicationId, @"fixture-staging");
    XCTAssertEqualObjects(LWStagingFixture.clientKey, @"fixture-key");
    XCTAssertEqualObjects(LWStagingFixture.serverUrl, @"https://fixture.invalid/parse");
    XCTAssertNil(LWTwoBackendFixture.applicationId);
#else
    XCTAssertEqualObjects(LWTwoBackendFixture.applicationId, LWBackendSwitch.isStaging ? @"fixture-staging" : @"fixture-second");
#endif
}

@end
