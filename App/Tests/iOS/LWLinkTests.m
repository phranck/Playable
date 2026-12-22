#import <XCTest/XCTest.h>
#import "LWLinkRouter.h"
#import "LWLiveAnnouncementPolicy.h"
#import "LWShareLink.h"
#import "LWLivePlayer.h"
#import "LWAudioStream.h"
#import "LWChannelManager.h"
#import "LWCatalogViewController.h"
#import "LWPodcastDetailsViewController.h"
#import "LWPodcastCard.h"

/// The manager's designated setup allocates only local collections.
@interface LWChannelManager (LinkFixture)
- (instancetype)initSingleton;
@end

/// Detached fixtures implemented in `LWLivePlayerTests.m`.
@interface LWLocalBroadcast : LWChannel
@property (nonatomic, copy) NSString *identifier;
@property (nonatomic) BOOL offline;
+ (instancetype)broadcast;
@end
@interface LWPlaybackCatalog : LWChannelManager
@property (nonatomic, copy) NSArray<LWChannel *> *published;
- (void)publish;
@end
@interface LWOfflineStream : LWAudioStream
@property (nonatomic) BOOL closed;
- (void)startAudio;
@end
@interface LWOfflinePlayer : LWLivePlayer
@property (nonatomic, strong) NSMutableArray<LWOfflineStream *> *attempts;
@property (nonatomic, readonly) LWOfflineStream *latest;
@property (nonatomic, strong) NSMutableArray<void (^)(NSURL *)> *replies;
@end

#if DEBUG
/// Offline catalog with podcasts named after their identifiers.
@interface LWCatalogViewController (LinkFixture)
+ (instancetype)previewForMode:(NSString *)mode;
@property (nonatomic, readonly) LWChannelManager *catalog;
@end
#endif

/// Records requests in order without a window.
@interface LWLinkRecorder : NSObject <LWLinkPresenting>
@property (nonatomic, strong) NSMutableArray<NSString *> *shown;
@property (nonatomic, strong) NSMutableArray<NSString *> *notices;
@end
@implementation LWLinkRecorder
- (instancetype)init {
    self = [super init];
    _shown = NSMutableArray.new;
    _notices = NSMutableArray.new;
    return self;
}
- (void)showPodcast:(LWChannel *)channel { [self.shown addObject:channel.channelId]; }
- (void)showNotice:(NSString *)text { [self.notices addObject:text]; }
@end

@interface LWLinkTests : XCTestCase
@property (nonatomic, strong) LWPlaybackCatalog *catalog;
@property (nonatomic, strong) LWLocalBroadcast *first;
@property (nonatomic, strong) LWLocalBroadcast *second;
@property (nonatomic, strong) LWOfflinePlayer *player;
@property (nonatomic, strong) LWLinkRecorder *recorder;
@property (nonatomic, strong) LWLinkRouter *router;
@property (nonatomic, strong) LWAudioSettingsPreferences *preferences;
/// Requests for a new catalog. The test publishes the answer itself.
@property (nonatomic) NSUInteger refreshes;
@end

@implementation LWLinkTests

- (void)setUp {
    [super setUp];
    NSString *suite = NSUUID.UUID.UUIDString;
    NSUserDefaults *defaults = [[NSUserDefaults alloc] initWithSuiteName:suite];
    [self addTeardownBlock:^{ [defaults removePersistentDomainForName:suite]; }];
    self.preferences = [[LWAudioSettingsPreferences alloc] initWithDefaults:defaults preview:nil];
    self.first = LWLocalBroadcast.broadcast;
    self.second = LWLocalBroadcast.broadcast;
    self.catalog = [[LWPlaybackCatalog alloc] initSingleton];
    self.catalog.published = @[self.first, self.second];
    self.player = [[LWOfflinePlayer alloc] initWithCatalog:self.catalog defaults:defaults];
    self.recorder = LWLinkRecorder.new;
    __weak typeof(self) test = self;
    self.router = [[LWLinkRouter alloc] initWithCatalog:self.catalog player:self.player presenter:self.recorder refresh:^{ test.refreshes++; }];
}

- (void)tearDown {
    self.router = nil;
    [self.player stop];
    self.player = nil;
    [super tearDown];
}

- (NSURL *)linkTo:(NSString *)identifier {
    return [NSURL URLWithString:[@"https://playable.at/live/" stringByAppendingString:identifier]];
}

- (NSDictionary *)notificationFor:(id)identifier { return @{@"payload": @{@"channelId": identifier}}; }

/// Establish an audible stream for the first podcast.
- (void)playFirst {
    [self.player requestIdentifier:self.first.channelId];
    [self.player.latest startAudio];
    XCTAssertEqual(self.player.status, LWPlayerStatusPlaying);
}

