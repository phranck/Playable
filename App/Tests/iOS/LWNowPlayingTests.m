#import <XCTest/XCTest.h>
#import <sys/qos.h>
#import <MediaPlayer/MPMediaItem.h>
#import <MediaPlayer/MPNowPlayingInfoCenter.h>
#import "LWNowPlayingFixtures.h"
#import "LWNowPlayingOutput.h"
#import "LWPlaybackAudioSession_Private.h"
#import "LWAppLanguage.h"
#import "LWChannel+Convenience.h"
#import "LWPodcastCard.h"
#import "LWUserManager.h"
#import "PFUser+Playable.h"

/// The latest address must be read from the catalog on live resume.
static NSString *const LWReplacementStream = @"https://example.invalid/next.mp3";
/// Distinct dimensions make an old image detectable even when the titles match.
static const CGFloat LWFirstEdge = 48;
/// The second image also supplies a smaller thumbnail on request.
static const CGFloat LWSecondEdge = 96;

/// The observer writes to this recorder without acquiring the system command or metadata centers.
@interface LWRecordingOutput : NSObject <LWNowPlayingOutput>
/// A retained copy can simulate delivery after a target has been removed. Initially absent.
@property (nonatomic, copy) LWRemoteHandler commandHandler;
/// Zero before the first selection and after Stop.
@property (nonatomic) LWRemoteCommands enabledCommands;
/// The most recent complete item, or `nil` when cleared.
@property (nonatomic, copy) NSDictionary<NSString *, id> *nowPlayingInfo;
/// The last stated transport, which only the Mac adapter forwards to the system.
@property (nonatomic) MPNowPlayingPlaybackState playbackState;
/// Counts every item handed to the system, including `nil`.
@property (nonatomic) NSUInteger publications;
@end
@implementation LWRecordingOutput
- (void)setNowPlayingInfo:(NSDictionary<NSString *, id> *)info {
    _nowPlayingInfo = [info copy];
    self.publications++;
}
@end

/// These hostless tests never create the system adapter, activate audio or use an app service.
@interface LWNowPlayingTests : XCTestCase
/// Each test owns a detached, unfiltered catalog.
@property (nonatomic, strong) LWNowPlayingCatalog *catalog;
/// Initial live selection, also used to test a return visit.
@property (nonatomic, strong) LWNowPlayingChannel *first;
/// Independent replacement with its own artwork.
@property (nonatomic, strong) LWNowPlayingChannel *second;
/// Shared session under test, initially stopped.
@property (nonatomic, strong) LWNowPlayingPlayer *player;
/// Holds pending and canceled callbacks for this test alone.
@property (nonatomic, strong) LWNowPlayingLoader *loader;
/// Captures the same metadata and handlers that the system adapter receives.
@property (nonatomic, strong) LWRecordingOutput *output;
/// Releasing this observer must detach the controls without stopping the stream.
@property (nonatomic, strong) LWNowPlaying *binding;
@end

@implementation LWNowPlayingTests
- (void)setUp {
    [super setUp];
    self.first = LWNowPlayingChannel.broadcast;
    self.second = LWNowPlayingChannel.broadcast;
    self.catalog = [[LWNowPlayingCatalog alloc] initSingleton];
    self.catalog.channels = @[self.first, self.second];
    /// The fixture reads no application domain and writes no preference.
    NSUserDefaults *defaults = [[NSUserDefaults alloc] initWithSuiteName:NSUUID.UUID.UUIDString];
    self.player = [[LWNowPlayingPlayer alloc] initWithCatalog:self.catalog defaults:defaults];
    self.loader = LWNowPlayingLoader.new;
    self.loader.requests = NSMutableArray.new;
    self.output = LWRecordingOutput.new;
    self.binding = [[LWNowPlaying alloc] initWithPlayer:self.player output:self.output loader:self.loader];
}

- (void)tearDown {
    self.binding = nil;
    [self.player stop];
    self.player = nil;
    [super tearDown];
}

/**
 Deliver even disabled events to exercise the state check inside the registered callback.
 @param command A single remote input.
 @returns The actual status, failing the test if no handler was registered.
 */
- (MPRemoteCommandHandlerStatus)send:(LWRemoteCommands)command {
    /// The handler can be removed synchronously by Stop.
    LWRemoteHandler handler = self.output.commandHandler;
    XCTAssertNotNil(handler);
    return handler ? handler(command) : MPRemoteCommandHandlerStatusCommandFailed;
}

/// Waiting offers Stop alone. Audio enables Pause and repeated Play cannot reopen the stream.
- (void)testRemotePauseAndPlayRejoinLiveOnce {
    XCTAssertNil(self.output.commandHandler);
    XCTAssertNil(self.output.nowPlayingInfo);
    XCTAssertTrue([self.player requestIdentifier:self.first.channelId]);
    XCTAssertEqual(self.output.enabledCommands, LWRemoteStop);
    XCTAssertEqualObjects(self.output.nowPlayingInfo[MPNowPlayingInfoPropertyPlaybackRate], @0);
    XCTAssertEqual([self send:LWRemotePause], MPRemoteCommandHandlerStatusCommandFailed);
    XCTAssertEqual([self send:LWRemoteToggle], MPRemoteCommandHandlerStatusCommandFailed);
    XCTAssertEqual([self send:LWRemotePlay], MPRemoteCommandHandlerStatusCommandFailed);
    /// Capture the first attempt so its closure and late callback remain observable.
    LWNowPlayingStream *original = self.player.latest;
    original.statusHandler(LWAudioStreamStatusPlaying, nil);
    XCTAssertEqual(self.output.enabledCommands, LWRemotePause | LWRemoteToggle);
    XCTAssertEqualObjects(self.output.nowPlayingInfo[MPNowPlayingInfoPropertyPlaybackRate], @1);
    XCTAssertEqual([self send:LWRemotePlay], MPRemoteCommandHandlerStatusCommandFailed);
    XCTAssertEqual(self.player.attempts, 1U);
    XCTAssertEqual(original.starts, 1U);
    XCTAssertEqual([self send:LWRemotePause], MPRemoteCommandHandlerStatusSuccess);
    XCTAssertTrue(original.closed);
    XCTAssertEqual(self.player.currentChannel, self.first);
    XCTAssertEqual(self.player.status, LWPlayerStatusPaused);
    XCTAssertEqualObjects(self.output.nowPlayingInfo[MPNowPlayingInfoPropertyPlaybackRate], @0);
    XCTAssertEqual(self.output.enabledCommands, LWRemotePlay | LWRemoteToggle);
    self.first.address = [NSURL URLWithString:LWReplacementStream];
    XCTAssertEqual([self send:LWRemotePlay], MPRemoteCommandHandlerStatusSuccess);
    XCTAssertEqual([self send:LWRemotePlay], MPRemoteCommandHandlerStatusCommandFailed);
    original.statusHandler(LWAudioStreamStatusFailed, nil);
    XCTAssertEqual(self.player.status, LWPlayerStatusWaiting);
    XCTAssertEqualObjects(self.player.latest.url, self.first.address);
    XCTAssertEqual(self.player.latest.starts, 1U);
    XCTAssertEqual(self.player.attempts, 2U);
    XCTAssertEqual(self.loader.requests.count, 1U);
}

/// A failed stream waits for an explicit event. A stale enabled action must recheck playability.
- (void)testToggleAndManualRetryRevalidateTheCurrentPodcast {
    [self.player requestIdentifier:self.first.channelId];
    self.player.latest.statusHandler(LWAudioStreamStatusPlaying, nil);
    XCTAssertEqual([self send:LWRemoteToggle], MPRemoteCommandHandlerStatusSuccess);
    XCTAssertEqual(self.player.status, LWPlayerStatusPaused);
    XCTAssertEqual([self send:LWRemoteToggle], MPRemoteCommandHandlerStatusSuccess);
    self.player.latest.statusHandler(LWAudioStreamStatusFailed, nil);
    [self.catalog publish];
    XCTAssertEqual(self.player.status, LWPlayerStatusEnded);
    XCTAssertEqual(self.player.attempts, 2U);
    XCTAssertEqualObjects(self.output.nowPlayingInfo[MPNowPlayingInfoPropertyPlaybackRate], @0);
    self.first.address = nil;
    XCTAssertEqual([self send:LWRemotePlay], MPRemoteCommandHandlerStatusCommandFailed);
    [self.catalog publish];
    XCTAssertEqual(self.output.enabledCommands, LWRemoteStop);
    XCTAssertEqual(self.player.attempts, 2U);
    self.first.address = [NSURL URLWithString:LWReplacementStream];
    [self.catalog publish];
    XCTAssertEqual(self.output.enabledCommands, LWRemotePlay | LWRemoteToggle);
    XCTAssertEqual([self send:LWRemotePlay], MPRemoteCommandHandlerStatusSuccess);
    XCTAssertEqual(self.player.status, LWPlayerStatusWaiting);
    XCTAssertEqual(self.player.attempts, 3U);
}

/// Old covers and events cannot affect a new podcast, including a return to the original one.
- (void)testSwitchRejectsLateArtworkAndCommands {
    [self.player requestIdentifier:self.first.channelId];
    /// Keep both callbacks beyond the lifetime of the initial selection.
    LWDeferredCover *old = self.loader.requests.firstObject;
    /// A delayed event from the first visit cannot stop its successor.
    LWRemoteHandler previous = self.output.commandHandler;
    XCTAssertNotNil(previous);
    XCTAssertNotNil(old.reply);
    if (!previous || !old.reply) return;
    XCTAssertEqualObjects(self.output.nowPlayingInfo[MPMediaItemPropertyTitle], self.first.titleText);
    XCTAssertEqualObjects(self.output.nowPlayingInfo[MPMediaItemPropertyArtist],
                          ([NSString stringWithFormat:@"%@ · %@", self.first.artistText, self.first.audienceText]));
    XCTAssertEqualObjects(self.output.nowPlayingInfo[MPNowPlayingInfoPropertyIsLiveStream], @YES);
    self.second.artistText = nil;
    [self.player requestIdentifier:self.second.channelId];
    XCTAssertTrue(old.canceled);
    XCTAssertEqualObjects(self.output.nowPlayingInfo[MPMediaItemPropertyArtist], self.second.audienceText);
    XCTAssertNil(self.output.nowPlayingInfo[MPMediaItemPropertyArtwork]);
    XCTAssertEqualObjects(self.loader.requests.lastObject.source, self.second.original);
    self.loader.requests.lastObject.reply(LWTestCover(LWSecondEdge));
    old.reply(LWTestCover(LWFirstEdge));
    /// A stale response must not change the dimensions or the size callback of this item.
    MPMediaItemArtwork *cover = self.output.nowPlayingInfo[MPMediaItemPropertyArtwork];
    XCTAssertEqual(cover.bounds.size.width, LWSecondEdge);
    /// A smaller size request must be served from the decoded bitmap alone.
    UIImage *thumbnail = [cover imageWithSize:CGSizeMake(LWFirstEdge, LWFirstEdge)];
    XCTAssertNotNil(thumbnail);
    XCTAssertEqual(self.loader.requests.count, 2U);
    XCTAssertEqualObjects(self.output.nowPlayingInfo[MPMediaItemPropertyTitle], self.second.titleText);
    [self.player requestIdentifier:self.first.channelId];
    XCTAssertNil(self.output.nowPlayingInfo[MPMediaItemPropertyArtwork]);
    old.reply(LWTestCover(LWFirstEdge));
    XCTAssertNil(self.output.nowPlayingInfo[MPMediaItemPropertyArtwork]);
    XCTAssertEqual(previous(LWRemoteStop), MPRemoteCommandHandlerStatusNoActionableNowPlayingItem);
    XCTAssertEqual(self.player.currentChannel, self.first);
}

/// A refresh may replace both URLs while the same channel object and stream remain in use.
- (void)testRefreshReplacesArtworkAndRetriesOnlyAfterFailure {
    self.first.thumbnail = self.first.original;
    [self.player requestIdentifier:self.first.channelId];
    /// A duplicate fallback must not start another transfer after failure.
    LWDeferredCover *initial = self.loader.requests.firstObject;
    XCTAssertNotNil(initial.reply);
    if (!initial.reply) return;
    initial.reply(nil);
    [self.player publishPlayback];
    XCTAssertEqual(self.loader.requests.count, 1U);
    [self.catalog publish];
    XCTAssertEqual(self.loader.requests.count, 2U);
    /// The old URL must lose authority before its response arrives.
    LWDeferredCover *retry = self.loader.requests.lastObject;
    self.first.original = self.second.original;
    self.first.titleText = nil;
    self.first.artistText = nil;
    [self.catalog publish];
    XCTAssertTrue(retry.canceled);
    retry.reply(nil);
    XCTAssertEqual(self.loader.requests.count, 3U);
    XCTAssertEqualObjects(self.output.nowPlayingInfo[MPMediaItemPropertyTitle], self.first.channelId);
    XCTAssertEqualObjects(self.output.nowPlayingInfo[MPMediaItemPropertyArtist], self.first.audienceText);
    self.loader.requests.lastObject.reply(LWTestCover(LWSecondEdge));
    [self.catalog publish];
    XCTAssertEqual(self.loader.requests.count, 3U);
    XCTAssertNotNil(self.output.nowPlayingInfo[MPMediaItemPropertyArtwork]);
    XCTAssertEqual(self.player.attempts, 1U);
}

