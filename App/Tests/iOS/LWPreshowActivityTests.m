#import <XCTest/XCTest.h>
#import "LWChannel+Convenience.h"
#import "LWLiveActivity.h"
#import "LWNowPlayingFixtures.h"
#import "LWPodcastCard.h"
#import "LWPreshowActivity.h"
#import "LWUserManager.h"
#import "PFUser+Podlive.h"

@interface LWUserManager (PreshowFixture)
- (instancetype)initSingleton;
@end

/// Detached listeners implemented in `LWAnnouncementTests.m`.
@interface LWAnnouncementListener : PFUser
@property (nonatomic, copy) NSArray<NSString *> *loaded;
@end
@interface LWAnnouncementUsers : LWUserManager
@property (nonatomic, strong) LWAnnouncementListener *listener;
@end

/// Holds every request until the test answers it.
@interface LWPreshowCatalog : LWNowPlayingCatalog
/// Error of the latest answer.
@property (nonatomic, strong) NSError *failure;
@property (nonatomic, strong) NSMutableArray<LWCatalogResultHandler> *waiting;
/// Publishes the result and answers all requests.
- (void)answer;
@end
@implementation LWPreshowCatalog
- (NSError *)lastError { return self.failure; }
- (void)refreshWithCompletion:(LWCatalogResultHandler)completion { [self.waiting addObject:completion ?: ^(NSError *error) {}]; }
- (void)answer {
    NSArray<LWCatalogResultHandler> *waiting = self.waiting.copy;
    [self.waiting removeAllObjects];
    [self publish];
    for (LWCatalogResultHandler completion in waiting) completion(self.failure);
}
@end

/// Records the preshow card instead of reaching the system.
@interface LWRecordingPreshow : NSObject <LWPreshowActivityDisplay>
@property (nonatomic, copy, nullable) NSString *podcast;
@property (nonatomic, strong) NSMutableArray<LWPreshowContent *> *shown;
/// Results of taps in order.
@property (nonatomic, strong) NSMutableArray<NSString *> *notices;
/// Whether the latest notice hides the button.
@property (nonatomic) BOOL waiting;
/// Reasons of ended cards.
@property (nonatomic, strong) NSMutableArray<NSString *> *endings;
@property (nonatomic) NSUInteger removals;
/// Refuses new cards like the system does in the background.
@property (nonatomic) BOOL refuses;
@end
@implementation LWRecordingPreshow
@synthesize listenHandler = _listenHandler, dismissHandler = _dismissHandler;
- (instancetype)init {
    self = [super init];
    _shown = NSMutableArray.new;
    _notices = NSMutableArray.new;
    _endings = NSMutableArray.new;
    return self;
}
- (BOOL)showContent:(LWPreshowContent *)content {
    if (!self.podcast && self.refuses) return NO;
    self.podcast = content.podcast;
    [self.shown addObject:content];
    return YES;
}
- (void)showNotice:(NSString *)notice waiting:(BOOL)waiting {
    [self.notices addObject:notice];
    self.waiting = waiting;
}
- (void)endWithNotice:(NSString *)notice {
    [self.endings addObject:notice];
    self.podcast = nil;
}
- (void)hide {
    if (self.podcast) self.removals++;
    self.podcast = nil;
}
@end

/// Records the playback card together with the preshow card present at that time.
@interface LWRecordingHandover : NSObject <LWLiveActivityDisplay>
@property (nonatomic, strong) LWRecordingPreshow *preshow;
@property (nonatomic, strong) LWLiveActivityContent *shown;
/// The preshow card was still visible when this card first appeared.
@property (nonatomic) BOOL overlapped;
@end
@implementation LWRecordingHandover
@synthesize commandHandler = _commandHandler;
- (BOOL)showContent:(LWLiveActivityContent *)content {
    if (!self.shown) self.overlapped = self.preshow.podcast != nil;
    self.shown = content;
    return YES;
}
- (void)hide { self.shown = nil; }
@end

