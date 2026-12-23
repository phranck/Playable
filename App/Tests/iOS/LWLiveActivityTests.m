#import <XCTest/XCTest.h>
#import "LWLiveActivity.h"
#import "LWNowPlayingFixtures.h"

/// Records the card instead of reaching the system.
@interface LWRecordingCard : NSObject <LWLiveActivityDisplay>
/// Every accepted or refused snapshot in order.
@property (nonatomic, strong) NSMutableArray<LWLiveActivityContent *> *shown;
/// Number of removals.
@property (nonatomic) NSUInteger removals;
/// Refuses every snapshot as if Live Activities were switched off.
@property (nonatomic) BOOL refuses;
@end
@implementation LWRecordingCard
@synthesize commandHandler = _commandHandler;
- (instancetype)init {
    self = [super init];
    _shown = NSMutableArray.new;
    return self;
}
- (BOOL)showContent:(LWLiveActivityContent *)content {
    [self.shown addObject:content];
    return !self.refuses;
}
- (void)hide { self.removals++; }
@end

/// The card follows a player with an in-memory stream. No test starts a real Live Activity.
@interface LWLiveActivityTests : XCTestCase
/// Initial live podcast.
@property (nonatomic, strong) LWNowPlayingChannel *first;
/// Replacement during playback.
@property (nonatomic, strong) LWNowPlayingChannel *second;
/// Publishes changes of both podcasts.
@property (nonatomic, strong) LWNowPlayingCatalog *catalog;
/// Session under test, initially stopped.
@property (nonatomic, strong) LWNowPlayingPlayer *player;
/// Delivers covers on request.
@property (nonatomic, strong) LWNowPlayingLoader *loader;
/// Stands in for the system.
@property (nonatomic, strong) LWRecordingCard *card;
/// Temporary replacement for the App Group folder.
@property (nonatomic, strong) NSURL *directory;
/// Owns the observer under test.
@property (nonatomic, strong) LWNowPlaying *binding;
@end

@implementation LWLiveActivityTests

- (void)setUp {
    [super setUp];
    self.first = LWNowPlayingChannel.broadcast;
    self.second = LWNowPlayingChannel.broadcast;
    self.catalog = [[LWNowPlayingCatalog alloc] initSingleton];
    self.catalog.channels = @[self.first, self.second];
    NSUserDefaults *defaults = [[NSUserDefaults alloc] initWithSuiteName:NSUUID.UUID.UUIDString];
    self.player = [[LWNowPlayingPlayer alloc] initWithCatalog:self.catalog defaults:defaults];
    self.loader = LWNowPlayingLoader.new;
    self.loader.requests = NSMutableArray.new;
    self.card = LWRecordingCard.new;
    self.directory = [NSFileManager.defaultManager.temporaryDirectory URLByAppendingPathComponent:NSUUID.UUID.UUIDString isDirectory:YES];
    [self observeWithDirectory:self.directory];
}

- (void)tearDown {
    self.binding = nil;
    [self.player stop];
    self.player = nil;
    [NSFileManager.defaultManager removeItemAtURL:self.directory error:NULL];
    [super tearDown];
}

/// Attaches a fresh observer, with `nil` standing for a missing App Group.
- (void)observeWithDirectory:(NSURL *)directory {
    LWLiveActivity *activity = [[LWLiveActivity alloc] initWithPlayer:self.player display:self.card coverDirectory:directory];
    self.binding = [[LWNowPlaying alloc] initWithPlayer:self.player output:activity loader:self.loader];
}

/// Runs the update that the observer has put on the main queue.
- (void)settle {
    XCTestExpectation *settled = [self expectationWithDescription:@"main queue"];
    dispatch_async(dispatch_get_main_queue(), ^{ [settled fulfill]; });
    [self waitForExpectations:@[settled] timeout:5];
}

/// Connects a podcast and reports audio.
- (void)play:(LWNowPlayingChannel *)channel {
    [self.player requestIdentifier:channel.channelId];
    self.player.latest.statusHandler(LWAudioStreamStatusPlaying, nil);
    [self settle];
}

/// Connecting shows the podcast with Stop alone. Audio starts the clock and offers Pause.
- (void)testPlaybackStartsTheCard {
    [self settle];
    XCTAssertEqual(self.card.shown.count, 0U);
    [self.player requestIdentifier:self.first.channelId];
    [self settle];
    LWLiveActivityContent *waiting = self.card.shown.lastObject;
    XCTAssertEqualObjects(waiting.podcast, self.first.channelId);
    XCTAssertEqualObjects(waiting.title, self.first.titleText);
    XCTAssertEqual(waiting.primaryCommand, 0U);
    XCTAssertNil(waiting.startedAt);
    XCTAssertNil(waiting.stoppedClock);
    self.player.latest.statusHandler(LWAudioStreamStatusPlaying, nil);
    [self settle];
    LWLiveActivityContent *playing = self.card.shown.lastObject;
    XCTAssertEqualObjects(playing.detail, self.first.artistText);
    XCTAssertEqual(playing.primaryCommand, LWRemotePause);
    XCTAssertEqualWithAccuracy(playing.startedAt.timeIntervalSinceNow, 0, 2);
    XCTAssertEqual(self.card.shown.count, 2U);
}

