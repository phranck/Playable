#import <XCTest/XCTest.h>
#import "LWAudioSettingsPreferences.h"
#import "LWChannel+Convenience.h"
#import "LWChannelManager.h"
#import "LWLinkRouter.h"
#import "LWLiveAnnouncementPolicy.h"
#import "LWLocalAnnouncer.h"
#import "LWNotificationResponder.h"
#import "LWPodcastCard.h"
#import "LWUserManager.h"
#import "PFUser+Playable.h"

/// The managers' designated setup allocates only local state.
@interface LWChannelManager (AnnouncementFixture)
- (instancetype)initSingleton;
@end
@interface LWUserManager (AnnouncementFixture)
- (instancetype)initSingleton;
@end

/// Detached fixtures implemented in `LWLivePlayerTests.m`.
@interface LWLocalBroadcast : LWChannel
@property (nonatomic) BOOL offline;
+ (instancetype)broadcast;
@end
@interface LWPlaybackCatalog : LWChannelManager
@property (nonatomic, copy) NSArray<LWChannel *> *published;
- (void)publish;
@end

/// A listener without a server ID, so that no choice is ever sent.
@interface LWAnnouncementListener : PFUser
/// Subscriptions as if loaded from the server.
@property (nonatomic, copy) NSArray<NSString *> *loaded;
@end
@implementation LWAnnouncementListener
@synthesize loaded;
- (NSArray<NSString *> *)channelIds { return self.loaded; }
@end

/// Supplies the listener without reading a stored session.
@interface LWAnnouncementUsers : LWUserManager
@property (nonatomic, strong) LWAnnouncementListener *listener;
@end
@implementation LWAnnouncementUsers
- (PFUser *)currentUser { return self.listener; }
@end

/// Records what would reach the system.
@interface LWRecordingCenter : NSObject <LWNotificationRequesting>
@property (nonatomic, strong) NSMutableArray<NSNumber *> *permissions;
@property (nonatomic, strong) NSMutableArray<UNNotificationRequest *> *requests;
@end
@implementation LWRecordingCenter
- (instancetype)init {
    self = [super init];
    _permissions = NSMutableArray.new;
    _requests = NSMutableArray.new;
    return self;
}
- (void)requestAuthorizationWithOptions:(UNAuthorizationOptions)options completionHandler:(void (^)(BOOL, NSError *))completionHandler {
    [self.permissions addObject:@(options)];
    completionHandler(YES, nil);
}
- (void)addNotificationRequest:(UNNotificationRequest *)request withCompletionHandler:(void (^)(NSError *))completionHandler {
    [self.requests addObject:request];
}
@end

/// Stands in for `UNNotification`, which only the system can create.
@interface LWDeliveredNotification : NSObject
@property (nonatomic, strong) UNNotificationRequest *request;
@property (nonatomic, strong) NSDate *date;
@end
@implementation LWDeliveredNotification
@end

/// Stands in for `UNNotificationResponse` in the same way.
@interface LWNotificationChoice : NSObject
@property (nonatomic, copy) NSString *actionIdentifier;
@property (nonatomic, strong) LWDeliveredNotification *notification;
@end
@implementation LWNotificationChoice
@end

/// Counts what is opened without a catalog or window.
@interface LWRecordingRouter : LWLinkRouter
@property (nonatomic, strong) NSMutableArray<NSDictionary *> *opened;
@end
@implementation LWRecordingRouter
- (BOOL)openNotificationUserInfo:(NSDictionary *)userInfo {
    [self.opened addObject:userInfo];
    return YES;
}
@end

@interface LWAnnouncementTests : XCTestCase
@property (nonatomic, strong) LWLocalBroadcast *show;
@property (nonatomic, strong) LWLocalBroadcast *running;
@property (nonatomic, strong) LWPlaybackCatalog *catalog;
@property (nonatomic, strong) LWAnnouncementUsers *users;
@property (nonatomic, strong) LWPodcastFavorites *favorites;
@property (nonatomic, strong) LWRecordingCenter *center;
@property (nonatomic, strong) LWLocalAnnouncer *announcer;
@end

@implementation LWAnnouncementTests

- (void)setUp {
    [super setUp];
    NSString *suite = NSUUID.UUID.UUIDString;
    NSUserDefaults *defaults = [[NSUserDefaults alloc] initWithSuiteName:suite];
    [self addTeardownBlock:^{ [defaults removePersistentDomainForName:suite]; }];
    self.show = LWLocalBroadcast.broadcast;
    /// Stays offline in the catalog, so every announced state must come from the report.
    self.show.offline = YES;
    self.running = LWLocalBroadcast.broadcast;
    self.catalog = [[LWPlaybackCatalog alloc] initSingleton];
    self.users = [[LWAnnouncementUsers alloc] initSingleton];
    self.users.listener = [[LWAnnouncementListener alloc] initWithClassName:PFUser.parseClassName];
    self.favorites = [[LWPodcastFavorites alloc] initWithUsers:self.users defaults:nil];
    self.center = LWRecordingCenter.new;
    LWAudioSettingsPreferences *preferences = [[LWAudioSettingsPreferences alloc] initWithDefaults:defaults preview:nil];
    self.announcer = [[LWLocalAnnouncer alloc] initWithCatalog:self.catalog userManager:self.users favorites:self.favorites
                                                        policy:[[LWLiveAnnouncementPolicy alloc] initWithPreferences:preferences]
                                                        center:self.center];
}