/// A cached thumbnail must not mask a replacement URL after the first original succeeded.
- (void)testRefreshLoadsNewOriginalOnceWithUnchangedCachedThumbnail {
    self.first.thumbnail = [self.first.original URLByAppendingPathComponent:NSUUID.UUID.UUIDString];
    XCTAssertTrue([self.player requestIdentifier:self.first.channelId]);
    /// Keep the first delivery available to simulate a late callback after replacement.
    LWDeferredCover *initial = self.loader.requests.firstObject;
    XCTAssertEqualObjects(initial.source, self.first.original);
    XCTAssertNotNil(initial.reply);
    if (!initial.reply) return;
    initial.reply(LWTestCover(LWFirstEdge));
    /// Establish a successful publication before the catalog caches the thumbnail.
    MPMediaItemArtwork *cover = self.output.nowPlayingInfo[MPMediaItemPropertyArtwork];
    XCTAssertEqual(cover.bounds.size.width, LWFirstEdge);
    self.loader.previews = @{self.first.thumbnail: LWTestCover(LWFirstEdge)};
    self.first.original = self.second.original;
    [self.catalog publish];
    [self.catalog publish];
    XCTAssertEqual(self.loader.requests.count, 2U);
    if (self.loader.requests.count != 2) return;
    /// A second catalog publication must keep the same pending request for the new URL.
    LWDeferredCover *replacement = self.loader.requests.lastObject;
    XCTAssertEqualObjects(replacement.source, self.first.original);
    XCTAssertFalse(replacement.canceled);
    XCTAssertNotNil(replacement.reply);
    if (!replacement.reply) return;
    replacement.reply(LWTestCover(LWSecondEdge));
    initial.reply(LWTestCover(LWFirstEdge));
    [self.catalog publish];
    cover = self.output.nowPlayingInfo[MPMediaItemPropertyArtwork];
    XCTAssertEqual(cover.bounds.size.width, LWSecondEdge);
    XCTAssertEqual(self.loader.requests.count, 2U);
}

/// A synchronous primary failure must leave the fallback attached and cancellable.
- (void)testStopCancelsFallbackAndRejectsLateDelivery {
    self.loader.failedSource = self.first.original;
    self.first.thumbnail = self.second.original;
    [self.player requestIdentifier:self.first.channelId];
    /// Keep the pending thumbnail and command past Stop.
    LWDeferredCover *fallback = self.loader.requests.lastObject;
    /// The retained event exercises the handler after the system target is gone.
    LWRemoteHandler stale = self.output.commandHandler;
    XCTAssertNotNil(stale);
    XCTAssertNotNil(fallback.reply);
    if (!stale || !fallback.reply) return;
    XCTAssertEqualObjects(fallback.source, self.first.thumbnail);
    XCTAssertEqual([self send:LWRemoteStop], MPRemoteCommandHandlerStatusSuccess);
    XCTAssertTrue(self.player.latest.closed);
    XCTAssertTrue(fallback.canceled);
    XCTAssertNil(self.player.currentChannel);
    XCTAssertNil(self.output.commandHandler);
    XCTAssertEqual(self.output.enabledCommands, 0U);
    fallback.reply(LWTestCover(LWFirstEdge));
    XCTAssertEqual(stale(LWRemotePlay), MPRemoteCommandHandlerStatusNoActionableNowPlayingItem);
    XCTAssertNil(self.output.nowPlayingInfo);
    XCTAssertEqual(self.player.attempts, 1U);
}

/// A cached image serves a midstream attachment. Going offline clears all published fields.
- (void)testAttachmentBorrowsCatalogImageAndOfflineClearsIt {
    self.binding = nil;
    [self.player requestIdentifier:self.first.channelId];
    self.player.latest.statusHandler(LWAudioStreamStatusPlaying, nil);
    self.first.thumbnail = self.second.original;
    self.loader.previews = @{self.first.thumbnail: LWTestCover(LWSecondEdge)};
    self.binding = [[LWNowPlaying alloc] initWithPlayer:self.player output:self.output loader:self.loader];
    XCTAssertEqual(self.loader.requests.count, 0U);
    XCTAssertEqualObjects(self.output.nowPlayingInfo[MPNowPlayingInfoPropertyPlaybackRate], @1);
    /// A metadata refresh must keep the same artwork object across a local pause.
    MPMediaItemArtwork *cover = self.output.nowPlayingInfo[MPMediaItemPropertyArtwork];
    XCTAssertNotNil(cover);
    [self.player pause];
    XCTAssertEqual(self.output.nowPlayingInfo[MPMediaItemPropertyArtwork], cover);
    self.catalog.channels = @[self.second];
    [self.catalog publish];
    XCTAssertNil(self.output.nowPlayingInfo);
    XCTAssertNil(self.output.commandHandler);
    XCTAssertEqual(self.output.enabledCommands, 0U);
}

/// Releasing a binding revokes queued events without interrupting playback or retaining the observer.
- (void)testReleaseDetachesWithoutStoppingPlayer {
    [self.player requestIdentifier:self.first.channelId];
    /// A command center can still hold an event after the scene drops its owner.
    LWRemoteHandler stale = self.output.commandHandler;
    XCTAssertNotNil(stale);
    if (!stale) return;
    /// Read the strong ivar directly so a getter's autorelease cannot delay teardown.
    __weak LWNowPlaying *observer = _binding;
    self.binding = nil;
    XCTAssertNil(observer);
    XCTAssertNil(self.output.commandHandler);
    XCTAssertNil(self.output.nowPlayingInfo);
    XCTAssertTrue(self.loader.requests.firstObject.canceled);
    XCTAssertEqual(stale(LWRemoteStop), MPRemoteCommandHandlerStatusNoActionableNowPlayingItem);
    self.player.latest.statusHandler(LWAudioStreamStatusPlaying, nil);
    XCTAssertEqual(self.player.status, LWPlayerStatusPlaying);
    XCTAssertNil(self.output.nowPlayingInfo);
}
@end

@interface LWUserManager (FavoriteFixture)
/// Returns an independent manager without reading a stored session.
- (instancetype)initSingleton;
@end

/// Detached listeners implemented in `LWAnnouncementTests.m`.
@interface LWAnnouncementListener : PFUser
/// Subscriptions as if loaded from the server.
@property (nonatomic, copy) NSArray<NSString *> *loaded;
@end
@interface LWAnnouncementUsers : LWUserManager
/// Owner of the favorites.
@property (nonatomic, strong) LWAnnouncementListener *listener;
@end

/// Holds the playlist check of a replacement until the test answers it.
@interface LWFavoritePlayer : LWNowPlayingPlayer
/// Latest unanswered check.
@property (nonatomic, copy) void (^reply)(NSURL *address);
@end
@implementation LWFavoritePlayer
- (NSURLSessionDataTask *)resolvePlaylist:(NSURL *)url completion:(void (^)(NSURL *))completion {
    self.reply = completion;
    return nil;
}
@end

/// Next and Previous on an in-memory catalog, listener and player. No test reaches the system or a server.
@interface LWFavoriteCommandTests : XCTestCase
/// Four live podcasts in the order of the catalog.
@property (nonatomic, copy) NSArray<LWNowPlayingChannel *> *shows;
@property (nonatomic, strong) LWNowPlayingCatalog *catalog;
@property (nonatomic, strong) LWAnnouncementUsers *users;
@property (nonatomic, strong) LWPodcastFavorites *favorites;
@property (nonatomic, strong) LWFavoritePlayer *player;
@property (nonatomic, strong) LWRecordingOutput *output;
@property (nonatomic, strong) LWNowPlaying *binding;
@end

@implementation LWFavoriteCommandTests

- (void)setUp {
    [super setUp];
    self.shows = @[LWNowPlayingChannel.broadcast, LWNowPlayingChannel.broadcast, LWNowPlayingChannel.broadcast, LWNowPlayingChannel.broadcast];
    self.catalog = [[LWNowPlayingCatalog alloc] initSingleton];
    self.catalog.channels = self.shows;
    self.users = [[LWAnnouncementUsers alloc] initSingleton];
    self.users.listener = [[LWAnnouncementListener alloc] initWithClassName:PFUser.parseClassName];
    self.favorites = [[LWPodcastFavorites alloc] initWithUsers:self.users defaults:nil];
    NSString *suite = NSUUID.UUID.UUIDString;
    NSUserDefaults *defaults = [[NSUserDefaults alloc] initWithSuiteName:suite];
    [self addTeardownBlock:^{ [defaults removePersistentDomainForName:suite]; }];
    self.player = [[LWFavoritePlayer alloc] initWithCatalog:self.catalog defaults:defaults];
    self.player.favorites = self.favorites;
    LWNowPlayingLoader *loader = LWNowPlayingLoader.new;
    loader.requests = NSMutableArray.new;
    self.output = LWRecordingOutput.new;
    self.binding = [[LWNowPlaying alloc] initWithPlayer:self.player output:self.output loader:loader];
}

- (void)tearDown {
    self.binding = nil;
    [self.player stop];
    self.player = nil;
    [super tearDown];
}

/**
 Replaces the selection as the server would.
 @param shows New favorites in any order.
 */
- (void)follow:(NSArray<LWNowPlayingChannel *> *)shows {
    self.users.listener.loaded = [shows valueForKey:@"channelId"];
    [self.favorites reload];
}

/**
 Starts a podcast and reports its audio.
 @param show Playable podcast from the catalog.
 */
- (void)play:(LWNowPlayingChannel *)show {
    [self.player requestIdentifier:show.channelId];
    self.player.latest.statusHandler(LWAudioStreamStatusPlaying, nil);
}

/**
 Reports a changed state the way the catalog does.
 @param state New broadcast state.
 @param show Podcast from the catalog.
 */
- (void)report:(LWChannelState)state show:(LWNowPlayingChannel *)show {
    show.phase = state;
    [NSNotificationCenter.defaultCenter postNotificationName:LWPushNotificationChannelStateUpdated object:self.catalog userInfo:@{
        kUserInfoChannelIdKey: show.channelId, kUserInfoChannelStateKey: [LWChannel stateStringForChannelState:state]
    }];
}

/// Expects both directions or neither.
- (void)assertOffered:(BOOL)offered {
    LWRemoteCommands both = LWRemoteNext | LWRemotePrevious;
    XCTAssertEqual(self.output.enabledCommands & both, offered ? both : 0U);
}

/// The order of the catalog decides, not the order in which podcasts were followed.
- (void)testBothDirectionsFollowTheCatalogAndWrap {
    [self follow:@[self.shows[3], self.shows[0], self.shows[2]]];
    [self play:self.shows[0]];
    XCTAssertEqual(self.output.enabledCommands, LWRemotePause | LWRemoteToggle | LWRemoteNext | LWRemotePrevious);
    for (NSNumber *index in @[@2, @3, @0]) {
        XCTAssertEqual(self.output.commandHandler(LWRemoteNext), MPRemoteCommandHandlerStatusSuccess);
        XCTAssertEqual(self.player.currentChannel, self.shows[index.unsignedIntegerValue]);
        XCTAssertEqual(self.output.enabledCommands, LWRemoteStop | LWRemoteNext | LWRemotePrevious);
        self.player.latest.statusHandler(LWAudioStreamStatusPlaying, nil);
    }
    for (NSNumber *index in @[@3, @2, @0]) {
        XCTAssertEqual(self.output.commandHandler(LWRemotePrevious), MPRemoteCommandHandlerStatusSuccess);
        XCTAssertEqual(self.player.currentChannel, self.shows[index.unsignedIntegerValue]);
        self.player.latest.statusHandler(LWAudioStreamStatusPlaying, nil);
    }
}

