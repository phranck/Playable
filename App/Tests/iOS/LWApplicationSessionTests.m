#import <XCTest/XCTest.h>
#import "LWApplicationSession.h"
#import "LWCatalogViewController.h"
#import "LWLivePlayer.h"
#import "LWUserManager.h"
#import "PFUser+Playable.h"
#import "Playable-Swift.h"

#if DEBUG
/// Construct isolated managers without consulting the configured singletons.
@interface LWChannelManager (SceneFixture)
- (instancetype)initSingleton;
@end
@interface LWUserManager (SceneFixture)
- (instancetype)initSingleton;
@end

/// Count subscription changes without opening a socket or issuing a query.
@interface LWSceneCatalog : LWChannelManager
/// No display needs the catalog before the initial foreground event.
@property (nonatomic) NSUInteger starts;
/// Only the last visible display should cause a stop.
@property (nonatomic) NSUInteger stops;
/// Manual refreshes and first foreground entry both request a snapshot.
@property (nonatomic) NSUInteger refreshes;
@end
@implementation LWSceneCatalog
- (void)startListening { self.starts++; }
- (void)stopListening { self.stops++; }
- (void)refreshWithCompletion:(LWCatalogResultHandler)completion {
    self.refreshes++;
    if (completion) completion(nil);
}
@end

/// Hold the guest response until the test has connected or disconnected its second display.
@interface LWSceneUsers : LWUserManager
/// Each attempt counts once even when both displays are waiting.
@property (nonatomic) NSUInteger attempts;
/// A pending completion is delivered only by the fixture.
@property (nonatomic, copy) LWSessionHandler reply;
/// No recovery is pending until the fixture supplies an error.
@property (nonatomic, strong) NSError *failure;
/// Counts requests to resume a failed guest save.
@property (nonatomic) NSUInteger retries;
@end
@implementation LWSceneUsers
- (PFUser *)currentUser { return nil; }
- (void)prepareSessionWithCompletion:(LWSessionHandler)completion {
    self.attempts++;
    self.reply = completion;
}
- (NSError *)sessionRecoveryError { return self.failure; }
- (void)retrySessionRecovery { self.retries++; }
/// Clear the held callback before simulating a reentrant publication.
- (void)finish {
    LWSessionHandler reply = self.reply;
    self.reply = nil;
    if (reply) reply(self.failure);
}
@end

/// No stream is needed to detect a scene attempting to close the application player.
@interface LWScenePlayer : LWLivePlayer
/// Increases only if a lifecycle transition unexpectedly sends Stop.
@property (nonatomic) NSUInteger stops;
/// Stopped until the test reports a transition.
@property (nonatomic) LWPlayerStatus transport;
/**
 Publishes a transition without a stream.
 @param transport New status of the shared player.
 */
- (void)report:(LWPlayerStatus)transport;
@end
@implementation LWScenePlayer
- (LWPlayerStatus)status { return self.transport; }
- (void)report:(LWPlayerStatus)transport {
    self.transport = transport;
    [NSNotificationCenter.defaultCenter postNotificationName:LWPlaybackDidChangeNotification object:self];
}
- (void)stop { self.stops++; }
@end

/// Simulate the scene delegate calls without a device, backend configuration or audio session.
@interface LWApplicationSessionTests : XCTestCase
/// No singleton or shared defaults store participates in these tests.
@property (nonatomic, strong) LWApplicationSession *app;
/// Records each subscription lifetime.
@property (nonatomic, strong) LWSceneCatalog *catalog;
/// The test controls guest preparation separately from scene visibility.
@property (nonatomic, strong) LWSceneUsers *users;
/// Shared identity for both displays and each phone tab.
@property (nonatomic, strong) LWScenePlayer *player;
/// Each display retains the same identity across foreground transitions.
@property (nonatomic, strong) NSObject *phone;
/// The car can be the first display present.
@property (nonatomic, strong) NSObject *car;
@end

@implementation LWApplicationSessionTests
/// Use a unique defaults domain even when the player only reads its preferences.
- (void)setUp {
    [super setUp];
    self.catalog = [[LWSceneCatalog alloc] initSingleton];
    self.users = [[LWSceneUsers alloc] initSingleton];
    self.phone = NSObject.new;
    self.car = NSObject.new;
    /// Only this fixture owns the suite.
    NSString *suite = NSUUID.UUID.UUIDString;
    /// Never change the simulator user's player preferences.
    NSUserDefaults *defaults = [[NSUserDefaults alloc] initWithSuiteName:suite];
    [self addTeardownBlock:^{ [defaults removePersistentDomainForName:suite]; }];
    self.player = [[LWScenePlayer alloc] initWithCatalog:self.catalog defaults:defaults];
    self.app = [[LWApplicationSession alloc] initWithCatalog:self.catalog userManager:self.users player:self.player defaults:nil];
}

