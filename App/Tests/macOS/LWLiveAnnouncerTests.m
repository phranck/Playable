#import <XCTest/XCTest.h>
#import "LWPrivateInterfaces.h"
#import "LWCatalogNotifications.h"
#import "LWChannel+Convenience.h"
#import "LWLiveAnnouncer.h"
#import "LWLocalAnnouncer.h"
#import "LWPodcastCard.h"
#import "LWUserManager.h"
#import "PFUser+Playable.h"
#import "PlayableMac-Swift.h"

/// The managers' designated setup allocates only local state.
@interface LWChannelManager (AnnouncerFixture)
- (instancetype)initSingleton;
@end
@interface LWUserManager (AnnouncerFixture)
- (instancetype)initSingleton;
@end

/// Publishes podcasts without a server.
@interface LWAnnouncerCatalog : LWChannelManager
@property (nonatomic, copy) NSArray<LWChannel *> *published;
@end
@implementation LWAnnouncerCatalog
- (NSArray<LWChannel *> *)liveChannels { return self.published; }
- (NSError *)lastError { return nil; }
@end

/// A listener that is never saved.
@interface LWAnnouncerListener : PFUser
@property (nonatomic, copy) NSArray<NSString *> *loaded;
@end
@implementation LWAnnouncerListener
@synthesize loaded;
- (NSArray<NSString *> *)channelIds { return self.loaded; }
@end

/// Supplies the listener without reading a stored session.
@interface LWAnnouncerUsers : LWUserManager
@property (nonatomic, strong) LWAnnouncerListener *listener;
@end
@implementation LWAnnouncerUsers
- (PFUser *)currentUser { return self.listener; }
@end

/// Records what would reach the system.
@interface LWAnnouncerCenter : NSObject <LWNotificationRequesting>
@property (nonatomic, strong) NSMutableArray<UNNotificationRequest *> *requests;
@end
@implementation LWAnnouncerCenter
- (instancetype)init {
    self = [super init];
    _requests = NSMutableArray.new;
    return self;
}
- (void)requestAuthorizationWithOptions:(UNAuthorizationOptions)options completionHandler:(void (^)(BOOL, NSError *))completionHandler {
    XCTFail(@"The Mac asks for permission at launch only");
}
- (void)addNotificationRequest:(UNNotificationRequest *)request withCompletionHandler:(void (^)(NSError *))completionHandler {
    [self.requests addObject:request];
}
@end

/// Announcements of the running Mac app beside the pushes of its notification extension.
@interface LWLiveAnnouncerTests : XCTestCase
@property (nonatomic, strong) LWAnnouncerCatalog *catalog;
@property (nonatomic, strong) LWAnnouncerUsers *users;
@property (nonatomic, strong) LWPodcastFavorites *favorites;
@property (nonatomic, strong) LWAnnouncerCenter *center;
@property (nonatomic, strong) NSUserDefaults *defaults;
/// The extension and the app each open the history on their own.
@property (nonatomic, strong) LWSharedAnnouncementHistory *history;
@property (nonatomic, strong) NSMutableArray<NSNumber *> *tones;
@property (nonatomic, strong) LWLiveAnnouncer *announcer;
@end

@implementation LWLiveAnnouncerTests

- (void)setUp {
    [super setUp];
    NSString *suite = NSUUID.UUID.UUIDString;
    self.defaults = [[NSUserDefaults alloc] initWithSuiteName:suite];
    NSUserDefaults *defaults = self.defaults;
    [self addTeardownBlock:^{ [defaults removePersistentDomainForName:suite]; }];
    self.history = [[LWSharedAnnouncementHistory alloc] initWithDefaults:defaults];
    self.catalog = [[LWAnnouncerCatalog alloc] initSingleton];
    self.users = [[LWAnnouncerUsers alloc] initSingleton];
    self.users.listener = [[LWAnnouncerListener alloc] initWithClassName:PFUser.parseClassName];
    self.favorites = [[LWPodcastFavorites alloc] initWithUsers:self.users defaults:nil];
    self.center = LWAnnouncerCenter.new;
    self.tones = NSMutableArray.new;
    LWSharedAnnouncementHistory *history = [[LWSharedAnnouncementHistory alloc] initWithDefaults:defaults];
    self.announcer = [[LWLiveAnnouncer alloc] initWithCatalog:self.catalog userManager:self.users favorites:self.favorites
                                                     defaults:defaults center:self.center
                                                       record:^BOOL(NSArray<NSString *> *registrations, NSString *state) {
        return [history record:registrations state:state];
    }];
    NSMutableArray<NSNumber *> *tones = self.tones;
    self.announcer.playTone = ^(LWAudioScope scope) { [tones addObject:@(scope)]; };
}

// MARK: - Helpers

- (LWChannel *)registration:(NSString *)identifier state:(NSString *)state {
    PFObject *object = [PFObject objectWithClassName:kLWChannelClassName dictionary:@{
        LWChannelFieldName: @"Evening Talk", LWChannelFieldState: state, LWChannelFieldIsEnabled: @YES
    }];
    object.objectId = identifier;
    return [LWChannel channelWithObject:object];
}

/**
 Publishes one podcast with the registrations "first" and "second", led by the first.
 @param followed Registrations the listener has stored.
 @param state State both are in at launch.
 */
- (void)launchFollowing:(NSArray<NSString *> *)followed state:(NSString *)state {
    self.users.listener.loaded = followed;
    [self.favorites reload];
    NSArray *members = @[[self registration:@"first" state:state], [self registration:@"second" state:state]];
    self.catalog.published = @[[[LWPodcastCard alloc] initWithMembers:members identifier:@"first"]];
    [NSNotificationCenter.defaultCenter postNotificationName:LWCatalogDidFinishLoadingNotification object:self.catalog];
}