/// A podcast outside the favorites has no place among them.
- (void)testOtherPodcastEntersAtEitherEnd {
    [self follow:@[self.shows[0], self.shows[1], self.shows[3]]];
    [self play:self.shows[2]];
    XCTAssertEqual(self.output.commandHandler(LWRemoteNext), MPRemoteCommandHandlerStatusSuccess);
    XCTAssertEqual(self.player.currentChannel, self.shows[0]);
    [self play:self.shows[2]];
    XCTAssertEqual(self.output.commandHandler(LWRemotePrevious), MPRemoteCommandHandlerStatusSuccess);
    XCTAssertEqual(self.player.currentChannel, self.shows[3]);
}

/// Each source of change reaches the buttons without a transition of the player.
- (void)testAvailabilityFollowsFavoritesStatesAndCatalog {
    [self play:self.shows[0]];
    [self assertOffered:NO];
    [self follow:@[self.shows[0]]];
    [self assertOffered:NO];
    [self follow:@[self.shows[0], self.shows[1]]];
    [self assertOffered:YES];
    [self report:LWChannelStateOffline show:self.shows[1]];
    [self assertOffered:NO];
    [self report:LWChannelStatePreshow show:self.shows[1]];
    [self assertOffered:YES];
    /// A push without a catalog revokes the podcast before the catalog knows.
    [NSNotificationCenter.defaultCenter postNotificationName:LWPushNotificationChannelStateUpdated object:nil userInfo:@{
        kUserInfoChannelIdKey: self.shows[1].channelId,
        kUserInfoChannelStateKey: [LWChannel stateStringForChannelState:LWChannelStateOffline]
    }];
    [self assertOffered:NO];
    [self.catalog publish];
    [self assertOffered:YES];
    self.catalog.channels = @[self.shows[0], self.shows[2]];
    [self.catalog publish];
    [self assertOffered:NO];
    [self.player stop];
    XCTAssertEqual(self.output.enabledCommands, 0U);
}

/// The state can change between the press and its delivery.
- (void)testLateCommandNeverOpensAnUnplayablePodcast {
    [self follow:@[self.shows[0], self.shows[1], self.shows[2]]];
    [self play:self.shows[0]];
    self.shows[1].address = nil;
    XCTAssertEqual(self.output.commandHandler(LWRemoteNext), MPRemoteCommandHandlerStatusSuccess);
    XCTAssertEqual(self.player.currentChannel, self.shows[2]);
    [self play:self.shows[0]];
    self.shows[2].phase = LWChannelStateOffline;
    NSUInteger attempts = self.player.attempts;
    XCTAssertEqual(self.output.commandHandler(LWRemotePrevious), MPRemoteCommandHandlerStatusCommandFailed);
    XCTAssertEqual(self.player.currentChannel, self.shows[0]);
    XCTAssertEqual(self.player.status, LWPlayerStatusPlaying);
    XCTAssertEqual(self.player.attempts, attempts);
}

/// Another registration of the playing podcast is not another podcast.
- (void)testRegistrationsOfOnePodcastCountOnce {
    LWPodcastCard *card = [[LWPodcastCard alloc] initWithMembers:@[self.shows[0], self.shows[1]] identifier:self.shows[0].channelId];
    self.catalog.channels = @[card, self.shows[2]];
    [self follow:@[self.shows[0]]];
    [self play:self.shows[1]];
    [self assertOffered:NO];
    [self follow:@[self.shows[0], self.shows[2]]];
    [self assertOffered:YES];
    XCTAssertEqual(self.output.commandHandler(LWRemoteNext), MPRemoteCommandHandlerStatusSuccess);
    XCTAssertEqual(self.player.currentChannel, self.shows[2]);
    XCTAssertEqual(self.output.commandHandler(LWRemoteNext), MPRemoteCommandHandlerStatusSuccess);
    XCTAssertTrue([card.members containsObject:self.player.currentChannel]);
}

/// A paused broadcast and a lost connection leave the way to the other favorites open.
- (void)testPauseAndFailureKeepBothDirections {
    [self follow:@[self.shows[0], self.shows[1]]];
    [self play:self.shows[0]];
    [self.player pause];
    XCTAssertEqual(self.output.enabledCommands, LWRemotePlay | LWRemoteToggle | LWRemoteNext | LWRemotePrevious);
    XCTAssertEqual(self.output.commandHandler(LWRemoteNext), MPRemoteCommandHandlerStatusSuccess);
    self.player.latest.statusHandler(LWAudioStreamStatusFailed, nil);
    XCTAssertEqual(self.player.currentChannel, self.shows[1]);
    XCTAssertEqual(self.player.status, LWPlayerStatusEnded);
    [self assertOffered:YES];
}

/// The current broadcast plays on during the check of a playlist. A second press goes one further.
- (void)testPlaylistKeepsThePodcastUntilItsStreamIsKnown {
    [self follow:@[self.shows[0], self.shows[1], self.shows[2]]];
    [self play:self.shows[0]];
    self.shows[1].address = [NSURL URLWithString:@"https://example.invalid/live.m3u"];
    XCTAssertEqual(self.output.commandHandler(LWRemoteNext), MPRemoteCommandHandlerStatusSuccess);
    XCTAssertEqual(self.player.currentChannel, self.shows[0]);
    XCTAssertEqual(self.player.status, LWPlayerStatusPlaying);
    XCTAssertNotNil(self.player.reply);
    if (!self.player.reply) return;
    self.player.reply(nil);
    XCTAssertEqual(self.player.currentChannel, self.shows[0]);
    XCTAssertEqual(self.player.status, LWPlayerStatusPlaying);
    [self assertOffered:YES];
    XCTAssertEqual(self.output.commandHandler(LWRemoteNext), MPRemoteCommandHandlerStatusSuccess);
    XCTAssertEqual(self.output.commandHandler(LWRemoteNext), MPRemoteCommandHandlerStatusSuccess);
    XCTAssertEqual(self.player.currentChannel, self.shows[2]);
}

/// Only a different text is handed to the system again.
- (void)testSecondLineFollowsListenersCreatorAndLanguage {
    LWNowPlayingChannel *show = self.shows[0];
    show.audience = 123;
    [self play:show];
    NSString *detail = self.output.nowPlayingInfo[MPMediaItemPropertyArtist];
    XCTAssertEqualObjects(detail, ([NSString stringWithFormat:@"%@ · %@", show.artistText, show.audienceText]));
    XCTAssertTrue([detail containsString:@"123"]);
    NSUInteger publications = self.output.publications;
    [NSNotificationCenter.defaultCenter postNotificationName:LWAppLanguageDidChangeNotification object:nil];
    [self follow:@[show, self.shows[1]]];
    XCTAssertEqual(self.output.publications, publications);
    show.audience = 124;
    [NSNotificationCenter.defaultCenter postNotificationName:LWPushNotificationChannelListenerCountUpdated object:nil
                                                    userInfo:@{kUserInfoChannelIdKey: show.channelId, kUserInfoListenerCountKey: @124}];
    XCTAssertTrue([self.output.nowPlayingInfo[MPMediaItemPropertyArtist] containsString:@"124"]);
    XCTAssertEqual(self.output.publications, publications + 1);
    /// The next publication reads the text again, which a new language would have changed.
    show.artistText = nil;
    [NSNotificationCenter.defaultCenter postNotificationName:LWAppLanguageDidChangeNotification object:nil];
    XCTAssertEqualObjects(self.output.nowPlayingInfo[MPMediaItemPropertyArtist], show.audienceText);
}
@end

/// Bound waits for worker callbacks without relying on playback timing.
static const NSTimeInterval LWAudioCallbackTimeout = 5;

/// Distinguish the two directions of the same system selector in the call record.
static NSString *const LWTestActivate = @"activate";
/// Release is valid only after the device accepted activation.
static NSString *const LWTestDeactivate = @"deactivate";

/// A one-port route exposes the same identity before and after an input-only change.
@interface LWTestAudioRoute : NSObject
/// Unique for each synthetic device, including two wireless outputs of the same kind.
@property (nonatomic, copy) NSString *UID;
@end
@implementation LWTestAudioRoute
/// Returns the only port in this route without creating any hardware description.
- (NSArray *)outputs { return @[self]; }
@end

/// The system's context classes have unavailable initializers. Supply only their read-only values.
@interface LWTestAudioContext : NSObject
/// App or system deactivation source. Unused for recommendations.
@property (nonatomic) NSInteger source;
/// Interruption reason, defaulting to a competing session.
@property (nonatomic) AVAudioSessionInterruptionReason reason;
/// The recommendation alone never grants permission to start audio.
@property (nonatomic) NSInteger recommendation;
@end
@implementation LWTestAudioContext
/// Returns the reason on this same fixture for system deactivations.
- (instancetype)interruptionContext { return self; }
@end

/// A detached session records the worker's calls and sends events through a private center.
@interface LWTestAudioDevice : NSObject <LWPlaybackAudioDevice>
/// Only this test's adapter observes the fixture.
@property (nonatomic, strong) NSNotificationCenter *center;
/// A route change may leave this output intact or replace it.
@property (nonatomic, strong) LWTestAudioRoute *route;
/// Ordered calls distinguish a configuration failure from an attempted activation.
@property (nonatomic, strong) NSMutableArray<NSString *> *calls;
/// True only if configuration used the playback category and the shared long-form output.
@property (nonatomic) BOOL configured;
/// False until the adapter requests protection against a route disconnect.
@property (nonatomic) BOOL prefersInterruption;
/// Activation must not use the release-only notification option.
@property (nonatomic) AVAudioSessionSetActiveOptions activationOptions;
/// Records the final release request, initially zero.
@property (nonatomic) AVAudioSessionSetActiveOptions releaseOptions;
/// The selected operation fails with the supplied error. All calls succeed by default.
@property (nonatomic, copy) NSString *failingCall;
/// Tests verify that the exact underlying error reaches the caller.
@property (nonatomic, strong) NSError *failure;
/// Optional event injected on the worker between the first configuration call and activation.
@property (nonatomic, copy) dispatch_block_t duringConfiguration;
/// Optional event injected on the worker before the device reports success or failure.
@property (nonatomic, copy) void (^duringActivation)(LWTestAudioDevice *device);
/// Optional suspension point on the notification thread before it sees the current output.
@property (nonatomic, copy) dispatch_block_t readingRoute;
/// Optional decoder whose last stop must precede the worker's deactivation.
@property (nonatomic, strong) LWNowPlayingStream *decoder;
/// Remains false unless a release arrives while the decoder could still render.
@property (nonatomic) BOOL releasedWhilePlaying;
/// Signals teardown when the adapter itself no longer exists.
@property (nonatomic, strong) XCTestExpectation *released;
@end

@implementation LWTestAudioDevice
/// Returns a device with private notifications, a connected output and an empty call history.
+ (instancetype)fixture {
    /// A unique route lets independent tests simulate headphone loss without shared state.
    LWTestAudioDevice *device = self.new;
    device.center = NSNotificationCenter.new;
    device.calls = NSMutableArray.new;
    device.route = LWTestAudioRoute.new;
    device.route.UID = NSUUID.UUID.UUIDString;
    return device;
}

/// Returns a synthetic route with the selectors used for output identity checks.
- (AVAudioSessionRouteDescription *)currentRoute {
    if (self.readingRoute) self.readingRoute();
    return (id)self.route;
}

/**
 Record a system call without using the process session.
 @param selector Operation name, including a separate entry for deactivation.
 @param error Destination for a configured failure.
 @returns Whether this operation should succeed.
 */
- (BOOL)record:(NSString *)selector error:(NSError **)error {
    [self.calls addObject:selector];
    if (![self.failingCall isEqual:selector]) return YES;
    if (error) *error = self.failure;
    return NO;
}

- (BOOL)setCategory:(AVAudioSessionCategory)category mode:(AVAudioSessionMode)mode
 routeSharingPolicy:(AVAudioSessionRouteSharingPolicy)policy options:(AVAudioSessionCategoryOptions)options error:(NSError **)error {
    self.configured = [category isEqual:AVAudioSessionCategoryPlayback] && [mode isEqual:AVAudioSessionModeDefault] &&
        policy == AVAudioSessionRouteSharingPolicyLongFormAudio && options == 0 && !NSThread.isMainThread;
    if (self.duringConfiguration) self.duringConfiguration();
    return [self record:NSStringFromSelector(_cmd) error:error];
}

- (BOOL)setPrefersInterruptionOnRouteDisconnect:(BOOL)preferred error:(NSError **)error {
    self.prefersInterruption = preferred;
    return [self record:NSStringFromSelector(_cmd) error:error];
}

- (BOOL)setActive:(BOOL)active withOptions:(AVAudioSessionSetActiveOptions)options error:(NSError **)error {
    if (active) {
        self.activationOptions = options;
        if (self.duringActivation) self.duringActivation(self);
    } else {
        if (self.decoder && !self.decoder.closed) self.releasedWhilePlaying = YES;
        self.releaseOptions = options;
    }
    /// A release completes only after the recorded call becomes observable.
    BOOL success = [self record:active ? LWTestActivate : LWTestDeactivate error:error];
    if (!active) [self.released fulfill];
    return success;
}