/// The preshow card follows an in-memory catalog and player. No test starts a real Live Activity.
@interface LWPreshowActivityTests : XCTestCase
@property (nonatomic, strong) LWNowPlayingChannel *first;
@property (nonatomic, strong) LWNowPlayingChannel *second;
@property (nonatomic, strong) LWPreshowCatalog *catalog;
@property (nonatomic, strong) LWAnnouncementUsers *users;
@property (nonatomic, strong) LWPodcastFavorites *favorites;
@property (nonatomic, strong) LWNowPlayingPlayer *player;
@property (nonatomic, strong) LWNowPlayingLoader *loader;
@property (nonatomic, strong) LWRecordingPreshow *card;
@property (nonatomic, strong) NSUserDefaults *defaults;
@property (nonatomic, strong) NSURL *directory;
@property (nonatomic, strong) LWPreshowActivity *activity;
@end

@implementation LWPreshowActivityTests

- (void)setUp {
    [super setUp];
    NSString *suite = NSUUID.UUID.UUIDString;
    self.defaults = [[NSUserDefaults alloc] initWithSuiteName:suite];
    NSUserDefaults *defaults = self.defaults;
    self.directory = [NSFileManager.defaultManager.temporaryDirectory URLByAppendingPathComponent:NSUUID.UUID.UUIDString isDirectory:YES];
    NSURL *directory = self.directory;
    [self addTeardownBlock:^{
        [defaults removePersistentDomainForName:suite];
        [NSFileManager.defaultManager removeItemAtURL:directory error:NULL];
    }];
    self.first = LWNowPlayingChannel.broadcast;
    self.second = LWNowPlayingChannel.broadcast;
    self.first.phase = self.second.phase = LWChannelStatePreshow;
    self.catalog = [[LWPreshowCatalog alloc] initSingleton];
    self.catalog.waiting = NSMutableArray.new;
    self.users = [[LWAnnouncementUsers alloc] initSingleton];
    self.users.listener = [[LWAnnouncementListener alloc] initWithClassName:PFUser.parseClassName];
    self.users.listener.loaded = @[self.first.channelId, self.second.channelId];
    self.favorites = [[LWPodcastFavorites alloc] initWithUsers:self.users defaults:nil];
    self.player = [[LWNowPlayingPlayer alloc] initWithCatalog:self.catalog defaults:self.defaults];
    self.loader = LWNowPlayingLoader.new;
    self.loader.requests = NSMutableArray.new;
    self.card = LWRecordingPreshow.new;
    [self launch];
}

- (void)tearDown {
    self.activity = nil;
    [self.player stop];
    self.player = nil;
    [super tearDown];
}

/// Starts the logic as a new launch of the app would. The card and the defaults outlive it.
- (void)launch {
    self.activity = [[LWPreshowActivity alloc] initWithCatalog:self.catalog userManager:self.users favorites:self.favorites player:self.player
                                                       loader:self.loader display:self.card coverDirectory:self.directory
                                                     defaults:self.defaults refresh:^{}];
}

/// Runs the updates the logic has put on the main queue, including those they cause.
- (void)settle {
    for (NSUInteger round = 0; round < 3; round++) {
        XCTestExpectation *settled = [self expectationWithDescription:@"main queue"];
        dispatch_async(dispatch_get_main_queue(), ^{ [settled fulfill]; });
        [self waitForExpectations:@[settled] timeout:5];
    }
}

/// Opens the app with both podcasts and the listener's favorites.
- (void)open {
    self.catalog.channels = @[self.first, self.second];
    [self.favorites reload];
    [self.catalog answer];
    [self settle];
}

/// Changes a state the way the catalog reports it.
- (void)report:(LWChannelState)state channel:(LWNowPlayingChannel *)channel {
    channel.phase = state;
    [NSNotificationCenter.defaultCenter postNotificationName:LWPushNotificationChannelStateUpdated object:self.catalog userInfo:@{
        kUserInfoChannelIdKey: channel.channelId, kUserInfoChannelStateKey: [LWChannel stateStringForChannelState:state]
    }];
    [self settle];
}

/// Taps the button and returns a promise of the answer to the system.
- (XCTestExpectation *)tap:(LWNowPlayingChannel *)channel {
    XCTestExpectation *answered = [self expectationWithDescription:@"tap answered"];
    self.card.listenHandler(channel.channelId, ^{ [answered fulfill]; });
    return answered;
}