/// Publish the state at launch. The running podcast is live in it.
- (void)loadCatalog {
    self.catalog.published = @[self.show, self.running];
    [self.catalog publish];
}

/**
 Sends a report as the catalog does and waits for the title lookup, which answers on the main queue.
 @param state New state.
 @param channel Podcast concerned.
 */
- (void)report:(LWChannelState)state channel:(LWChannel *)channel {
    [NSNotificationCenter.defaultCenter postNotificationName:LWPushNotificationChannelStateUpdated object:self.catalog userInfo:@{
        kUserInfoChannelIdKey: channel.channelId, kUserInfoChannelStateKey: [LWChannel stateStringForChannelState:state]
    }];
    [self finishLookups];
}

/// The main queue is serial, so an earlier lookup has answered when this returns.
- (void)finishLookups {
    XCTestExpectation *answered = [self expectationWithDescription:@"Lookups answered"];
    dispatch_async(dispatch_get_main_queue(), ^{ [answered fulfill]; });
    [self waitForExpectations:@[answered] timeout:1];
}

/**
 Builds a selected or dismissed notification.
 @param action Identifier of the listener's action.
 @param date Delivery date.
 @param sound Sound of the content, if any.
 */
- (LWNotificationChoice *)choice:(NSString *)action date:(NSDate *)date sound:(UNNotificationSound *)sound {
    UNMutableNotificationContent *content = UNMutableNotificationContent.new;
    content.userInfo = @{kRemoteNotificationPayloadKey: @{kUserInfoChannelIdKey: self.show.channelId}};
    content.sound = sound;
    LWNotificationChoice *choice = LWNotificationChoice.new;
    choice.actionIdentifier = action;
    choice.notification = LWDeliveredNotification.new;
    choice.notification.request = [UNNotificationRequest requestWithIdentifier:@"live" content:content trigger:nil];
    choice.notification.date = date;
    return choice;
}

- (LWRecordingRouter *)router {
    LWRecordingRouter *router = [[LWRecordingRouter alloc] initWithCatalog:self.catalog player:nil presenter:(id)self refresh:^{}];
    router.opened = NSMutableArray.new;
    return router;
}

- (void)testOnlyTheFirstAddedFavoriteAsksForPermission {
    self.users.listener.loaded = @[self.running.channelId];
    [self.favorites reload];
    [self.favorites toggleChannel:self.running];
    XCTAssertFalse([self.favorites.channelIDs containsObject:self.running.channelId]);
    XCTAssertEqual(self.center.permissions.count, 0U);
    [self.favorites toggleChannel:self.show];
    [self.favorites toggleChannel:self.running];
    [self.favorites reload];
    XCTAssertEqualObjects(self.center.permissions, @[@(UNAuthorizationOptionAlert | UNAuthorizationOptionSound | UNAuthorizationOptionBadge)]);
}

- (void)testUnfollowedPodcastIsAnnouncedOncePerState {
    [self.favorites reload];
    [self loadCatalog];
    for (NSNumber *state in @[@(LWChannelStatePreshow), @(LWChannelStatePreshow), @(LWChannelStateLive), @(LWChannelStateBreak), @(LWChannelStateLive)]) {
        [self report:state.integerValue channel:self.show];
    }
    XCTAssertEqual(self.center.requests.count, 2U);
    XCTAssertNotEqualObjects(self.center.requests.firstObject.identifier, self.center.requests.lastObject.identifier);
    XCTAssertTrue([self.center.requests.lastObject.content.body containsString:self.show.channelId]);
    XCTAssertNil(self.center.requests.lastObject.content.sound);
    /// The next broadcast replaces the notification of this one.
    [self report:LWChannelStateOffline channel:self.show];
    [self report:LWChannelStateLive channel:self.show];
    XCTAssertEqual(self.center.requests.count, 3U);
    XCTAssertEqualObjects(self.center.requests[1].identifier, self.center.requests[2].identifier);
}

- (void)testFollowedPodcastIsLeftToItsPush {
    self.users.listener.loaded = @[self.show.channelId];
    [self.favorites reload];
    [self loadCatalog];
    [self report:LWChannelStatePreshow channel:self.show];
    [self report:LWChannelStateLive channel:self.show];
    XCTAssertEqual(self.center.requests.count, 0U);
}