/// Only a changed state is worth a request, and only while nothing else keeps the catalog current.
- (void)testPushRefreshesOnlyAHiddenCatalog {
    NSDictionary *query = @{@"af": @{@"channelId": @"a"}, @"dbs": @2, @"fo": @1, @"rid": @"record", @"sid": @"staging.live.1",
                            @"zid": @"_defaultZone", @"zoid": @"_defaultOwner"};
    NSDictionary *live = @{@"aps": @{@"content-available": @1}, @"ck": @{@"ce": @2, @"cid": @"iCloud.test", @"nid": @"1", @"qry": query}};
    __block UIBackgroundFetchResult ignored = UIBackgroundFetchResultFailed;
    for (NSDictionary *push in @[@{}, @{@"aps": @{@"content-available": @1}}]) {
        ignored = UIBackgroundFetchResultFailed;
        [self.app receivePush:push completion:^(UIBackgroundFetchResult result) { ignored = result; }];
        XCTAssertEqual(ignored, UIBackgroundFetchResultNoData);
    }
    XCTAssertEqual(self.catalog.refreshes, 0U);
    XCTestExpectation *answer = [self expectationWithDescription:@"answer"];
    [self.app receivePush:live completion:^(UIBackgroundFetchResult result) {
        XCTAssertEqual(result, UIBackgroundFetchResultNewData);
        [answer fulfill];
    }];
    XCTAssertEqual(self.catalog.refreshes, 1U);
    [self waitForExpectations:@[answer] timeout:5];
    [self.app setVisible:YES forDisplay:self.phone];
    [self.app receivePush:live completion:^(UIBackgroundFetchResult result) { ignored = result; }];
    XCTAssertEqual(ignored, UIBackgroundFetchResultNoData);
    XCTAssertEqual(self.catalog.refreshes, 1U);
}

/// The silent push asks only for the number and is always answered, also when the server stays silent.
- (void)testSilentPushOnlyCounts {
    NSMutableArray<void (^)(NSNumber *)> *requests = NSMutableArray.new;
    NSMutableArray<NSNumber *> *shown = NSMutableArray.new, *results = NSMutableArray.new;
    LWBroadcastBadge *badge = [[LWBroadcastBadge alloc] initWithCatalog:self.catalog shared:nil load:^(void (^completion)(NSNumber *)) {
        [requests addObject:completion];
    } show:^(NSInteger number) { [shown addObject:@(number)]; }];
    [self.app setValue:badge forKey:@"badge"];
    NSDictionary *query = @{@"dbs": @2, @"fo": @1, @"rid": @"record", @"sid": @"staging.count.1", @"zid": @"_defaultZone", @"zoid": @"_defaultOwner"};
    NSDictionary *push = @{@"aps": @{@"content-available": @1}, @"ck": @{@"ce": @2, @"cid": @"iCloud.test", @"nid": @"1", @"qry": query}};
    void (^receive)(void) = ^{ [self.app receivePush:push completion:^(UIBackgroundFetchResult result) { [results addObject:@(result)]; }]; };
    receive();
    requests.lastObject(@2);
    receive();
    requests.lastObject(nil);
    XCTAssertEqualObjects(results, (@[@(UIBackgroundFetchResultNewData), @(UIBackgroundFetchResultFailed)]));
    XCTAssertEqualObjects(shown, @[@2]);
    [self.app setVisible:YES forDisplay:self.phone];
    receive();
    XCTAssertEqual(results.count, 3U);
    XCTAssertEqual(requests.count, 2U);
    XCTAssertEqual(self.catalog.refreshes, 0U);
    [self.app setVisible:NO forDisplay:self.phone];
    receive();
    NSPredicate *answered = [NSPredicate predicateWithBlock:^BOOL(id object, NSDictionary *bindings) { return results.count == 4; }];
    [self waitForExpectations:@[[self expectationForPredicate:answered evaluatedWithObject:self handler:nil]] timeout:25];
    XCTAssertEqualObjects(results.lastObject, @(UIBackgroundFetchResultFailed));
    requests.lastObject(@1);
    XCTAssertEqual(results.count, 4U);
}

/// CarPlay can prepare a guest before the phone connects. Both displays share that one attempt.
- (void)testCarFirstKeepsPreparationWhenPhoneTakesOver {
    [self.app setVisible:YES forDisplay:self.car];
    [self.app setVisible:YES forDisplay:self.car];
    [self.app setVisible:YES forDisplay:self.phone];
    [self.app setVisible:NO forDisplay:self.car];
    XCTAssertEqual(self.users.attempts, 1U);
    XCTAssertEqual(self.catalog.stops, 0U);
    [self.users finish];
    XCTAssertEqual(self.catalog.starts, 1U);
    XCTAssertEqual(self.catalog.refreshes, 1U);
    XCTAssertEqual(self.player.stops, 0U);
    XCTAssertEqual(self.app.player, self.player);
}