/// A preshow already running at launch gets a card without an invented start time. It expires soon.
- (void)testRunningPreshowStartsOneCard {
    [self open];
    LWPreshowContent *content = self.card.shown.lastObject;
    XCTAssertEqualObjects(content.podcast, self.first.channelId);
    XCTAssertEqualObjects(content.title, self.first.titleText);
    XCTAssertEqualObjects(content.detail, self.first.artistText);
    XCTAssertEqual(content.step, LWPreshowStepPreshow);
    XCTAssertEqual(content.steps.count, 3U);
    XCTAssertNil(content.since);
    XCTAssertGreaterThan(content.staleDate.timeIntervalSinceNow, 0);
    XCTAssertLessThanOrEqual(content.staleDate.timeIntervalSinceNow, 5 * 60);
    XCTAssertEqual(self.card.removals, 0U);
}

/// Only a favorite in its preshow is worth a card, and unread favorites are no favorites.
- (void)testOtherPodcastsStartNoCard {
    self.first.phase = LWChannelStateLive;
    self.users.listener.loaded = @[self.first.channelId];
    self.catalog.channels = @[self.first, self.second];
    [self.catalog answer];
    [self settle];
    XCTAssertNil(self.card.podcast);
    [self open];
    XCTAssertNil(self.card.podcast);
}

/// The steps follow the reports with the time of each change. A break stays within the live step.
- (void)testStepsFollowTheBroadcast {
    self.first.phase = LWChannelStateOffline;
    self.users.listener.loaded = @[self.first.channelId];
    [self open];
    XCTAssertNil(self.card.podcast);
    [self report:LWChannelStatePreshow channel:self.first];
    XCTAssertEqualWithAccuracy(self.card.shown.lastObject.since.timeIntervalSinceNow, 0, 5);
    [self report:LWChannelStateLive channel:self.first];
    XCTAssertEqual(self.card.shown.lastObject.step, LWPreshowStepLive);
    NSDate *live = self.card.shown.lastObject.since;
    XCTAssertNotNil(live);
    [self report:LWChannelStateBreak channel:self.first];
    XCTAssertEqual(self.card.shown.lastObject.step, LWPreshowStepLive);
    XCTAssertEqualObjects(self.card.shown.lastObject.since, live);
    [self report:LWChannelStatePostShow channel:self.first];
    XCTAssertEqual(self.card.shown.lastObject.step, LWPreshowStepPostshow);
    XCTAssertEqual(self.card.removals, 0U);
    [self report:LWChannelStateOffline channel:self.first];
    XCTAssertEqual(self.card.removals, 1U);
    XCTAssertNil(self.card.podcast);
}

/// The next favorite waits for the end of the first one.
- (void)testNextFavoriteFollowsTheFirst {
    [self open];
    [self report:LWChannelStateLive channel:self.first];
    XCTAssertEqualObjects(self.card.podcast, self.first.channelId);
    [self report:LWChannelStateOffline channel:self.first];
    XCTAssertEqualObjects(self.card.podcast, self.second.channelId);
}

/// Removing the favorite removes its card.
- (void)testUnfollowedPodcastLosesItsCard {
    self.users.listener.loaded = @[self.first.channelId];
    [self open];
    [self.favorites toggleChannel:self.first];
    [self settle];
    XCTAssertNil(self.card.podcast);
}

/// A swiped card stays away for this broadcast, even after a new launch, and returns for the next one.
- (void)testDismissedCardWaitsForTheNextBroadcast {
    self.users.listener.loaded = @[self.first.channelId];
    [self open];
    self.card.podcast = nil;
    self.card.dismissHandler(self.first.channelId);
    [self settle];
    [self.catalog answer];
    [self settle];
    XCTAssertNil(self.card.podcast);
    [self launch];
    [self open];
    XCTAssertNil(self.card.podcast);
    [self report:LWChannelStateOffline channel:self.first];
    [self report:LWChannelStatePreshow channel:self.first];
    XCTAssertEqualObjects(self.card.podcast, self.first.channelId);
}

/// A card that vanished while the app was not running was swiped away as well. An existing one is taken over.
- (void)testNewLaunchTakesOverTheCard {
    self.users.listener.loaded = @[self.first.channelId];
    [self open];
    [self launch];
    [self open];
    XCTAssertEqualObjects(self.card.podcast, self.first.channelId);
    XCTAssertEqual(self.card.removals, 0U);
    self.card.podcast = nil;
    [self launch];
    [self open];
    XCTAssertNil(self.card.podcast);
}