- (void)testLinksAndNotificationsAcceptTheSameIdentifiers {
    XCTAssertEqualObjects([LWShareLink channelIdFromURL:[LWShareLink urlForChannel:self.first]], self.first.channelId);
    for (NSString *identifier in @[@"aB3_-9", [@"" stringByPaddingToLength:64 withString:@"a" startingAtIndex:0]]) {
        XCTAssertEqualObjects([LWShareLink channelIdFromURL:[self linkTo:identifier]], identifier);
        XCTAssertEqualObjects([LWShareLink channelIdFromNotificationUserInfo:[self notificationFor:identifier]], identifier);
    }
    for (NSString *identifier in @[@"-abc", @"a.b", [@"" stringByPaddingToLength:65 withString:@"a" startingAtIndex:0]]) {
        XCTAssertNil([LWShareLink channelIdFromURL:[self linkTo:identifier]]);
        XCTAssertNil([LWShareLink channelIdFromNotificationUserInfo:[self notificationFor:identifier]]);
    }
    for (NSString *address in @[@"http://playable.at/live/abc", @"https://example.invalid/live/abc", @"https://playable.at/abc", @"https://playable.at/live/abc/more"]) {
        XCTAssertNil([LWShareLink channelIdFromURL:[NSURL URLWithString:address]]);
    }
    XCTAssertNil([LWShareLink channelIdFromNotificationUserInfo:[self notificationFor:@7]]);
    XCTAssertNil([LWShareLink channelIdFromNotificationUserInfo:@{@"payload": @"abc"}]);
}

- (void)testColdLaunchOpensOnlyTheLatestTarget {
    self.catalog.published = nil;
    XCTAssertTrue([self.router openURL:[self linkTo:self.first.channelId]]);
    XCTAssertTrue([self.router openNotificationUserInfo:[self notificationFor:self.second.channelId]]);
    [self.catalog publish];
    XCTAssertEqual(self.recorder.shown.count, 0U);
    self.catalog.published = @[self.first, self.second];
    [self.catalog publish];
    [self.catalog publish];
    XCTAssertEqualObjects(self.recorder.shown, @[self.second.channelId]);
    XCTAssertEqualObjects(self.player.currentChannel.channelId, self.second.channelId);
    XCTAssertEqual(self.player.attempts.count, 1U);
    XCTAssertEqual(self.recorder.notices.count, 0U);
}

- (void)testCurrentPodcastKeepsItsConnectionAndResumesFromPause {
    [self.player requestIdentifier:self.first.channelId];
    [self.router openURL:[self linkTo:self.first.channelId]];
    XCTAssertEqual(self.player.attempts.count, 1U);
    [self.player.latest startAudio];
    [self.router openNotificationUserInfo:[self notificationFor:self.first.channelId]];
    XCTAssertEqual(self.player.attempts.count, 1U);
    XCTAssertEqual(self.player.status, LWPlayerStatusPlaying);
    [self.player pause];
    [self.router openURL:[self linkTo:self.first.channelId]];
    XCTAssertEqual(self.player.attempts.count, 2U);
    XCTAssertEqual(self.player.status, LWPlayerStatusWaiting);
    XCTAssertEqual(self.recorder.shown.count, 3U);
    XCTAssertEqual(self.recorder.notices.count, 0U);
}

- (void)testOtherPodcastTakesOverOnlyAfterValidation {
    [self playFirst];
    [self.router openURL:[self linkTo:self.second.channelId]];
    XCTAssertEqualObjects(self.recorder.shown, @[self.second.channelId]);
    XCTAssertFalse(self.player.latest.closed);
    self.player.replies.lastObject(nil);
    XCTAssertEqualObjects(self.player.currentChannel.channelId, self.first.channelId);
    XCTAssertEqual(self.player.status, LWPlayerStatusPlaying);
    XCTAssertEqual(self.recorder.notices.count, 1U);
    [self.router openURL:[self linkTo:self.second.channelId]];
    self.player.replies.lastObject([NSURL URLWithString:@"https://media.invalid/show"]);
    XCTAssertEqualObjects(self.player.currentChannel.channelId, self.second.channelId);
    XCTAssertEqual(self.recorder.notices.count, 1U);
}

/// Choosing the current podcast again is no failure of the replacement.
- (void)testCanceledSwitchStaysSilent {
    [self playFirst];
    [self.router openURL:[self linkTo:self.second.channelId]];
    [self.player requestIdentifier:self.first.channelId];
    XCTAssertEqual(self.player.attempts.count, 1U);
    XCTAssertEqual(self.recorder.notices.count, 0U);
}