/**
 Post a change from the previous output to the route currently exposed by this device.
 @param reason System route change reason, including connection and removal.
 @param previous Synthetic previous output, or `nil` to simulate missing route details.
 */
- (void)changeRoute:(AVAudioSessionRouteChangeReason)reason previous:(LWTestAudioRoute *)previous {
    /// Omit a missing previous route just as a partial system payload would.
    NSMutableDictionary *info = [@{AVAudioSessionRouteChangeReasonKey: @(reason)} mutableCopy];
    info[AVAudioSessionRouteChangePreviousRouteKey] = previous;
    [self.center postNotificationName:AVAudioSessionRouteChangeNotification object:self userInfo:info];
}

/**
 Send the platform's actual notification shape through the private center.
 @param reason A system interruption or route disconnect.
 */
- (void)interrupt:(AVAudioSessionInterruptionReason)reason {
    if (@available(iOS 27.0, *)) {
        /// An interruption comes from the system even if the app later stops explicitly.
        LWTestAudioContext *context = LWTestAudioContext.new;
        context.source = AVAudioSessionDeactivationSourceSystem;
        context.reason = reason;
        [self.center postNotificationName:AVAudioSessionDidBecomeInactiveNotification object:self
                                userInfo:@{AVAudioSessionDeactivationContextKey: context}];
    } else {
        [self.center postNotificationName:AVAudioSessionInterruptionNotification object:self
                                userInfo:@{AVAudioSessionInterruptionTypeKey: @(AVAudioSessionInterruptionTypeBegan),
                                           AVAudioSessionInterruptionReasonKey: @(reason)}];
    }
}

/**
 Deliver a recommendation independently of the notification that interrupted playback.
 @param resume Whether the system suggests resuming the interrupted selection.
 */
- (void)recommendResume:(BOOL)resume {
    if (@available(iOS 27.0, *)) {
        /// The context contains no playback identity and can arrive after Stop.
        LWTestAudioContext *context = LWTestAudioContext.new;
        context.recommendation = resume ? AVAudioSessionResumptionRecommendationShouldResume : AVAudioSessionResumptionRecommendationShouldNotResume;
        [self.center postNotificationName:AVAudioSessionResumptionRecommendationNotification object:self
                                userInfo:@{AVAudioSessionResumptionContextKey: context}];
    } else {
        [self.center postNotificationName:AVAudioSessionInterruptionNotification object:self
                                userInfo:@{AVAudioSessionInterruptionTypeKey: @(AVAudioSessionInterruptionTypeEnded),
                                           AVAudioSessionInterruptionOptionKey: @(resume ? AVAudioSessionInterruptionOptionShouldResume : 0)}];
    }
}
@end

/// Both the player and adapter tests can control the same route and serial worker boundaries.
@interface LWAudioTestCase : XCTestCase {
    /// The teardown test releases this reference directly to avoid an autoreleased getter.
    LWPlaybackAudioSession *_audio;
}
/// Each test owns a fresh device and notification center.
@property (nonatomic, strong) LWTestAudioDevice *device;
/// Strong ownership ends explicitly in the teardown test.
@property (nonatomic, strong) LWPlaybackAudioSession *audio;
@end

@implementation LWAudioTestCase
@synthesize audio = _audio;

/// Use the serial session worker to put a marker behind all earlier activation callbacks.
- (void)drainActivationCallbacks {
    /// A successfully delivered marker proves the main queue had a chance to process the start.
    XCTestExpectation *drained = [self expectationWithDescription:@"First activation reached the main queue"];
    /// This separate sender shares no routes or observers with the device under test.
    LWPlaybackAudioSession *marker = [[LWPlaybackAudioSession alloc] initWithDevice:LWTestAudioDevice.new
        center:NSNotificationCenter.new eventHandler:^(LWPlaybackAudioEvent event) {}];
    [marker activateForPlayback:^(NSError *error) {
        XCTAssertNil(error);
        [drained fulfill];
    }];
    [self waitForExpectations:@[drained] timeout:LWAudioCallbackTimeout];
    [marker stopWithCompletion:nil];
}

/**
 Run the main thread while a secondary thread is inside `currentRoute`. Only the two fixture
 workers use semaphores. The main thread keeps processing callbacks through XCTest.
 @param lost Whether the previous output differs from the current one.
 @param start Optional main-thread request to enter the device's activation call before inspection.
 @param change Optional selection change while the worker is inside `setActive:` and before route inspection.
 @param action Main-thread requests to issue before the device reveals its route.
 */
- (void)inspectOutputLoss:(BOOL)lost startPlayback:(dispatch_block_t)start duringActivation:(dispatch_block_t)change
            whileChecking:(dispatch_block_t)action {
    /// A missing adapter cannot enter the getter. Report the missing injection without timing out.
    if (!self.device) {
        XCTFail(@"The player did not request its audio device");
        return;
    }
    /// A different port identity models removal even if both devices have the same type.
    LWTestAudioRoute *previous = LWTestAudioRoute.new;
    previous.UID = lost ? NSUUID.UUID.UUIDString : self.device.route.UID;
    /// The first activation cannot return before the route observer has entered the getter.
    dispatch_semaphore_t entered = dispatch_semaphore_create(0);
    /// The notification thread cannot finish the comparison until the main thread permits it.
    dispatch_semaphore_t proceed = dispatch_semaphore_create(0);
    /// Bound both waits so a regression reports a failure instead of hanging the suite.
    int64_t limit = (int64_t)(LWAudioCallbackTimeout * NSEC_PER_SEC);
    /// Signal the main thread independently of the activation worker.
    XCTestExpectation *reading = [self expectationWithDescription:@"Reading current output"];
    /// Queue behind any callback the observer posts to the main thread.
    XCTestExpectation *delivered = [self expectationWithDescription:@"Route notification returned"];
    /// Check worker timeouts on the main thread after each worker has returned.
    __block BOOL routeTimedOut = NO;
    /// Only the initial activation waits for a route notification to enter the getter.
    __block BOOL activationTimedOut = NO;
    self.device.readingRoute = ^{
        [reading fulfill];
        dispatch_semaphore_signal(entered);
        routeTimedOut = dispatch_semaphore_wait(proceed, dispatch_time(DISPATCH_TIME_NOW, limit)) != 0;
    };
    if (start) {
        /// This variant checks a call already inside `setActive:` when route inspection begins.
        XCTestExpectation *activating = [self expectationWithDescription:@"Entered activation before the route change"];
        self.device.duringActivation = ^(LWTestAudioDevice *device) {
            [activating fulfill];
            activationTimedOut = dispatch_semaphore_wait(entered, dispatch_time(DISPATCH_TIME_NOW, limit)) != 0;
        };
        start();
        [self waitForExpectations:@[activating] timeout:LWAudioCallbackTimeout];
        if (change) change();
    }
    /// The posting thread holds no reference to the adapter.
    LWTestAudioDevice *device = self.device;
    /// Match the test thread that releases the route getter, including in the hostless runner.
    qos_class_t priority = qos_class_self();
    dispatch_async(dispatch_get_global_queue(priority == QOS_CLASS_UNSPECIFIED ? QOS_CLASS_DEFAULT : priority, 0), ^{
        [device changeRoute:AVAudioSessionRouteChangeReasonOldDeviceUnavailable previous:previous];
        dispatch_async(dispatch_get_main_queue(), ^{ [delivered fulfill]; });
    });
    [self waitForExpectations:@[reading] timeout:LWAudioCallbackTimeout];
    if (start) {
        [self drainActivationCallbacks];
        /// The replacement may activate as soon as the route observer returns.
        self.device.duringActivation = nil;
    }
    XCTAssertFalse(activationTimedOut);
    action();
    dispatch_semaphore_signal(proceed);
    [self waitForExpectations:@[delivered] timeout:LWAudioCallbackTimeout];
    XCTAssertFalse(routeTimedOut);
    self.device.readingRoute = nil;
}

/**
 Inspect the route without switching selections during activation.
 @param lost Whether the device reports that its output disappeared.
 @param start Optional adapter completion. With `nil`, the caller already observes the route.
 @param action Requests to issue while the getter is suspended.
 */
- (void)inspectOutputLoss:(BOOL)lost starting:(LWPlaybackAudioCompletion)start whileChecking:(dispatch_block_t)action {
    /// A player test can already have an active session when it requests inspection.
    dispatch_block_t activate = nil;
    if (start) activate = ^{ [self.audio activateForPlayback:start]; };
    [self inspectOutputLoss:lost startPlayback:activate duringActivation:nil whileChecking:action];
}
@end

/// A delayed playlist can arrive after a direct selection, a disconnect or a media services reset.
static NSString *const LWFixturePlaylist = @"https://example.invalid/next.m3u";

/// The real player and adapter share only this test's device, stream and playlist callbacks.
@interface LWLiveAudioPlayer : LWNowPlayingPlayer
/// The player creates its adapter before the first catalog request.
@property (nonatomic, strong) LWTestAudioDevice *device;
/// Hold a response even if the player has already withdrawn the request.
@property (nonatomic, copy) void (^reply)(NSURL *address);
@end

@implementation LWLiveAudioPlayer
/**
 Bind the production event handler to a detached device.
 @param handler The player's main-thread interruption and output loss handler.
 @returns The real activation worker with private notifications.
 */
- (LWPlaybackAudioSession *)audioSessionWithHandler:(LWPlaybackAudioEventHandler)handler {
    _device = LWTestAudioDevice.fixture;
    return [[LWPlaybackAudioSession alloc] initWithDevice:_device center:_device.center eventHandler:handler];
}

/// Keep the latest decoder visible to the device even after the player detaches it.
- (LWAudioStream *)streamForURL:(NSURL *)url {
    self.device.decoder = (LWNowPlayingStream *)[super streamForURL:url];
    return self.latest;
}

/**
 Defer resolution without creating a network task.
 @param url The catalog playlist under validation.
 @param completion Callback for a direct address or a failed lookup.
 @returns `nil` because the fixture owns only the callback.
 */
- (NSURLSessionDataTask *)resolvePlaylist:(NSURL *)url completion:(void (^)(NSURL *))completion {
    self.reply = completion;
    return nil;
}
@end

/// The scene's transport, audio policy and metadata binding run together without system centers.
@interface LWLiveAudioTests : LWAudioTestCase
/// Unfiltered publication source, initially containing both live podcasts.
@property (nonatomic, strong) LWNowPlayingCatalog *catalog;
/// The initial selection with mutable live and artwork addresses.
@property (nonatomic, strong) LWNowPlayingChannel *first;
/// An independent destination for switches and delayed playlist replies.
@property (nonatomic, strong) LWNowPlayingChannel *second;
/// All user actions and notifications reach this single player.
@property (nonatomic, strong) LWLiveAudioPlayer *player;
/// Records the exact actions and metadata available during each transition.
@property (nonatomic, strong) LWRecordingOutput *output;
/// Retains the binding for the lifetime of the test scene.
@property (nonatomic, strong) LWNowPlaying *binding;
@end

@implementation LWLiveAudioTests
/// Every test starts with an idle player and no audio or artwork transfers.
- (void)setUp {
    [super setUp];
    self.first = LWNowPlayingChannel.broadcast;
    self.second = LWNowPlayingChannel.broadcast;
    self.catalog = [[LWNowPlayingCatalog alloc] initSingleton];
    self.catalog.channels = @[self.first, self.second];
    /// A separate domain keeps the installation's mixer preferences untouched.
    NSUserDefaults *defaults = [[NSUserDefaults alloc] initWithSuiteName:NSUUID.UUID.UUIDString];
    self.player = [[LWLiveAudioPlayer alloc] initWithCatalog:self.catalog defaults:defaults];
    self.device = self.player.device;
    self.output = LWRecordingOutput.new;
    self.binding = [[LWNowPlaying alloc] initWithPlayer:self.player output:self.output loader:LWNowPlayingLoader.new];
}

/// Finish any pending activation and its matching release before checking I/O order.
- (void)tearDown {
    [self.player stop];
    self.binding = nil;
    self.player = nil;
    [self drainActivationCallbacks];
    XCTAssertFalse(self.device.releasedWhilePlaying);
    [super tearDown];
}

/**
 Simulate a command from the current lock screen, including while the decoder does not exist.
 @param command Single transport command enabled by the binding.
 */