/// Sends a report as the catalog does and waits for the lookup of the title, which answers on the main queue.
- (void)report:(NSString *)state registration:(NSString *)identifier {
    [NSNotificationCenter.defaultCenter postNotificationName:LWPushNotificationChannelStateUpdated object:self.catalog userInfo:@{
        kUserInfoChannelIdKey: identifier, kUserInfoChannelStateKey: state
    }];
    XCTestExpectation *answered = [self expectationWithDescription:@"Lookup answered"];
    dispatch_async(dispatch_get_main_queue(), ^{ [answered fulfill]; });
    [self waitForExpectations:@[answered] timeout:1];
}

/**
 Builds a push for the start of the first registration.
 @param checked The extension has compared it with the history.
 @param level Passive for a repeat.
 */
- (UNNotificationContent *)pushChecked:(BOOL)checked level:(UNNotificationInterruptionLevel)level {
    UNMutableNotificationContent *content = UNMutableNotificationContent.new;
    NSMutableDictionary *info = [@{kRemoteNotificationPayloadKey: @{kUserInfoChannelIdKey: @"first", kUserInfoChannelStateKey: @"live"}} mutableCopy];
    if (checked) info[LWSharedAnnouncementHistory.checkedKey] = @YES;
    content.userInfo = info;
    content.interruptionLevel = level;
    return content;
}

// MARK: - Reports

- (void)testAFavoriteIsAnnouncedOncePerState {
    [self launchFollowing:@[@"first"] state:@"offline"];
    for (NSString *state in @[@"preshow", @"preshow", @"live", @"live", @"preshow"]) [self report:state registration:@"first"];
    XCTAssertEqualObjects([self.center.requests valueForKey:@"identifier"], (@[@"first.preshow", @"first.live"]));
    XCTAssertEqualObjects(self.tones, (@[@(LWAudioScopeFollowed), @(LWAudioScopeFollowed)]));
    /// The tone is played beside the notification, because macOS ignores a named sound.
    XCTAssertNil(self.center.requests.lastObject.content.sound);
    XCTAssertTrue([self.history record:@[@"first"] state:@"live"]);
}

- (void)testTwoRegistrationsThatStartTogetherAreOneAnnouncement {
    for (NSArray *followed in @[@[@"first"], @[@"second"], @[]]) {
        [self setUp];
        [self launchFollowing:followed state:@"offline"];
        [self report:@"live" registration:@"second"];
        [self report:@"live" registration:@"first"];
        XCTAssertEqual(self.center.requests.count, 1U);
        /// A click plays the registration that went on air.
        NSDictionary *payload = self.center.requests.firstObject.content.userInfo[kRemoteNotificationPayloadKey];
        XCTAssertEqualObjects(payload[kUserInfoChannelIdKey], @"second");
    }
}

- (void)testOtherPodcastsAreQuietAndStayOutOfTheHistory {
    [self launchFollowing:@[] state:@"offline"];
    [self report:@"live" registration:@"first"];
    XCTAssertEqual(self.center.requests.count, 1U);
    XCTAssertEqual(self.tones.count, 0U);
    XCTAssertFalse([self.history record:@[@"first"] state:@"live"]);
}

- (void)testABroadcastRunningAtLaunchStaysSilent {
    [self launchFollowing:@[@"first"] state:@"live"];
    [self report:@"live" registration:@"first"];
    XCTAssertEqual(self.center.requests.count, 0U);
}

- (void)testTheSilentSettingPlaysNoTone {
    [self.defaults setInteger:LWAudioAnnouncementSilent forKey:@"FollowedLiveAnnouncement"];
    [self launchFollowing:@[@"first"] state:@"offline"];
    [self report:@"live" registration:@"first"];
    XCTAssertEqual(self.center.requests.count, 1U);
    XCTAssertEqual(self.tones.count, 0U);
}

// MARK: - Pushes

/// The extension was faster. Its push names one registration, and the report the other one.
- (void)testAReportAfterThePushAnnouncesNothing {
    [self launchFollowing:@[@"first"] state:@"offline"];
    XCTAssertFalse([self.history record:@[@"first"] state:@"live"]);
    [self report:@"live" registration:@"second"];
    XCTAssertEqual(self.center.requests.count, 0U);
    XCTAssertEqual(self.tones.count, 0U);
    /// The push itself is still on its way to the open app and must appear.
    XCTAssertEqual([self.announcer announcementForPush:[self pushChecked:YES level:UNNotificationInterruptionLevelActive]],
                   LWAudioAnnouncementWithSound);
}

- (void)testAPushAfterTheReportIsNotShownAgain {
    [self launchFollowing:@[@"first"] state:@"offline"];
    [self report:@"live" registration:@"first"];
    XCTAssertEqual([self.announcer announcementForPush:[self pushChecked:YES level:UNNotificationInterruptionLevelPassive]],
                   LWAudioAnnouncementNone);
    /// macOS can end the extension before it has looked.
    XCTAssertEqual([self.announcer announcementForPush:[self pushChecked:NO level:UNNotificationInterruptionLevelActive]],
                   LWAudioAnnouncementNone);
}

- (void)testAnUncheckedPushIsShownOnce {
    [self launchFollowing:@[@"first"] state:@"offline"];
    UNNotificationContent *push = [self pushChecked:NO level:UNNotificationInterruptionLevelActive];
    XCTAssertEqual([self.announcer announcementForPush:push], LWAudioAnnouncementWithSound);
    XCTAssertEqual([self.announcer announcementForPush:push], LWAudioAnnouncementNone);
    [self report:@"live" registration:@"first"];
    XCTAssertEqual(self.center.requests.count, 0U);
}

@end