- (void)testUnplayableTargetsKeepTheStream {
    [self playFirst];
    XCTAssertFalse([self.router openURL:[NSURL URLWithString:@"https://playable.at/some-podcast"]]);
    XCTAssertEqual(self.recorder.notices.count, 1U);
    [self.router openURL:[self linkTo:@"unknown"]];
    XCTAssertEqual(self.refreshes, 1U);
    XCTAssertEqual(self.recorder.notices.count, 1U);
    [self.catalog publish];
    XCTAssertEqual(self.recorder.notices.count, 2U);
    self.second.offline = YES;
    [self.router openNotificationUserInfo:[self notificationFor:self.second.channelId]];
    XCTAssertEqual(self.refreshes, 2U);
    [self.catalog publish];
    XCTAssertEqualObjects(self.recorder.shown, @[self.second.channelId]);
    XCTAssertEqual(self.recorder.notices.count, 3U);
    XCTAssertEqualObjects(self.player.currentChannel.channelId, self.first.channelId);
    XCTAssertEqual(self.player.status, LWPlayerStatusPlaying);
    XCTAssertEqual(self.player.attempts.count, 1U);
}

/// A notification can be ahead of the catalog loaded before the app went to the background.
- (void)testRefreshCanMakeAnOutdatedTargetPlayable {
    self.second.offline = YES;
    [self.router openNotificationUserInfo:[self notificationFor:self.second.channelId]];
    XCTAssertEqual(self.player.attempts.count, 0U);
    self.second.offline = NO;
    [self.catalog publish];
    XCTAssertEqual(self.player.attempts.count, 1U);
    XCTAssertEqual(self.recorder.shown.count, 1U);
    XCTAssertEqual(self.recorder.notices.count, 0U);
}

/// A link names any registration. It opens the podcast's card and plays the registration on air.
- (void)testLinkToAnotherRegistrationOpensTheCardAndPlaysTheBroadcast {
    self.second.offline = YES;
    LWPodcastCard *card = [[LWPodcastCard alloc] initWithMembers:@[self.first, self.second] identifier:self.first.channelId];
    self.catalog.published = @[card];
    [self.router openURL:[self linkTo:self.second.channelId]];
    XCTAssertEqualObjects(self.recorder.shown, @[card.channelId]);
    XCTAssertEqualObjects(self.player.currentChannel.channelId, self.first.channelId);
    XCTAssertEqual(self.player.currentPodcast, card);
    [self.player.latest startAudio];
    /// The other registration goes on air as well. A link to it must not interrupt the running stream.
    self.second.offline = NO;
    [self.router openNotificationUserInfo:[self notificationFor:self.second.channelId]];
    XCTAssertEqual(self.player.attempts.count, 1U);
    XCTAssertEqual(self.player.status, LWPlayerStatusPlaying);
    XCTAssertEqualObjects(self.player.currentChannel.channelId, self.first.channelId);
    XCTAssertEqual(self.recorder.notices.count, 0U);
    XCTAssertEqual(self.refreshes, 0U);
}

#if DEBUG
- (void)testDetailsOpenInTheSelectedTabWithoutStacking {
    LWCatalogViewController *page = [LWCatalogViewController previewForMode:@"grid"];
    UITabBarController<LWLinkPresenting> *tabs = (UITabBarController<LWLinkPresenting> *)page.catalogTabs;
    tabs.selectedIndex = 1;
    UINavigationController *stack = tabs.selectedViewController;
    /// Neither podcast is among this fixture's favorites.
    for (NSString *identifier in @[@"zebra", @"alpha", @"alpha"]) {
        [tabs showPodcast:[page.catalog loadedChannelWithId:identifier]];
        XCTAssertEqual(tabs.selectedIndex, 1U);
        XCTAssertEqual(stack.viewControllers.count, 2U);
        XCTAssertEqualObjects(((LWPodcastDetailsViewController *)stack.topViewController).channelID, identifier);
    }
}
#endif

/**
 Shortens the sequence tables below.
 @param policy Policy under test.
 @param state Reported state.
 @param source Origin of the report.
 */
- (LWAudioAnnouncement)policy:(LWLiveAnnouncementPolicy *)policy state:(LWChannelState)state source:(LWAnnouncementSource)source {
    return [policy announcementForState:state identifier:@"show" source:source];
}