- (void)sendCommand:(LWRemoteCommands)command {
    /// Stop can detach the handler during delivery.
    LWRemoteHandler handler = self.output.commandHandler;
    XCTAssertNotNil(handler);
    if (handler) XCTAssertEqual(handler(command), MPRemoteCommandHandlerStatusSuccess);
}

/// Return the first decoder after a successful activation and its initial playing callback.
- (LWNowPlayingStream *)playFirst {
    XCTAssertTrue([self.player requestIdentifier:self.first.channelId]);
    [self drainActivationCallbacks];
    /// This stream stays observable after a switch or interruption.
    LWNowPlayingStream *stream = self.player.latest;
    XCTAssertEqual(stream.starts, 1U);
    XCTAssertNotNil(stream.statusHandler);
    if (stream.statusHandler) stream.statusHandler(LWAudioStreamStatusPlaying, nil);
    XCTAssertEqual(self.player.status, LWPlayerStatusPlaying);
    return stream;
}

/// Browsing stays idle. Remote Stop revokes even a successful activation queued for delivery.
- (void)testStopBeforeActivationPreventsDecoderAndClearsMetadata {
    [self.catalog publish];
    XCTAssertTrue([self.player canPlayIdentifier:self.first.channelId]);
    XCTAssertEqual(self.device.calls.count, 0U);
    XCTAssertNil(self.output.commandHandler);
    /// A worker posts Stop ahead of its own success without waiting for the main thread.
    __weak LWLiveAudioTests *weakTest = self;
    self.device.duringActivation = ^(LWTestAudioDevice *device) {
        dispatch_async(dispatch_get_main_queue(), ^{ [weakTest sendCommand:LWRemoteStop]; });
    };
    [self.player requestIdentifier:self.first.channelId];
    XCTAssertEqual(self.player.status, LWPlayerStatusWaiting);
    XCTAssertEqual(self.output.enabledCommands, LWRemoteStop);
    XCTAssertEqualObjects(self.output.nowPlayingInfo[MPNowPlayingInfoPropertyPlaybackRate], @0);
    XCTAssertEqual(self.player.attempts, 0U);
    [self drainActivationCallbacks];
    XCTAssertNil(self.player.currentChannel);
    XCTAssertNil(self.output.commandHandler);
    XCTAssertNil(self.output.nowPlayingInfo);
    XCTAssertEqual(self.player.attempts, 0U);
    [self drainActivationCallbacks];
    XCTAssertEqualObjects(self.device.calls.lastObject, LWTestDeactivate);
}

/// Configuration failure exposes retry without opening a decoder or automatically reconnecting.
- (void)testActivationFailureNeedsExplicitRemoteRetry {
    self.device.failingCall = LWTestActivate;
    self.device.failure = [NSError errorWithDomain:NSOSStatusErrorDomain code:AVAudioSessionErrorCodeInsufficientPriority userInfo:nil];
    [self.player requestIdentifier:self.first.channelId];
    [self drainActivationCallbacks];
    XCTAssertEqual(self.player.attempts, 0U);
    XCTAssertEqual(self.player.status, LWPlayerStatusEnded);
    XCTAssertEqual(self.player.lastError, self.device.failure);
    XCTAssertEqual(self.player.currentChannel, self.first);
    XCTAssertFalse([self.device.calls containsObject:LWTestDeactivate]);
    self.device.failingCall = nil;
    [self sendCommand:LWRemotePlay];
    XCTAssertEqual(self.player.attempts, 0U);
    [self drainActivationCallbacks];
    XCTAssertNil(self.player.lastError);
    XCTAssertEqual(self.player.latest.starts, 1U);
}

/// Only the latest accepted address can start. Losing the selection before success leaves no audio.
- (void)testSwitchAndOfflineDuringActivationRevokeEarlierStarts {
    [self.player requestIdentifier:self.first.channelId];
    self.second.address = [NSURL URLWithString:LWReplacementStream];
    [self.player requestIdentifier:self.second.channelId];
    [self.player requestIdentifier:self.second.channelId];
    [self drainActivationCallbacks];
    XCTAssertEqual(self.player.attempts, 1U);
    XCTAssertEqualObjects(self.player.latest.url, self.second.address);
    XCTAssertEqualObjects(self.output.nowPlayingInfo[MPMediaItemPropertyTitle], self.second.titleText);
    [self.player stop];
    /// The worker waits inside its first system call until the main thread has withdrawn the podcast.
    __weak LWLiveAudioTests *weakTest = self;
    self.device.duringConfiguration = ^{
        dispatch_sync(dispatch_get_main_queue(), ^{
            weakTest.catalog.channels = @[weakTest.second];
            [weakTest.catalog publish];
        });
    };
    [self.player requestIdentifier:self.first.channelId];
    [self drainActivationCallbacks];
    XCTAssertNil(self.player.currentChannel);
    XCTAssertNil(self.output.nowPlayingInfo);
    XCTAssertEqual(self.player.attempts, 1U);
    /// The withdrawn start ends after its configuration, so it has nothing to release.
    XCTAssertEqualObjects(self.device.calls.lastObject, NSStringFromSelector(@selector(setCategory:mode:routeSharingPolicy:options:error:)));
    /// No session stays active: the last change of the activation is a release.
    NSPredicate *isActivation = [NSPredicate predicateWithFormat:@"SELF IN %@", @[LWTestActivate, LWTestDeactivate]];
    XCTAssertEqualObjects([self.device.calls filteredArrayUsingPredicate:isActivation].lastObject, LWTestDeactivate);
}

/// A catalog refresh on return preserves the connection. Pause and a stream failure each relinquish it.
- (void)testRefreshKeepsStreamAndRemotePauseAndFailureReleaseAudio {
    /// No foreground publication can start a second decoder for the same live podcast.
    LWNowPlayingStream *original = [self playFirst];
    XCTAssertTrue(self.device.configured);
    [self.catalog publish];
    [self.player requestIdentifier:self.first.channelId];
    XCTAssertEqual(self.player.latest, original);
    XCTAssertFalse(original.closed);
    XCTAssertEqual(original.starts, 1U);
    [self sendCommand:LWRemotePause];
    XCTAssertTrue(original.closed);
    [self drainActivationCallbacks];
    XCTAssertEqualObjects(self.device.calls.lastObject, LWTestDeactivate);
    [self sendCommand:LWRemotePlay];
    [self drainActivationCallbacks];
    XCTAssertEqualObjects(self.device.calls.lastObject, LWTestActivate);
    if (original.statusHandler) original.statusHandler(LWAudioStreamStatusFailed, nil);
    XCTAssertEqual(self.player.status, LWPlayerStatusWaiting);
    if (self.player.latest.statusHandler) self.player.latest.statusHandler(LWAudioStreamStatusFailed, nil);
    [self drainActivationCallbacks];
    XCTAssertTrue(self.player.latest.closed);
    XCTAssertEqualObjects(self.device.calls.lastObject, LWTestDeactivate);
    [self.device interrupt:AVAudioSessionInterruptionReasonDefault];
    [self.device recommendResume:YES];
    [self drainActivationCallbacks];
    XCTAssertEqual(self.player.status, LWPlayerStatusEnded);
    XCTAssertEqual(self.player.attempts, 2U);
}

/// A positive recommendation consumes exactly one intent and uses the latest live URL.
- (void)testCallRejoinsSamePlayingPodcastOnceOnAdvice {
    /// The interrupted connection must close before a fresh live attempt.
    LWNowPlayingStream *original = [self playFirst];
    [self.device interrupt:AVAudioSessionInterruptionReasonDefault];
    XCTAssertTrue(original.closed);
    XCTAssertEqual(self.player.status, LWPlayerStatusPaused);
    XCTAssertEqualObjects(self.output.nowPlayingInfo[MPNowPlayingInfoPropertyPlaybackRate], @0);
    self.first.address = [NSURL URLWithString:LWReplacementStream];
    [self.catalog publish];
    [self.device recommendResume:YES];
    [self.device recommendResume:YES];
    XCTAssertEqual(self.player.status, LWPlayerStatusWaiting);
    XCTAssertEqual(self.output.enabledCommands, LWRemoteStop);
    XCTAssertEqual(self.player.attempts, 1U);
    [self drainActivationCallbacks];
    XCTAssertEqual(self.player.currentChannel, self.first);
    XCTAssertEqualObjects(self.player.latest.url, self.first.address);
    XCTAssertEqual(self.player.attempts, 2U);
    XCTAssertFalse([self.device.calls containsObject:LWTestDeactivate]);
}

/// No advice can restart a buffering stream or overrule a negative first recommendation.
- (void)testCallDuringBufferingAndNegativeAdviceStayPaused {
    [self.player requestIdentifier:self.first.channelId];
    [self drainActivationCallbacks];
    [self.device interrupt:AVAudioSessionInterruptionReasonDefault];
    [self.device recommendResume:YES];
    [self drainActivationCallbacks];
    XCTAssertEqual(self.player.status, LWPlayerStatusPaused);
    XCTAssertEqual(self.player.attempts, 1U);
    [self playFirst];
    [self.device interrupt:AVAudioSessionInterruptionReasonDefault];
    [self.device recommendResume:NO];
    [self.device recommendResume:YES];
    [self drainActivationCallbacks];
    XCTAssertEqual(self.player.status, LWPlayerStatusPaused);
    XCTAssertEqual(self.player.attempts, 2U);
}

/// Explicit actions during the call permanently cancel the interrupted selection's authority.
- (void)testManualPauseStopAndSwitchCancelCallResume {
    [self playFirst];
    [self.device interrupt:AVAudioSessionInterruptionReasonDefault];
    XCTAssertEqual(self.player.status, LWPlayerStatusPaused);
    [self.player pause];
    [self.device recommendResume:YES];
    [self drainActivationCallbacks];
    XCTAssertEqual(self.player.status, LWPlayerStatusPaused);
    XCTAssertEqual(self.player.attempts, 1U);
    [self playFirst];
    [self.device interrupt:AVAudioSessionInterruptionReasonDefault];
    [self sendCommand:LWRemoteStop];
    [self.device recommendResume:YES];
    [self drainActivationCallbacks];
    XCTAssertNil(self.player.currentChannel);
    XCTAssertEqual(self.player.attempts, 2U);
    [self playFirst];
    [self.device interrupt:AVAudioSessionInterruptionReasonDefault];
    [self.player requestIdentifier:self.second.channelId];
    [self.device recommendResume:YES];
    [self drainActivationCallbacks];
    XCTAssertEqual(self.player.currentChannel, self.second);
    XCTAssertEqual(self.player.attempts, 4U);
}

/// A delayed Pause from this selection cancels advice even though the system already paused it.
- (void)testQueuedRemotePauseCancelsCallResume {
    [self playFirst];
    /// Retain the command that was enabled at the time of the headset action.
    LWRemoteHandler queued = self.output.commandHandler;
    XCTAssertNotNil(queued);
    [self.device interrupt:AVAudioSessionInterruptionReasonDefault];
    XCTAssertEqual(self.player.status, LWPlayerStatusPaused);
    if (queued) XCTAssertEqual(queued(LWRemotePause), MPRemoteCommandHandlerStatusSuccess);
    [self.device recommendResume:YES];
    [self drainActivationCallbacks];
    XCTAssertEqual(self.player.status, LWPlayerStatusPaused);
    XCTAssertEqual(self.player.attempts, 1U);
}

/// A Pause sent during playback can still cancel a recommended return before its decoder opens.
- (void)testQueuedPauseCancelsAutomaticReactivationWhileWaiting {
    [self playFirst];
    /// Keep the original headset handler across both interruption notifications.
    LWRemoteHandler queued = self.output.commandHandler;
    XCTAssertNotNil(queued);
    if (!queued) return;
    [self.device interrupt:AVAudioSessionInterruptionReasonDefault];
    [self.device recommendResume:YES];
    XCTAssertEqual(self.player.status, LWPlayerStatusWaiting);
    XCTAssertEqual(self.output.enabledCommands, LWRemoteStop);
    XCTAssertEqual(queued(LWRemotePause), MPRemoteCommandHandlerStatusSuccess);
    [self drainActivationCallbacks];
    XCTAssertEqual(self.player.status, LWPlayerStatusPaused);
    XCTAssertEqual(self.player.currentChannel, self.first);
    XCTAssertEqual(self.player.attempts, 1U);
    XCTAssertEqualObjects(self.output.nowPlayingInfo[MPNowPlayingInfoPropertyPlaybackRate], @0);
    /// A subsequent explicit start and its buffering phase both offer Stop alone.
    [self sendCommand:LWRemotePlay];
    XCTAssertEqual(self.output.enabledCommands, LWRemoteStop);
    XCTAssertEqual(queued(LWRemotePause), MPRemoteCommandHandlerStatusCommandFailed);
    [self drainActivationCallbacks];
    XCTAssertEqual(self.player.attempts, 2U);
    XCTAssertEqual(self.output.enabledCommands, LWRemoteStop);
    XCTAssertEqual(queued(LWRemotePause), MPRemoteCommandHandlerStatusCommandFailed);
    XCTAssertFalse(self.player.latest.closed);
}