/// Repeated notifications leave the card alone. State and audience update it without moving the clock.
- (void)testOnlyVisibleChangesUpdateTheCard {
    [self play:self.first];
    NSUInteger count = self.card.shown.count;
    NSDate *start = self.card.shown.lastObject.startedAt;
    [self.player publishPlayback];
    [self.catalog publish];
    [self settle];
    XCTAssertEqual(self.card.shown.count, count);
    self.first.audience = 214;
    [self.catalog publish];
    [self settle];
    XCTAssertEqual(self.card.shown.count, count + 1);
    XCTAssertEqualObjects(self.card.shown.lastObject.listeners, @"214");
    NSString *badge = self.card.shown.lastObject.badge;
    self.first.phase = LWChannelStateBreak;
    [self.catalog publish];
    [self settle];
    XCTAssertEqual(self.card.shown.count, count + 2);
    XCTAssertNotEqualObjects(self.card.shown.lastObject.badge, badge);
    XCTAssertEqualObjects(self.card.shown.lastObject.startedAt, start);
    XCTAssertEqual(self.card.removals, 0U);
}

/// Another podcast takes over the same card without the cover of its predecessor.
- (void)testSwitchUpdatesTheSameCard {
    [self play:self.first];
    self.loader.requests.lastObject.reply(LWTestCover(48));
    [self settle];
    NSString *cover = self.card.shown.lastObject.cover;
    XCTAssertNotNil(cover);
    XCTAssertTrue([[self.directory URLByAppendingPathComponent:cover] checkResourceIsReachableAndReturnError:NULL]);
    [self play:self.second];
    XCTAssertEqualObjects(self.card.shown.lastObject.podcast, self.second.channelId);
    XCTAssertEqualObjects(self.card.shown.lastObject.title, self.second.titleText);
    XCTAssertNil(self.card.shown.lastObject.cover);
    XCTAssertFalse([[self.directory URLByAppendingPathComponent:cover] checkResourceIsReachableAndReturnError:NULL]);
    XCTAssertEqual(self.card.removals, 0U);
}

/// Without an App Group the card still appears, only without an image.
- (void)testMissingAppGroupLeavesOutTheCover {
    self.binding = nil;
    [self observeWithDirectory:nil];
    [self play:self.first];
    self.loader.requests.lastObject.reply(LWTestCover(48));
    [self settle];
    XCTAssertEqualObjects(self.card.shown.lastObject.title, self.first.titleText);
    XCTAssertNil(self.card.shown.lastObject.cover);
}

/// The buttons pause, resume and stop the player itself, and each result is visible at once.
- (void)testButtonsControlThePlayer {
    [self play:self.first];
    LWNowPlayingStream *stream = self.player.latest;
    self.card.commandHandler(LWRemotePause, self.first.channelId);
    XCTAssertEqual(self.player.status, LWPlayerStatusPaused);
    XCTAssertTrue(stream.closed);
    XCTAssertEqual(self.card.shown.lastObject.primaryCommand, LWRemotePlay);
    XCTAssertNotNil(self.card.shown.lastObject.stoppedClock);
    XCTAssertNil(self.card.shown.lastObject.startedAt);
    self.card.commandHandler(LWRemotePlay, self.first.channelId);
    XCTAssertEqual(self.player.status, LWPlayerStatusWaiting);
    XCTAssertEqual(self.player.attempts, 2U);
    self.player.latest.statusHandler(LWAudioStreamStatusPlaying, nil);
    self.card.commandHandler(LWRemoteStop, self.first.channelId);
    XCTAssertNil(self.player.currentChannel);
    XCTAssertEqual(self.card.removals, 1U);
}

/// A tap meant for the previous podcast leaves the current one alone.
- (void)testLateTapIgnoresTheNextPodcast {
    [self play:self.first];
    [self play:self.second];
    self.card.commandHandler(LWRemoteStop, self.first.channelId);
    XCTAssertEqual(self.player.currentChannel, self.second);
    XCTAssertEqual(self.player.status, LWPlayerStatusPlaying);
}

/// Stop in the app and the end of a broadcast both remove the card and its cover.
- (void)testStopRemovesTheCard {
    [self play:self.first];
    self.loader.requests.lastObject.reply(LWTestCover(48));
    [self settle];
    [self.player stop];
    [self settle];
    XCTAssertEqual(self.card.removals, 1U);
    XCTAssertFalse([self.directory checkResourceIsReachableAndReturnError:NULL]);
    [self play:self.first];
    self.catalog.channels = @[self.second];
    [self.catalog publish];
    [self settle];
    XCTAssertEqual(self.card.removals, 2U);
}

/// Switched off Live Activities never disturb playback. The next return to the app offers the card again.
- (void)testRefusedCardLeavesPlaybackAlone {
    self.card.refuses = YES;
    [self play:self.first];
    XCTAssertEqual(self.player.status, LWPlayerStatusPlaying);
    XCTAssertEqual(self.player.attempts, 1U);
    self.card.refuses = NO;
    NSUInteger count = self.card.shown.count;
    [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];
    [self settle];
    XCTAssertEqual(self.card.shown.count, count + 1);
    XCTAssertNotNil(self.card.shown.lastObject.startedAt);
    [self.player publishPlayback];
    [self settle];
    XCTAssertEqual(self.card.shown.count, count + 1);
}

@end