/// A screen lock leaves the car subscribed. The last display alone closes the catalog.
- (void)testPhoneFirstSharesSubscriptionAndSurvivesLock {
    [self.app setVisible:YES forDisplay:self.phone];
    [self.users finish];
    [self.app setVisible:YES forDisplay:self.car];
    [self.app setVisible:NO forDisplay:self.phone];
    [self.app setVisible:NO forDisplay:self.phone];
    XCTAssertEqual(self.users.attempts, 1U);
    XCTAssertEqual(self.catalog.refreshes, 1U);
    XCTAssertEqual(self.catalog.stops, 0U);
    [self.app setVisible:NO forDisplay:self.car];
    [self.app setVisible:NO forDisplay:self.car];
    [self.app refreshCatalog];
    XCTAssertEqual(self.catalog.stops, 1U);
    XCTAssertEqual(self.catalog.refreshes, 1U);
    [self.app setVisible:YES forDisplay:self.phone];
    [self.users finish];
    XCTAssertEqual(self.catalog.refreshes, 2U);
    XCTAssertEqual(self.player.stops, 0U);
}

/// The system player on a locked phone needs current listeners and favorites, but only while something plays.
- (void)testLockedPhoneListensOnlyDuringPlayback {
    [self.app setVisible:YES forDisplay:self.phone];
    [self.users finish];
    [self.player report:LWPlayerStatusPlaying];
    [self.app setVisible:NO forDisplay:self.phone];
    [self.player report:LWPlayerStatusWaiting];
    [self.player report:LWPlayerStatusPlaying];
    XCTAssertEqual(self.catalog.stops, 0U);
    XCTAssertEqual(self.catalog.starts, 1U);
    [self.player report:LWPlayerStatusPaused];
    [self.player report:LWPlayerStatusPaused];
    XCTAssertEqual(self.catalog.stops, 1U);
    [self.player report:LWPlayerStatusWaiting];
    [self.player report:LWPlayerStatusPlaying];
    XCTAssertEqual(self.catalog.starts, 2U);
    [self.player report:LWPlayerStatusUndefined];
    XCTAssertEqual(self.catalog.stops, 2U);
    XCTAssertEqual(self.catalog.refreshes, 1U);
}

/// Playback of an app that never prepared its session opens no subscription.
- (void)testPlaybackAloneNeverStartsListening {
    [self.player report:LWPlayerStatusPlaying];
    [self.player report:LWPlayerStatusPaused];
    [self.player report:LWPlayerStatusPlaying];
    XCTAssertEqual(self.catalog.starts, 0U);
}

/// Neither a delayed guest response nor recovery can reopen a hidden catalog.
- (void)testLatePreparationAndRecoveryWaitForVisibleDisplay {
    [self.app setVisible:YES forDisplay:self.phone];
    [self.app setVisible:NO forDisplay:self.phone];
    [self.users finish];
    [NSNotificationCenter.defaultCenter postNotificationName:LWUserSessionRecoveredNotification object:nil];
    XCTAssertEqual(self.catalog.starts, 0U);
    self.users.failure = [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorNotConnectedToInternet userInfo:nil];
    [self.app setVisible:YES forDisplay:self.car];
    XCTAssertEqual(self.users.retries, 1U);
    XCTAssertEqual(self.catalog.refreshes, 0U);
    self.users.failure = nil;
    [NSNotificationCenter.defaultCenter postNotificationName:LWUserSessionRecoveredNotification object:nil];
    XCTAssertEqual(self.catalog.refreshes, 1U);
    XCTAssertEqual(self.player.stops, 0U);
}

/// An account outlives every presentation, but an unconfigured app never reads a Parse user.
- (void)testPhoneAccountSurvivesSceneReplacementAndStaysOfflineWithoutBackend {
    /// No presenter retains this session between accesses.
    __weak LWAccountSession *account = nil;
    @autoreleasepool { account = self.app.accountSession; }
    XCTAssertNotNil(account);
    XCTAssertEqual(account, self.app.accountSession);
    /// A missing player represents an app that rejected its backend configuration.
    LWApplicationSession *offline = [[LWApplicationSession alloc] initWithCatalog:self.catalog userManager:self.users player:nil defaults:nil];
    XCTAssertNil(offline.accountSession);
    XCTAssertEqual(self.users.attempts, 0U);
}

/// Every newly attached phone navigation stack uses the application's existing favorites.
- (void)testPhoneTabsReuseCarFavorites {
    /// A detached phone uses no layout preferences or network actions.
    LWCatalogViewController *phone = [[LWCatalogViewController alloc] initWithCatalog:self.catalog userManager:self.users
                                                                           defaults:nil refresh:^{ XCTFail(@"Unexpected refresh"); }];
    /// The catalog already has the car's player and pending changes before creating any tabs.
    UITabBarController *tabs = [phone catalogTabsWithPlayer:self.app.player favorites:self.app.favorites account:self.app.accountSession];
    XCTAssertGreaterThan(tabs.viewControllers.count, 0U);
    XCTAssertEqual(self.player.favorites, self.app.favorites);
    for (UINavigationController *stack in tabs.viewControllers) {
        /// No tab should create an independent save queue.
        LWCatalogViewController *root = (LWCatalogViewController *)stack.viewControllers.firstObject;
        XCTAssertEqual(root.favorites, self.app.favorites);
    }
    XCTAssertEqual(self.users.attempts, 0U);
}
@end
#endif