/// A Play during an interruption cannot bypass an outstanding check for disconnected headphones.
- (void)testRemotePlayDuringCallWaitsForOutputCheck {
    [self playFirst];
    [self.device interrupt:AVAudioSessionInterruptionReasonDefault];
    [self inspectOutputLoss:YES starting:nil whileChecking:^{
        [self sendCommand:LWRemotePlay];
        [self.device recommendResume:YES];
        [self drainActivationCallbacks];
        XCTAssertEqual(self.player.attempts, 1U);
    }];
    [self drainActivationCallbacks];
    XCTAssertEqual(self.player.status, LWPlayerStatusPaused);
    XCTAssertEqual(self.player.attempts, 1U);
}

/// A reset or lost headphones silence the current stream until a new explicit activation.
- (void)testOutputLossAndResetRequireExplicitPlayback {
    [self playFirst];
    [self.device changeRoute:AVAudioSessionRouteChangeReasonOldDeviceUnavailable previous:nil];
    [self.device recommendResume:YES];
    [self drainActivationCallbacks];
    XCTAssertTrue(self.player.latest.closed);
    XCTAssertEqual(self.player.status, LWPlayerStatusPaused);
    XCTAssertEqualObjects(self.device.calls.lastObject, LWTestDeactivate);
    [self playFirst];
    self.device.configured = NO;
    [self.device.center postNotificationName:AVAudioSessionMediaServicesWereResetNotification object:nil];
    [self.device recommendResume:YES];
    [self drainActivationCallbacks];
    XCTAssertTrue(self.player.latest.closed);
    XCTAssertEqual(self.player.status, LWPlayerStatusPaused);
    XCTAssertEqual(self.player.attempts, 2U);
    XCTAssertFalse(self.device.configured);
    [self sendCommand:LWRemotePlay];
    [self drainActivationCallbacks];
    XCTAssertTrue(self.device.configured);
    XCTAssertEqual(self.player.attempts, 3U);
}

/// A rejected playlist preserves the current stream. A late valid reply loses authority on disconnect.
- (void)testInvalidPlaylistPreservesStreamAndLossRevokesLateReply {
    /// Keep the previous selection and its metadata until a playable replacement exists.
    LWNowPlayingStream *original = [self playFirst];
    self.second.address = [NSURL URLWithString:LWFixturePlaylist];
    [self.player requestIdentifier:self.second.channelId];
    XCTAssertNotNil(self.player.reply);
    if (self.player.reply) self.player.reply(nil);
    XCTAssertFalse(original.closed);
    XCTAssertEqual(self.player.currentChannel, self.first);
    XCTAssertEqualObjects(self.output.nowPlayingInfo[MPMediaItemPropertyTitle], self.first.titleText);
    [self.player requestIdentifier:self.second.channelId];
    [self.device changeRoute:AVAudioSessionRouteChangeReasonOldDeviceUnavailable previous:nil];
    if (self.player.reply) self.player.reply([NSURL URLWithString:LWReplacementStream]);
    [self drainActivationCallbacks];
    XCTAssertTrue(original.closed);
    XCTAssertEqual(self.player.status, LWPlayerStatusPaused);
    XCTAssertEqual(self.player.attempts, 1U);
    XCTAssertEqualObjects(self.device.calls.lastObject, LWTestDeactivate);
}

/// A paused player observes a replacement playlist without acquiring audio until it has an address.
- (void)testPausedPlaylistActivatesOnceForValidatedAddress {
    [self playFirst];
    [self sendCommand:LWRemotePause];
    [self drainActivationCallbacks];
    XCTAssertEqualObjects(self.device.calls.lastObject, LWTestDeactivate);
    self.second.address = [NSURL URLWithString:LWFixturePlaylist];
    [self.player requestIdentifier:self.second.channelId];
    [self drainActivationCallbacks];
    XCTAssertEqualObjects(self.device.calls.lastObject, LWTestDeactivate);
    XCTAssertEqual(self.player.currentChannel, self.first);
    XCTAssertNotNil(self.player.reply);
    if (!self.player.reply) return;
    /// Only the first response can supply the decoder address for this selection.
    NSURL *address = [NSURL URLWithString:LWReplacementStream];
    self.player.reply(address);
    self.player.reply(nil);
    XCTAssertEqual(self.player.attempts, 1U);
    XCTAssertEqual(self.output.enabledCommands, LWRemoteStop);
    [self drainActivationCallbacks];
    XCTAssertEqualObjects(self.device.calls.lastObject, LWTestActivate);
    XCTAssertEqual(self.player.attempts, 2U);
    XCTAssertEqual(self.player.currentChannel, self.second);
    XCTAssertEqualObjects(self.player.latest.url, address);
}

/**
 Validate a playlist while the notification thread is inside `currentRoute`. Count device calls
 separately from decoder starts because activation alone can interrupt another app.
 @param lost Whether the output disappears when the getter returns.
 */
- (void)validatePausedPlaylistDuringOutputCheck:(BOOL)lost {
    [self playFirst];
    [self sendCommand:LWRemotePause];
    [self drainActivationCallbacks];
    XCTAssertEqualObjects(self.device.calls.lastObject, LWTestDeactivate);
    [self.device.calls removeAllObjects];
    self.second.address = [NSURL URLWithString:LWFixturePlaylist];
    XCTAssertTrue([self.player requestIdentifier:self.second.channelId]);
    XCTAssertNotNil(self.player.reply);
    if (!self.player.reply) return;
    [self inspectOutputLoss:lost starting:nil whileChecking:^{
        self.player.reply([NSURL URLWithString:LWReplacementStream]);
        [self drainActivationCallbacks];
        XCTAssertFalse([self.device.calls containsObject:LWTestActivate]);
        XCTAssertEqual(self.player.attempts, 1U);
    }];
    [self drainActivationCallbacks];
}

/// Losing headphones during validation must never acquire the session, even briefly.
- (void)testPausedPlaylistNeverActivatesOnOutputLoss {
    [self validatePausedPlaylistDuringOutputCheck:YES];
    XCTAssertFalse([self.device.calls containsObject:LWTestActivate]);
    XCTAssertEqual(self.player.attempts, 1U);
    XCTAssertEqual(self.player.status, LWPlayerStatusPaused);
}

/// An input-only change allows exactly one activation and one replacement decoder.
- (void)testPausedPlaylistActivatesOnceAfterOutputConfirmed {
    [self validatePausedPlaylistDuringOutputCheck:NO];
    /// Count all acquisitions, including any immediately released by a stale callback.
    NSUInteger activations = 0;
    for (NSString *call in self.device.calls) if ([call isEqual:LWTestActivate]) activations++;
    XCTAssertEqual(activations, 1U);
    XCTAssertEqual(self.player.attempts, 2U);
    XCTAssertEqual(self.player.currentChannel, self.second);
    XCTAssertEqualObjects(self.player.latest.url, [NSURL URLWithString:LWReplacementStream]);
}

/// Fail the current stream while the listener's replacement playlist is still outstanding.
- (void)failFirstDuringPlaylistSwitch {
    /// The failed decoder must close before the old audio session is released.
    LWNowPlayingStream *original = [self playFirst];
    self.second.address = [NSURL URLWithString:LWFixturePlaylist];
    XCTAssertTrue([self.player requestIdentifier:self.second.channelId]);
    XCTAssertNotNil(self.player.reply);
    if (original.statusHandler) original.statusHandler(LWAudioStreamStatusFailed, nil);
    [self drainActivationCallbacks];
    XCTAssertTrue(original.closed);
    XCTAssertEqual(self.player.currentChannel, self.first);
    XCTAssertEqual(self.player.status, LWPlayerStatusEnded);
    XCTAssertEqualObjects(self.device.calls.lastObject, LWTestDeactivate);
}

/// A failed current connection cannot revoke the listener's explicit replacement.
- (void)testStreamFailurePreservesPendingPlaylist {
    [self failFirstDuringPlaylistSwitch];
    [self.device recommendResume:YES];
    if (self.player.reply) self.player.reply([NSURL URLWithString:LWReplacementStream]);
    [self drainActivationCallbacks];
    XCTAssertEqual(self.player.currentChannel, self.second);
    XCTAssertEqualObjects(self.player.latest.url, [NSURL URLWithString:LWReplacementStream]);
    XCTAssertEqualObjects(self.device.calls.lastObject, LWTestActivate);
    XCTAssertEqual(self.player.attempts, 2U);
}

/// An invalid replacement leaves the failed podcast available only for manual retry.
- (void)testInvalidPlaylistAfterStreamFailureRequiresManualRetry {
    [self failFirstDuringPlaylistSwitch];
    if (self.player.reply) self.player.reply(nil);
    [self.device recommendResume:YES];
    [self drainActivationCallbacks];
    XCTAssertEqual(self.player.currentChannel, self.first);
    XCTAssertEqual(self.player.status, LWPlayerStatusEnded);
    XCTAssertEqual(self.player.attempts, 1U);
    XCTAssertEqualObjects(self.device.calls.lastObject, LWTestDeactivate);
    [self sendCommand:LWRemotePlay];
    [self drainActivationCallbacks];
    XCTAssertEqual(self.player.attempts, 2U);
    XCTAssertEqualObjects(self.player.latest.url, self.first.address);
}

/// Releasing the failed stream must preserve a headphone check already covering its replacement.
- (void)testStreamFailureKeepsOutputCheckForPendingPlaylist {
    /// Start inspection before the old decoder reports the failure.
    LWNowPlayingStream *original = [self playFirst];
    self.second.address = [NSURL URLWithString:LWFixturePlaylist];
    [self.player requestIdentifier:self.second.channelId];
    [self inspectOutputLoss:YES starting:nil whileChecking:^{
        if (original.statusHandler) original.statusHandler(LWAudioStreamStatusFailed, nil);
        [self drainActivationCallbacks];
        XCTAssertEqualObjects(self.device.calls.lastObject, LWTestDeactivate);
        if (self.player.reply) self.player.reply([NSURL URLWithString:LWReplacementStream]);
        [self drainActivationCallbacks];
        XCTAssertEqual(self.player.status, LWPlayerStatusWaiting);
        XCTAssertEqualObjects(self.device.calls.lastObject, LWTestDeactivate);
    }];
    [self drainActivationCallbacks];
    XCTAssertEqual(self.player.status, LWPlayerStatusPaused);
    XCTAssertEqual(self.player.attempts, 1U);
    XCTAssertEqualObjects(self.device.calls.lastObject, LWTestDeactivate);
}

/// Switching to a playlist cannot evade an output check that still holds an explicit live retry.
- (void)testPlaylistDuringOutputCheckCannotStartAfterLoss {
    [self playFirst];
    [self.device interrupt:AVAudioSessionInterruptionReasonDefault];
    self.second.address = [NSURL URLWithString:LWFixturePlaylist];
    [self inspectOutputLoss:YES starting:nil whileChecking:^{
        [self sendCommand:LWRemotePlay];
        [self.player requestIdentifier:self.second.channelId];
        XCTAssertNotNil(self.player.reply);
        if (self.player.reply) self.player.reply([NSURL URLWithString:LWReplacementStream]);
        [self drainActivationCallbacks];
        XCTAssertEqual(self.player.attempts, 1U);
    }];
    [self drainActivationCallbacks];
    XCTAssertEqual(self.player.status, LWPlayerStatusPaused);
    XCTAssertEqual(self.player.attempts, 1U);
}

/**
 Switch to a playlist inside the first activation. Resolve it after that call returns but before
 the device reveals its output. Only a retained output permits a second acquisition.
 @param failed Whether the displaced activation fails or must be released after success.
 @param lost Whether the pending check finds the headphones missing.
 */