/// No push arrives for a registration that is not stored, although the listener follows its podcast.
- (void)testFollowedPodcastIsAnnouncedOnceThroughAnotherRegistration {
    self.running.offline = YES;
    LWPodcastCard *card = [[LWPodcastCard alloc] initWithMembers:@[self.show, self.running] identifier:self.show.channelId];
    self.users.listener.loaded = @[self.show.channelId];
    [self.favorites reload];
    self.catalog.published = @[card];
    [self.catalog publish];
    [self report:LWChannelStateLive channel:self.running];
    XCTAssertEqual(self.center.requests.count, 1U);
    /// Favorites sound by default and other podcasts do not.
    XCTAssertNotNil(self.center.requests.firstObject.content.sound);
    XCTAssertTrue([self.center.requests.firstObject.content.body containsString:card.channelId]);
    [self report:LWChannelStateLive channel:self.running];
    [self report:LWChannelStateLive channel:self.show];
    XCTAssertEqual(self.center.requests.count, 1U);
    /// One registration ends while the other stays on air, so the broadcast is still the same.
    [self report:LWChannelStateOffline channel:self.show];
    [self report:LWChannelStateLive channel:self.running];
    XCTAssertEqual(self.center.requests.count, 1U);
}

/// Two registrations that nobody follows can go live together and are still one podcast.
- (void)testUnfollowedPodcastWithTwoRegistrationsIsAnnouncedOnce {
    self.running.offline = YES;
    [self.favorites reload];
    self.catalog.published = @[[[LWPodcastCard alloc] initWithMembers:@[self.show, self.running] identifier:self.show.channelId]];
    [self.catalog publish];
    [self report:LWChannelStateLive channel:self.running];
    [self report:LWChannelStateLive channel:self.show];
    XCTAssertEqual(self.center.requests.count, 1U);
    XCTAssertNil(self.center.requests.firstObject.content.sound);
}

- (void)testBroadcastRunningAtLaunchStaysSilent {
    [self.favorites reload];
    /// LiveQuery can report a running podcast before the first load.
    [self report:LWChannelStateLive channel:self.running];
    [self loadCatalog];
    [self report:LWChannelStateBreak channel:self.running];
    [self report:LWChannelStateLive channel:self.running];
    XCTAssertEqual(self.center.requests.count, 0U);
    [self report:LWChannelStateOffline channel:self.running];
    [self report:LWChannelStateLive channel:self.running];
    XCTAssertEqual(self.center.requests.count, 1U);
}

/// Returning from the background must not report what happened meanwhile.
- (void)testReturningAnnouncesOnlyWhatHappensNext {
    [self.favorites reload];
    [self loadCatalog];
    [self.announcer awaitCatalog];
    /// The running podcast ended and the other one went live while the app was hidden.
    self.show.offline = NO;
    self.running.offline = YES;
    [self report:LWChannelStateLive channel:self.show];
    [self loadCatalog];
    [self report:LWChannelStateLive channel:self.show];
    XCTAssertEqual(self.center.requests.count, 0U);
    [self report:LWChannelStateLive channel:self.running];
    XCTAssertEqual(self.center.requests.count, 1U);
}

/// Playback keeps the catalog connected behind a locked screen, where nothing is announced.
- (void)testHiddenAppAnnouncesNothing {
    [self.favorites reload];
    [self loadCatalog];
    [self.announcer suspend];
    [self loadCatalog];
    [self report:LWChannelStateLive channel:self.show];
    XCTAssertEqual(self.center.requests.count, 0U);
}

/// An empty selection is no answer while nobody is signed in.
- (void)testReportsWaitForAKnownListener {
    LWAnnouncementListener *listener = self.users.listener;
    [self.favorites reload];
    [self loadCatalog];
    self.users.listener = nil;
    [self.favorites reload];
    [self report:LWChannelStateLive channel:self.show];
    XCTAssertEqual(self.center.requests.count, 0U);
    self.users.listener = listener;
    [self.favorites reload];
    [self finishLookups];
    XCTAssertEqual(self.center.requests.count, 1U);
}

- (void)testForegroundPresentationFollowsTheContent {
    LWNotificationResponder *responder = LWNotificationResponder.new;
    UNNotificationPresentationOptions silent = UNNotificationPresentationOptionBanner | UNNotificationPresentationOptionList;
    for (UNNotificationSound *sound in @[NSNull.null, UNNotificationSound.defaultSound]) {
        BOOL audible = [sound isKindOfClass:UNNotificationSound.class];
        LWNotificationChoice *choice = [self choice:UNNotificationDefaultActionIdentifier date:NSDate.date sound:audible ? sound : nil];
        __block UNNotificationPresentationOptions shown = UNNotificationPresentationOptionNone;
        [responder userNotificationCenter:(id)self.center willPresentNotification:(id)choice.notification
                    withCompletionHandler:^(UNNotificationPresentationOptions options) { shown = options; }];
        XCTAssertEqual(shown, audible ? silent | UNNotificationPresentationOptionSound : silent);
    }
}