/// A broadcast that ended in the background loses its card with the first catalog.
- (void)testReturnRemovesAnOutdatedCard {
    self.users.listener.loaded = @[self.first.channelId];
    [self open];
    [self.activity awaitCatalog];
    self.first.phase = LWChannelStateOffline;
    [self.catalog answer];
    [self settle];
    XCTAssertEqual(self.card.removals, 1U);
}

/// A change discovered on return has no known time, and a failed request confirms nothing.
- (void)testOnlyTheCatalogConfirmsTheCard {
    self.users.listener.loaded = @[self.first.channelId];
    [self open];
    NSDate *staleDate = self.card.shown.lastObject.staleDate;
    self.catalog.failure = [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorTimedOut userInfo:nil];
    [self.catalog answer];
    [self settle];
    XCTAssertEqualObjects(self.card.shown.lastObject.staleDate, staleDate);
    self.catalog.failure = nil;
    [self.activity awaitCatalog];
    self.first.phase = LWChannelStateLive;
    [self.catalog answer];
    [self settle];
    XCTAssertEqual(self.card.shown.lastObject.step, LWPreshowStepLive);
    XCTAssertNil(self.card.shown.lastObject.since);
    XCTAssertGreaterThan([self.card.shown.lastObject.staleDate timeIntervalSinceDate:staleDate], 0);
}

/// A report of a new state is as good as a new catalog, but a repeated one confirms nothing.
- (void)testReportedChangeRenewsTheCard {
    self.users.listener.loaded = @[self.first.channelId];
    [self open];
    NSDate *staleDate = self.card.shown.lastObject.staleDate;
    [self report:LWChannelStatePreshow channel:self.first];
    XCTAssertEqualObjects(self.card.shown.lastObject.staleDate, staleDate);
    [self report:LWChannelStateLive channel:self.first];
    XCTAssertGreaterThan([self.card.shown.lastObject.staleDate timeIntervalSinceDate:staleDate], 0);
}

/// A refused start is offered again when the app becomes active.
- (void)testRefusedCardStartsLater {
    self.card.refuses = YES;
    [self open];
    XCTAssertNil(self.card.podcast);
    self.card.refuses = NO;
    [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];
    [self settle];
    XCTAssertEqualObjects(self.card.podcast, self.first.channelId);
}

/// The playing podcast has no preshow card, neither now nor after Stop. Another favorite may have one.
- (void)testPlayingPodcastHasNoCard {
    self.users.listener.loaded = @[self.first.channelId];
    self.catalog.channels = @[self.first, self.second];
    [self.player requestIdentifier:self.first.channelId];
    self.player.latest.statusHandler(LWAudioStreamStatusPlaying, nil);
    [self open];
    XCTAssertNil(self.card.podcast);
    [self.player stop];
    [self settle];
    XCTAssertNil(self.card.podcast);
    [self.favorites toggleChannel:self.second];
    [self settle];
    XCTAssertEqualObjects(self.card.podcast, self.second.channelId);
}

/// Every registration of a podcast counts as the same podcast.
- (void)testRegistrationsShareOneCard {
    LWPodcastCard *podcast = [[LWPodcastCard alloc] initWithMembers:@[self.first, self.second] identifier:self.first.channelId];
    self.users.listener.loaded = @[self.second.channelId];
    self.catalog.channels = @[podcast];
    [self.favorites reload];
    [self.catalog answer];
    [self settle];
    XCTAssertEqualObjects(self.card.podcast, self.first.channelId);
    [self.player requestIdentifier:self.second.channelId];
    self.player.latest.statusHandler(LWAudioStreamStatusPlaying, nil);
    [self settle];
    XCTAssertNil(self.card.podcast);
    XCTAssertEqual(self.card.shown.lastObject.step, LWPreshowStepPreshow);
}