- (void)checkDisplacedActivationFailure:(BOOL)failed outputLost:(BOOL)lost {
    if (failed) {
        self.device.failingCall = LWTestActivate;
        self.device.failure = [NSError errorWithDomain:NSOSStatusErrorDomain code:AVAudioSessionErrorCodeInsufficientPriority userInfo:nil];
    }
    self.second.address = [NSURL URLWithString:LWFixturePlaylist];
    [self inspectOutputLoss:lost startPlayback:^{
        XCTAssertTrue([self.player requestIdentifier:self.first.channelId]);
    } duringActivation:^{
        XCTAssertTrue([self.player requestIdentifier:self.second.channelId]);
        XCTAssertNotNil(self.player.reply);
    } whileChecking:^{
        XCTAssertEqual(self.player.status, LWPlayerStatusPaused);
        XCTAssertNil(self.player.lastError);
        XCTAssertEqual(self.player.attempts, 0U);
        XCTAssertTrue([self.device.calls containsObject:LWTestActivate]);
        XCTAssertEqual([self.device.calls containsObject:LWTestDeactivate], !failed);
        /// From this point on the device accepts and records only the replacement's calls.
        self.device.failingCall = nil;
        [self.device.calls removeAllObjects];
        if (self.player.reply) self.player.reply([NSURL URLWithString:LWReplacementStream]);
        [self drainActivationCallbacks];
        XCTAssertEqual(self.player.currentChannel, self.second);
        XCTAssertEqual(self.player.status, LWPlayerStatusWaiting);
        XCTAssertFalse([self.device.calls containsObject:LWTestActivate]);
        XCTAssertEqual(self.player.attempts, 0U);
    }];
    [self drainActivationCallbacks];
    /// Count acquisitions independently of decoder starts, including any immediately released session.
    NSCountedSet *calls = [[NSCountedSet alloc] initWithArray:self.device.calls];
    XCTAssertEqual([calls countForObject:LWTestActivate], lost ? 0U : 1U);
    XCTAssertEqual(self.player.attempts, lost ? 0U : 1U);
    XCTAssertEqual(self.player.status, lost ? LWPlayerStatusPaused : LWPlayerStatusWaiting);
    XCTAssertEqual(self.player.currentChannel, self.second);
    XCTAssertNil(self.player.lastError);
    if (!lost) XCTAssertEqualObjects(self.player.latest.url, [NSURL URLWithString:LWReplacementStream]);
}

/// The original observer must deliver a late disconnect even if the displaced activation fails.
- (void)testFailedDisplacedActivationKeepsHeadphoneLossCheck {
    [self checkDisplacedActivationFailure:YES outputLost:YES];
}

/// A failed first acquisition cannot authorize the next podcast before the route is known.
- (void)testFailedDisplacedActivationWaitsForRetainedOutput {
    [self checkDisplacedActivationFailure:YES outputLost:NO];
}

/// An unused late success is released while the unresolved playlist still observes the route.
- (void)testSuccessfulDisplacedActivationReleasesAudioAndKeepsHeadphoneLossCheck {
    [self checkDisplacedActivationFailure:NO outputLost:YES];
}

/// A retained output allows one fresh acquisition after the unused activation is released.
- (void)testSuccessfulDisplacedActivationReacquiresOnceAfterOutputConfirmed {
    [self checkDisplacedActivationFailure:NO outputLost:NO];
}

/// A replacement requested before the first activation ends observes loss without holding audio.
- (void)testPlaylistSupersedesActivationAndResetRevokesItsReply {
    [self.player requestIdentifier:self.first.channelId];
    self.second.address = [NSURL URLWithString:LWFixturePlaylist];
    [self.player requestIdentifier:self.second.channelId];
    [self drainActivationCallbacks];
    XCTAssertEqual(self.player.attempts, 0U);
    /// Include releases queued from the main thread while the first marker was in flight.
    [self drainActivationCallbacks];
    XCTAssertEqualObjects(self.device.calls.lastObject, LWTestDeactivate);
    XCTAssertEqual(self.player.currentChannel, self.first);
    XCTAssertEqual(self.player.status, LWPlayerStatusPaused);
    XCTAssertNotNil(self.player.reply);
    [self.device.center postNotificationName:AVAudioSessionMediaServicesWereResetNotification object:nil];
    if (self.player.reply) self.player.reply([NSURL URLWithString:LWReplacementStream]);
    [self drainActivationCallbacks];
    XCTAssertEqual(self.player.attempts, 0U);
    XCTAssertEqual(self.player.currentChannel, self.first);
}
@end

/// These tests exercise only the audio adapter, without constructing a player or a system session.
@interface LWPlaybackAudioSessionTests : LWAudioTestCase
/// Main-thread events in delivery order, initially empty.
@property (nonatomic, strong) NSMutableArray<NSNumber *> *events;
/// Optional synchronization point for a loss delivered from the worker.
@property (nonatomic, strong) XCTestExpectation *eventReceived;
@end

@implementation LWPlaybackAudioSessionTests
- (void)setUp {
    [super setUp];
    self.device = LWTestAudioDevice.fixture;
    _events = NSMutableArray.new;
    /// A callback must never keep the adapter alive through its owner.
    __weak LWPlaybackAudioSessionTests *weakTest = self;
    _audio = [[LWPlaybackAudioSession alloc] initWithDevice:self.device center:self.device.center eventHandler:^(LWPlaybackAudioEvent event) {
        /// XCTest assertions need the test case while an event is being recorded.
        LWPlaybackAudioSessionTests *test = weakTest;
        [test recordEvent:event];
    }];
}

- (void)tearDown {
    _audio = nil;
    [super tearDown];
}

/**
 Capture the adapter's decision before an output loss can release the device.
 @param event Notification for the current attempt.
 */
- (void)recordEvent:(LWPlaybackAudioEvent)event {
    XCTAssertTrue(NSThread.isMainThread);
    [self.events addObject:@(event)];
    [self.eventReceived fulfill];
}

/**
 Wait for one operation without touching the actual audio session.
 @param activate Request playback when true or release ownership when false.
 @returns The unmodified error from the completion, or `nil` for success.
 */
- (NSError *)performActivation:(BOOL)activate {
    /// A queued release also acts as a barrier for earlier activation results.
    XCTestExpectation *finished = [self expectationWithDescription:activate ? LWTestActivate : LWTestDeactivate];
    /// Capture the result on the main queue before fulfilling the expectation.
    __block NSError *result = nil;
    /// Both operations must return to the player thread, including immediate success.
    LWPlaybackAudioCompletion completion = ^(NSError *error) {
        XCTAssertTrue(NSThread.isMainThread);
        result = error;
        [finished fulfill];
    };
    if (activate) [_audio activateForPlayback:completion];
    else [_audio stopWithCompletion:completion];
    [self waitForExpectations:@[finished] timeout:LWAudioCallbackTimeout];
    return result;
}

/// Browsing and idle Stop are inert. Pending and active requests share a single acquisition.
- (void)testIdleAndRepeatedPlaybackBalanceOneActivation {
    [self.device interrupt:AVAudioSessionInterruptionReasonDefault];
    XCTAssertNil([self performActivation:NO]);
    XCTAssertEqual(self.device.calls.count, 0U);
    XCTAssertEqual(self.events.count, 0U);
    [_audio activateForPlayback:^(NSError *error) { XCTFail(@"Superseded playback started"); }];
    XCTAssertNil([self performActivation:YES]);
    XCTAssertNil([self performActivation:YES]);
    XCTAssertTrue(self.device.configured);
    XCTAssertTrue(self.device.prefersInterruption);
    XCTAssertEqual(self.device.activationOptions, 0U);
    XCTAssertNil([self performActivation:NO]);
    XCTAssertNil([self performActivation:NO]);
    XCTAssertEqual(self.device.releaseOptions, AVAudioSessionSetActiveOptionNotifyOthersOnDeactivation);
    XCTAssertEqualObjects(self.device.calls, (@[NSStringFromSelector(@selector(setCategory:mode:routeSharingPolicy:options:error:)),
                                               NSStringFromSelector(@selector(setPrefersInterruptionOnRouteDisconnect:error:)),
                                               LWTestActivate, LWTestDeactivate]));
}

/// Each failed setup stage stops the sequence without releasing another session's activation.
- (void)testConfigurationAndActivationFailuresPreserveErrorsAndAllowRetry {
    self.device.failure = [NSError errorWithDomain:NSOSStatusErrorDomain code:AVAudioSessionErrorCodeInsufficientPriority userInfo:nil];
    for (NSString *operation in @[NSStringFromSelector(@selector(setCategory:mode:routeSharingPolicy:options:error:)),
                                  NSStringFromSelector(@selector(setPrefersInterruptionOnRouteDisconnect:error:)), LWTestActivate]) {
        self.device.failingCall = operation;
        XCTAssertEqual([self performActivation:YES], self.device.failure);
        XCTAssertNil([self performActivation:NO]);
        XCTAssertEqualObjects(self.device.calls.lastObject, operation);
        XCTAssertFalse([self.device.calls containsObject:LWTestDeactivate]);
    }
    self.device.failingCall = nil;
    XCTAssertNil([self performActivation:YES]);
    XCTAssertNil([self performActivation:NO]);
    XCTAssertEqualObjects(self.device.calls.lastObject, LWTestDeactivate);
}

/// A standalone failure ends observation and permits a fresh attempt without an intervening Stop.
- (void)testActivationFailureWithoutStopDetachesObserversAndAllowsRetry {
    self.device.failingCall = LWTestActivate;
    self.device.failure = [NSError errorWithDomain:NSOSStatusErrorDomain code:AVAudioSessionErrorCodeInsufficientPriority userInfo:nil];
    XCTAssertEqual([self performActivation:YES], self.device.failure);
    [self.device changeRoute:AVAudioSessionRouteChangeReasonOldDeviceUnavailable previous:nil];
    XCTAssertEqual(self.events.count, 0U);
    self.device.failingCall = nil;
    XCTAssertNil([self performActivation:YES]);
    XCTAssertFalse([self.device.calls containsObject:LWTestDeactivate]);
    XCTAssertNil([self performActivation:NO]);
    XCTAssertEqualObjects(self.device.calls.lastObject, LWTestDeactivate);
}

/// A failed release remains retryable. Busy already means inactive on the deployment target.
- (void)testReleaseFailureRetriesOnlyWhileOwned {
    XCTAssertNil([self performActivation:YES]);
    self.device.failingCall = LWTestDeactivate;
    self.device.failure = [NSError errorWithDomain:NSOSStatusErrorDomain code:AVAudioSessionErrorCodeUnspecified userInfo:nil];
    XCTAssertEqual([self performActivation:NO], self.device.failure);
    self.device.failure = [NSError errorWithDomain:NSOSStatusErrorDomain code:AVAudioSessionErrorCodeIsBusy userInfo:nil];
    XCTAssertEqual([self performActivation:NO], self.device.failure);
    /// A third Stop must not send another deactivation.
    NSUInteger calls = self.device.calls.count;
    XCTAssertNil([self performActivation:NO]);
    XCTAssertEqual(self.device.calls.count, calls);
}

/// Interruption recommendations apply once and never trigger a new activation on their own.
- (void)testInterruptionForwardsAdviceWithoutResuming {
    for (NSNumber *resume in @[@YES, @NO]) {
        [self.events removeAllObjects];
        XCTAssertNil([self performActivation:YES]);
        /// The system deactivates the session itself when an interruption begins.
        NSUInteger calls = self.device.calls.count;
        [self.device recommendResume:YES];
        [self.device interrupt:AVAudioSessionInterruptionReasonDefault];
        [self.device interrupt:AVAudioSessionInterruptionReasonDefault];
        [self.device recommendResume:resume.boolValue];
        [self.device recommendResume:YES];
        XCTAssertNil([self performActivation:NO]);
        XCTAssertEqualObjects(self.events, (@[@(LWPlaybackAudioInterrupted),
                                              @(resume.boolValue ? LWPlaybackAudioResumeSuggested : LWPlaybackAudioResumeNotSuggested)]));
        XCTAssertEqual(self.device.calls.count, calls);
    }
}

/// Neither an old recommendation nor an unrelated notification may affect a fresh attempt.
- (void)testStopRejectsStaleRecommendationsAndForeignEvents {
    XCTAssertNil([self performActivation:YES]);
    [self.device interrupt:AVAudioSessionInterruptionReasonDefault];
    XCTAssertNil([self performActivation:NO]);
    [self.device recommendResume:YES];
    XCTAssertNil([self performActivation:YES]);
    [self.device recommendResume:YES];
    [self.device.center postNotificationName:AVAudioSessionRouteChangeNotification object:NSObject.new
                                   userInfo:@{AVAudioSessionRouteChangeReasonKey: @(AVAudioSessionRouteChangeReasonOldDeviceUnavailable)}];
    if (@available(iOS 27.0, *)) {
        /// A delayed notification of our own Stop cannot interrupt the replacement.
        LWTestAudioContext *context = LWTestAudioContext.new;
        context.source = AVAudioSessionDeactivationSourceApp;
        [self.device.center postNotificationName:AVAudioSessionDidBecomeInactiveNotification object:self.device
                                       userInfo:@{AVAudioSessionDeactivationContextKey: context}];
    }
    XCTAssertEqualObjects(self.events, (@[@(LWPlaybackAudioInterrupted)]));
    XCTAssertNil([self performActivation:NO]);
    XCTAssertEqualObjects(self.device.calls.lastObject, LWTestDeactivate);
}