- (void)testEachPhaseIsAnnouncedOncePerBroadcast {
    LWLiveAnnouncementPolicy *policy = [[LWLiveAnnouncementPolicy alloc] initWithPreferences:self.preferences];
    [policy setFollowedIdentifiers:NSSet.set handler:^(NSString *identifier, LWChannelState state, LWAudioAnnouncement mode) { XCTFail(@"Nothing is held"); }];
    for (NSUInteger broadcast = 0; broadcast < 2; broadcast++) {
        XCTAssertEqual([self policy:policy state:LWChannelStatePreshow source:LWAnnouncementSourceLocal], LWAudioAnnouncementSilent);
        XCTAssertEqual([self policy:policy state:LWChannelStatePreshow source:LWAnnouncementSourcePush], LWAudioAnnouncementNone);
        XCTAssertEqual([self policy:policy state:LWChannelStateLive source:LWAnnouncementSourcePush], LWAudioAnnouncementWithSound);
        XCTAssertEqual([self policy:policy state:LWChannelStateBreak source:LWAnnouncementSourceLocal], LWAudioAnnouncementNone);
        XCTAssertEqual([self policy:policy state:LWChannelStateLive source:LWAnnouncementSourceLocal], LWAudioAnnouncementNone);
        XCTAssertEqual([self policy:policy state:LWChannelStateOffline source:LWAnnouncementSourceLocal], LWAudioAnnouncementNone);
    }
    /// Reports can arrive out of order.
    XCTAssertEqual([self policy:policy state:LWChannelStateLive source:LWAnnouncementSourceLocal], LWAudioAnnouncementSilent);
    XCTAssertEqual([self policy:policy state:LWChannelStatePreshow source:LWAnnouncementSourcePush], LWAudioAnnouncementNone);
}

- (void)testLateSubscriptionsSettleHeldReports {
    LWLiveAnnouncementPolicy *policy = [[LWLiveAnnouncementPolicy alloc] initWithPreferences:self.preferences];
    for (NSString *identifier in @[@"followed", @"pushed", @"other", @"ended"]) {
        for (NSNumber *state in @[@(LWChannelStatePreshow), @(LWChannelStateLive)]) {
            XCTAssertEqual([policy announcementForState:state.integerValue identifier:identifier source:LWAnnouncementSourceLocal], LWAudioAnnouncementNone);
        }
    }
    XCTAssertEqual([policy announcementForState:LWChannelStateLive identifier:@"pushed" source:LWAnnouncementSourcePush], LWAudioAnnouncementWithSound);
    [policy announcementForState:LWChannelStateOffline identifier:@"ended" source:LWAnnouncementSourceLocal];
    NSMutableArray<NSString *> *due = NSMutableArray.new;
    [policy setFollowedIdentifiers:[NSSet setWithObjects:@"followed", @"pushed", nil] handler:^(NSString *identifier, LWChannelState state, LWAudioAnnouncement mode) {
        XCTAssertEqual(state, LWChannelStateLive);
        XCTAssertEqual(mode, LWAudioAnnouncementSilent);
        [due addObject:identifier];
    }];
    XCTAssertEqualObjects(due, @[@"other"]);
    XCTAssertEqual([policy announcementForState:LWChannelStateLive identifier:@"followed" source:LWAnnouncementSourcePush], LWAudioAnnouncementWithSound);
}

- (void)testSavedModesChooseBannerAndSystemSound {
    LWLiveAnnouncementPolicy *policy = [[LWLiveAnnouncementPolicy alloc] initWithPreferences:self.preferences];
    [policy setFollowedIdentifiers:NSSet.set handler:^(NSString *identifier, LWChannelState state, LWAudioAnnouncement mode) {}];
    [self.preferences setMode:LWAudioAnnouncementNone forScope:LWAudioScopeOther];
    [self.preferences setMode:LWAudioAnnouncementSilent forScope:LWAudioScopeFollowed];
    XCTAssertEqual([self policy:policy state:LWChannelStateLive source:LWAnnouncementSourceLocal], LWAudioAnnouncementNone);
    XCTAssertEqual([self policy:policy state:LWChannelStateLive source:LWAnnouncementSourcePush], LWAudioAnnouncementSilent);
    UNNotificationContent *silent = [LWLiveAnnouncementPolicy contentForChannel:self.first state:LWChannelStateLive mode:LWAudioAnnouncementSilent];
    UNNotificationContent *audible = [LWLiveAnnouncementPolicy contentForChannel:self.first state:LWChannelStatePreshow mode:LWAudioAnnouncementWithSound];
    XCTAssertNil(silent.sound);
    XCTAssertEqualObjects(audible.sound, UNNotificationSound.defaultSound);
    XCTAssertNotEqualObjects(silent.title, audible.title);
    XCTAssertEqualObjects([LWShareLink channelIdFromNotificationUserInfo:audible.userInfo], self.first.channelId);
}
@end