/// The tap connects, the playback card appears first, and the system gets its answer once audio plays.
- (void)testTapHandsOverToThePlaybackCard {
    LWRecordingHandover *playback = LWRecordingHandover.new;
    playback.preshow = self.card;
    LWLiveActivity *output = [[LWLiveActivity alloc] initWithPlayer:self.player display:playback coverDirectory:nil];
    LWNowPlaying *binding = [[LWNowPlaying alloc] initWithPlayer:self.player output:output loader:self.loader];
    /// The session creates both cards in this order.
    [self launch];
    self.users.listener.loaded = @[self.first.channelId];
    [self open];
    XCTestExpectation *answered = [self tap:self.first];
    XCTAssertTrue(self.card.waiting);
    XCTAssertEqual(self.player.attempts, 1U);
    [self settle];
    XCTAssertEqualObjects(playback.shown.podcast, self.first.channelId);
    XCTAssertTrue(playback.overlapped);
    XCTAssertNil(self.card.podcast);
    self.player.latest.statusHandler(LWAudioStreamStatusPlaying, nil);
    [self waitForExpectations:@[answered] timeout:5];
    XCTAssertNotNil(playback.shown.startedAt);
    XCTAssertNotNil(binding);
}

/// After a launch for the tap alone, neither the catalog nor the favorites are known yet.
- (void)testTapLoadsTheCatalogFirst {
    self.card.podcast = self.first.channelId;
    [self launch];
    XCTestExpectation *answered = [self tap:self.first];
    [self settle];
    XCTAssertEqual(self.player.attempts, 0U);
    XCTAssertEqual(self.catalog.waiting.count, 1U);
    XCTAssertEqual(self.card.removals, 0U);
    self.catalog.channels = @[self.first, self.second];
    [self.catalog answer];
    XCTAssertEqual(self.player.attempts, 1U);
    self.player.latest.statusHandler(LWAudioStreamStatusPlaying, nil);
    [self waitForExpectations:@[answered] timeout:5];
    XCTAssertEqualObjects(self.player.currentChannel, self.first);
    XCTAssertNil(self.card.podcast);
    XCTAssertEqual(self.card.endings.count, 0U);
}

/// Without a connection the card says so and offers the button again.
- (void)testFailedCatalogLeavesAResult {
    self.card.podcast = self.first.channelId;
    [self launch];
    XCTestExpectation *answered = [self tap:self.first];
    self.catalog.failure = [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorNotConnectedToInternet userInfo:nil];
    [self.catalog answer];
    [self waitForExpectations:@[answered] timeout:5];
    XCTAssertEqual(self.card.notices.count, 2U);
    XCTAssertFalse(self.card.waiting);
    XCTAssertEqualObjects(self.card.podcast, self.first.channelId);
}

/// A server that never answers cannot keep the tap waiting.
- (void)testTapEndsAfterItsPatience {
    self.card.podcast = self.first.channelId;
    [self launch];
    self.activity.patience = 0.1;
    XCTestExpectation *answered = [self tap:self.first];
    [self waitForExpectations:@[answered] timeout:5];
    XCTAssertFalse(self.card.waiting);
    XCTAssertEqual(self.card.notices.count, 2U);
    /// A late answer starts nothing the listener no longer expects.
    self.catalog.channels = @[self.first];
    [self.catalog answer];
    [self settle];
    XCTAssertEqual(self.player.attempts, 0U);
}

/// A broadcast that is over ends its card with the reason.
- (void)testTapOnAFinishedBroadcastEndsTheCard {
    self.card.podcast = self.first.channelId;
    [self launch];
    XCTestExpectation *answered = [self tap:self.first];
    self.first.phase = LWChannelStateOffline;
    self.catalog.channels = @[self.first];
    [self.catalog answer];
    [self waitForExpectations:@[answered] timeout:5];
    XCTAssertEqual(self.card.endings.count, 1U);
    XCTAssertEqual(self.player.attempts, 0U);
}

/// The cover follows as soon as it has loaded and disappears with the card.
- (void)testCoverIsSharedUntilTheCardEnds {
    self.users.listener.loaded = @[self.first.channelId];
    [self open];
    XCTAssertNil(self.card.shown.lastObject.cover);
    self.loader.requests.lastObject.reply(LWTestCover(48));
    [self settle];
    NSString *cover = self.card.shown.lastObject.cover;
    XCTAssertNotNil(cover);
    XCTAssertTrue([[self.directory URLByAppendingPathComponent:cover] checkResourceIsReachableAndReturnError:NULL]);
    [self report:LWChannelStateOffline channel:self.first];
    XCTAssertFalse([self.directory checkResourceIsReachableAndReturnError:NULL]);
}

@end