/// Only removing the routed headphones revokes the stream. Reconnection cannot restart it.
- (void)testHeadphoneLossIgnoresConnectionAndInputOnlyChanges {
    XCTAssertNil([self performActivation:YES]);
    /// This output survives an unrelated input removal.
    LWTestAudioRoute *headphones = self.device.route;
    [self.device changeRoute:AVAudioSessionRouteChangeReasonNewDeviceAvailable previous:nil];
    [self.device changeRoute:AVAudioSessionRouteChangeReasonOverride previous:headphones];
    [self.device changeRoute:AVAudioSessionRouteChangeReasonOldDeviceUnavailable previous:headphones];
    XCTAssertEqual(self.events.count, 0U);
    self.device.route = LWTestAudioRoute.new;
    self.device.route.UID = NSUUID.UUID.UUIDString;
    [self.device changeRoute:AVAudioSessionRouteChangeReasonOldDeviceUnavailable previous:headphones];
    [self.device interrupt:AVAudioSessionInterruptionReasonRouteDisconnected];
    [self.device recommendResume:YES];
    [self.device changeRoute:AVAudioSessionRouteChangeReasonNewDeviceAvailable previous:nil];
    XCTAssertEqualObjects(self.events, (@[@(LWPlaybackAudioOutputLost)]));
    XCTAssertNil([self performActivation:NO]);
    XCTAssertEqualObjects(self.device.calls.lastObject, LWTestDeactivate);
}

/// A disconnect interruption can precede its route notification. It never allows a resume hint.
- (void)testDisconnectInterruptionSuppressesLaterRouteAndResume {
    XCTAssertNil([self performActivation:YES]);
    [self.device interrupt:AVAudioSessionInterruptionReasonRouteDisconnected];
    [self.device changeRoute:AVAudioSessionRouteChangeReasonOldDeviceUnavailable previous:nil];
    [self.device recommendResume:YES];
    XCTAssertNil([self performActivation:NO]);
    XCTAssertEqualObjects(self.events, (@[@(LWPlaybackAudioOutputLost)]));
    XCTAssertFalse([self.device.calls containsObject:LWTestDeactivate]);
}

/// An output disappearing inside activation must cancel playback even if the device reports success.
- (void)testOutputLossDuringActivationCancelsPendingPlayback {
    self.eventReceived = [self expectationWithDescription:@"Output loss reached the player"];
    self.device.released = [self expectationWithDescription:@"Late activation released after output loss"];
    self.device.duringActivation = ^(LWTestAudioDevice *device) {
        [device changeRoute:AVAudioSessionRouteChangeReasonOldDeviceUnavailable previous:nil];
    };
    [_audio activateForPlayback:^(NSError *error) { XCTFail(@"A disconnected output authorized a stream"); }];
    [self waitForExpectations:@[self.eventReceived, self.device.released] timeout:LWAudioCallbackTimeout enforceOrder:YES];
    XCTAssertNil([self performActivation:NO]);
    XCTAssertEqualObjects(self.events, (@[@(LWPlaybackAudioOutputLost)]));
    XCTAssertEqualObjects(self.device.calls.lastObject, LWTestDeactivate);
}

/// Stop is queued before the worker can return success. Only a fresh attempt may start afterward.
- (void)testStopDuringActivationDiscardsLateSuccess {
    /// Wait for both the pending activation and its matching release to finish.
    XCTestExpectation *stopped = [self expectationWithDescription:@"Pending activation released"];
    /// The simulated device must not keep its owner alive.
    __weak LWPlaybackAudioSession *audio = _audio;
    /// Observe the release result outside the device's block so it cannot retain the test case.
    __block NSError *releaseError = nil;
    self.device.duringActivation = ^(LWTestAudioDevice *device) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [audio stopWithCompletion:^(NSError *error) {
                releaseError = error;
                [stopped fulfill];
            }];
        });
    };
    [_audio activateForPlayback:^(NSError *error) { XCTFail(@"Stopped playback started"); }];
    [self waitForExpectations:@[stopped] timeout:LWAudioCallbackTimeout];
    self.device.duringActivation = nil;
    XCTAssertNil(releaseError);
    XCTAssertEqualObjects(self.device.calls.lastObject, LWTestDeactivate);
    XCTAssertEqual(self.events.count, 0U);
    XCTAssertNil([self performActivation:YES]);
    XCTAssertNil([self performActivation:NO]);
}

/// The system succeeds while the notification thread is still identifying the lost headphones.
- (void)testInitialActivationWaitsForHeadphoneLossCheck {
    /// A late loss cannot undo a start that was already audible.
    __block NSUInteger starts = 0;
    [self inspectOutputLoss:YES starting:^(NSError *error) {
        starts++;
    } whileChecking:^{
        XCTAssertEqual(starts, 0U);
    }];
    XCTAssertNil([self performActivation:NO]);
    XCTAssertEqual(starts, 0U);
    XCTAssertEqualObjects(self.events, (@[@(LWPlaybackAudioOutputLost)]));
    XCTAssertEqualObjects(self.device.calls.lastObject, LWTestDeactivate);
}

/// Reusing an active session must respect the same pending loss as the first activation.
- (void)testRepeatedPlayWaitsForHeadphoneLossCheck {
    XCTAssertNil([self performActivation:YES]);
    [self inspectOutputLoss:YES starting:nil whileChecking:^{
        [self.audio activateForPlayback:^(NSError *error) { XCTFail(@"Play reached a disconnected output"); }];
    }];
    XCTAssertNil([self performActivation:NO]);
    XCTAssertEqualObjects(self.events, (@[@(LWPlaybackAudioOutputLost)]));
}

/// A retained output releases the pending success without another activation.
- (void)testInitialActivationSurvivesInputOnlyChange {
    /// The completion must run once after the comparison and never inside it.
    __block NSUInteger starts = 0;
    [self inspectOutputLoss:NO starting:^(NSError *error) {
        XCTAssertNil(error);
        XCTAssertTrue(NSThread.isMainThread);
        starts++;
    } whileChecking:^{
        XCTAssertEqual(starts, 0U);
    }];
    XCTAssertEqual(starts, 1U);
    XCTAssertEqual(self.events.count, 0U);
    XCTAssertNil([self performActivation:NO]);
}

/// Only the most recent request may start when a microphone disappears and the output stays.
- (void)testInputOnlyChangeReleasesOnlyLatestPlay {
    XCTAssertNil([self performActivation:YES]);
    /// Reusing the active output must leave the session configuration alone.
    NSUInteger calls = self.device.calls.count;
    /// Stop must not deliver the deferred completion a second time.
    __block NSUInteger starts = 0;
    [self inspectOutputLoss:NO starting:nil whileChecking:^{
        [self.audio activateForPlayback:^(NSError *error) { XCTFail(@"Superseded Play started"); }];
        [self.audio activateForPlayback:^(NSError *error) {
            XCTAssertNil(error);
            XCTAssertTrue(NSThread.isMainThread);
            starts++;
        }];
        XCTAssertEqual(starts, 0U);
    }];
    XCTAssertEqual(starts, 1U);
    XCTAssertEqual(self.device.calls.count, calls);
    XCTAssertEqual(self.events.count, 0U);
    XCTAssertNil([self performActivation:NO]);
    XCTAssertEqual(starts, 1U);
}

/// A recommendation during inspection and a later duplicate both lose authority on disconnect.
- (void)testHeadphoneLossDuringInterruptionSuppressesResume {
    XCTAssertNil([self performActivation:YES]);
    [self.device interrupt:AVAudioSessionInterruptionReasonDefault];
    [self inspectOutputLoss:YES starting:nil whileChecking:^{
        [self.device recommendResume:YES];
        XCTAssertEqualObjects(self.events, (@[@(LWPlaybackAudioInterrupted)]));
    }];
    [self.device recommendResume:YES];
    XCTAssertEqualObjects(self.events, (@[@(LWPlaybackAudioInterrupted), @(LWPlaybackAudioOutputLost)]));
    XCTAssertNil([self performActivation:NO]);
    XCTAssertFalse([self.device.calls containsObject:LWTestDeactivate]);
}

/// Advice for a call survives an input-only change. The adapter never rejoins live by itself.
- (void)testInputOnlyChangePreservesResumeRecommendation {
    XCTAssertNil([self performActivation:YES]);
    /// The interrupted session is already inactive.
    NSUInteger calls = self.device.calls.count;
    [self.device interrupt:AVAudioSessionInterruptionReasonDefault];
    [self inspectOutputLoss:NO starting:nil whileChecking:^{
        [self.device recommendResume:YES];
        XCTAssertEqualObjects(self.events, (@[@(LWPlaybackAudioInterrupted)]));
    }];
    XCTAssertEqualObjects(self.events, (@[@(LWPlaybackAudioInterrupted), @(LWPlaybackAudioResumeSuggested)]));
    XCTAssertNil([self performActivation:NO]);
    XCTAssertEqual(self.device.calls.count, calls);
}

/// Reset invalidates both the player's I/O and the system's category, mode and activation.
- (void)testMediaServicesResetRequiresFreshExplicitPlayback {
    XCTAssertNil([self performActivation:YES]);
    /// A fresh Play must repeat the complete setup sequence on the same device.
    NSArray<NSString *> *setup = self.device.calls.copy;
    [self.device.calls removeAllObjects];
    self.device.configured = NO;
    self.device.prefersInterruption = NO;
    [self.device.center postNotificationName:AVAudioSessionMediaServicesWereResetNotification object:self.device];
    XCTAssertEqual(self.events.count, 1U);
    [self.device recommendResume:YES];
    XCTAssertEqual(self.events.count, 1U);
    XCTAssertFalse([self.events containsObject:@(LWPlaybackAudioResumeSuggested)]);
    XCTAssertEqual(self.device.calls.count, 0U);
    XCTAssertNil([self performActivation:YES]);
    XCTAssertTrue(self.device.configured);
    XCTAssertTrue(self.device.prefersInterruption);
    XCTAssertEqualObjects(self.device.calls, setup);
    XCTAssertNil([self performActivation:NO]);
    XCTAssertEqualObjects(self.device.calls.lastObject, LWTestDeactivate);
}

/// A reset between the system call and delivery of its success discards the original start.
- (void)testMediaServicesResetRejectsPendingSuccess {
    /// Run the reset on the main queue ahead of the activation result.
    XCTestExpectation *reset = [self expectationWithDescription:@"Media services restarted"];
    self.device.duringActivation = ^(LWTestAudioDevice *device) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [device.center postNotificationName:AVAudioSessionMediaServicesWereResetNotification object:device];
            [reset fulfill];
        });
    };
    [_audio activateForPlayback:^(NSError *error) { XCTFail(@"A reset session authorized playback"); }];
    [self waitForExpectations:@[reset] timeout:LWAudioCallbackTimeout];
    [self drainActivationCallbacks];
    XCTAssertEqual(self.events.count, 1U);
    XCTAssertNil([self performActivation:NO]);
}

/// The interrupted item cannot regain playback authority after its audio objects become invalid.
- (void)testMediaServicesResetDuringInterruptionCancelsResume {
    XCTAssertNil([self performActivation:YES]);
    [self.device interrupt:AVAudioSessionInterruptionReasonDefault];
    [self.device.center postNotificationName:AVAudioSessionMediaServicesWereResetNotification object:nil];
    XCTAssertEqual(self.events.count, 2U);
    [self.device recommendResume:YES];
    XCTAssertEqual(self.events.count, 2U);
    XCTAssertFalse([self.events containsObject:@(LWPlaybackAudioResumeSuggested)]);
    XCTAssertNil([self performActivation:NO]);
    XCTAssertFalse([self.device.calls containsObject:LWTestDeactivate]);
}

/// Dropping the owner after I/O stops releases its activation and removes its observers.
- (void)testTeardownReleasesOwnedSessionAndDetachesEvents {
    XCTAssertNil([self performActivation:YES]);
    self.device.released = [self expectationWithDescription:@"Owned activation released"];
    /// Read the ivar to avoid extending the owner's lifetime through an autoreleased getter.
    __weak LWPlaybackAudioSession *observer = _audio;
    _audio = nil;
    XCTAssertNil(observer);
    [self waitForExpectations:@[self.device.released] timeout:LWAudioCallbackTimeout];
    [self.device interrupt:AVAudioSessionInterruptionReasonDefault];
    XCTAssertEqual(self.events.count, 0U);
    XCTAssertEqualObjects(self.device.calls.lastObject, LWTestDeactivate);
}
@end