/**
 Delivers a broadcast push to the open app.
 @param state New state named by the backend.
 @param responder Decides through the announcer.
 @returns How the system would show it.
 */
- (UNNotificationPresentationOptions)push:(LWChannelState)state responder:(LWNotificationResponder *)responder {
    LWNotificationChoice *choice = [self choice:UNNotificationDefaultActionIdentifier date:NSDate.date sound:UNNotificationSound.defaultSound];
    UNMutableNotificationContent *content = choice.notification.request.content.mutableCopy;
    content.userInfo = @{kRemoteNotificationPayloadKey: @{
        kUserInfoChannelIdKey: self.show.channelId, kUserInfoChannelStateKey: [LWChannel stateStringForChannelState:state]
    }};
    choice.notification.request = [UNNotificationRequest requestWithIdentifier:@"push" content:content trigger:nil];
    __block UNNotificationPresentationOptions shown = UNNotificationPresentationOptionNone;
    [responder userNotificationCenter:(id)self.center willPresentNotification:(id)choice.notification
                withCompletionHandler:^(UNNotificationPresentationOptions options) { shown = options; }];
    return shown;
}

/// The catalog and the backend report the same broadcast, in either order and repeatedly.
- (void)testPushInTheOpenAppIsShownOncePerState {
    self.users.listener.loaded = @[self.show.channelId];
    [self.favorites reload];
    [self loadCatalog];
    LWNotificationResponder *responder = LWNotificationResponder.new;
    responder.announcer = self.announcer;
    UNNotificationPresentationOptions audible = UNNotificationPresentationOptionBanner | UNNotificationPresentationOptionList
        | UNNotificationPresentationOptionSound;
    [self report:LWChannelStatePreshow channel:self.show];
    XCTAssertEqual([self push:LWChannelStatePreshow responder:responder], audible);
    XCTAssertEqual([self push:LWChannelStatePreshow responder:responder], UNNotificationPresentationOptionNone);
    XCTAssertEqual([self push:LWChannelStateLive responder:responder], audible);
    [self report:LWChannelStateLive channel:self.show];
    XCTAssertEqual([self push:LWChannelStateLive responder:responder], UNNotificationPresentationOptionNone);
    XCTAssertEqual(self.center.requests.count, 0U);
    [self report:LWChannelStateOffline channel:self.show];
    XCTAssertEqual([self push:LWChannelStateLive responder:responder], audible);
}

/// Permission can be granted long after launch, and the registration must not wait for the next one.
- (void)testAnsweredPermissionIsReported {
    XCTestExpectation *answered = [self expectationWithDescription:@"Answer reported"];
    self.announcer.didAnswerPermission = ^{ [answered fulfill]; };
    [self.favorites reload];
    [self.favorites toggleChannel:self.show];
    [self waitForExpectations:@[answered] timeout:1];
}

/// Both callbacks of a cold launch can deliver the same response, in either order.
- (void)testSelectionOpensOnceAndWaitsForAWindow {
    LWNotificationResponder *responder = LWNotificationResponder.new;
    LWRecordingRouter *router = self.router;
    __block NSUInteger completions = 0;
    void (^deliver)(LWNotificationChoice *) = ^(LWNotificationChoice *choice) {
        [responder userNotificationCenter:(id)self.center didReceiveNotificationResponse:(id)choice withCompletionHandler:^{ completions++; }];
    };
    NSDate *date = NSDate.date;
    deliver([self choice:UNNotificationDefaultActionIdentifier date:date sound:nil]);
    XCTAssertEqual(router.opened.count, 0U);
    responder.links = router;
    [responder openResponse:(id)[self choice:UNNotificationDefaultActionIdentifier date:date sound:nil]];
    responder.links = router;
    XCTAssertEqualObjects(router.opened, @[@{kRemoteNotificationPayloadKey: @{kUserInfoChannelIdKey: self.show.channelId}}]);
    [responder openResponse:(id)[self choice:UNNotificationDefaultActionIdentifier date:[date dateByAddingTimeInterval:1] sound:nil]];
    deliver([self choice:UNNotificationDefaultActionIdentifier date:[date dateByAddingTimeInterval:1] sound:nil]);
    XCTAssertEqual(router.opened.count, 2U);
    deliver([self choice:UNNotificationDismissActionIdentifier date:[date dateByAddingTimeInterval:2] sound:nil]);
    XCTAssertEqual(router.opened.count, 2U);
    XCTAssertEqual(completions, 3U);
}
@end
