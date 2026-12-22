#import <XCTest/XCTest.h>
#import <MediaPlayer/MPMediaItem.h>
#import <MediaPlayer/MPNowPlayingInfoCenter.h>
#import "LWNowPlayingOutput.h"
#import "LWArtworkLoader.h"
#import "LWChannelManager.h"
#import "LWLivePlayer.h"
#import "LWPlaybackSession_Private.h"
#import "LWPodcastPresentation.h"

/// These direct addresses never enter playlist resolution or a network session.
static NSString *const LWFixtureStream = @"https://example.invalid/live.mp3";
/// The latest address must be read from the catalog on live resume.
static NSString *const LWReplacementStream = @"https://example.invalid/next.mp3";
/// Each fixture uses its identity as the final path component.
static NSString *const LWFixtureCovers = @"https://example.invalid/covers";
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
@end
@implementation LWRecordingOutput
@end

/// A detached channel allows catalog fields to change in place without Parse.
@interface LWNowPlayingChannel : LWChannel
/// A unique identity prevents unrelated notifications from matching this fixture.
@property (nonatomic, copy) NSString *identifier;
/// The title can become blank at the next publication.
@property (nonatomic, copy) NSString *titleText;
/// Absent when the podcast has no creator.
@property (nonatomic, copy) NSString *artistText;
/// The initial direct address may become invalid while paused.
@property (nonatomic, copy) NSURL *address;
/// The original can change during an outstanding request.
@property (nonatomic, copy) NSURL *original;
/// Optional fallback, absent by default.
@property (nonatomic, copy) NSURL *thumbnail;
@end
@implementation LWNowPlayingChannel
/**
 Builds a live broadcast with distinct optional metadata and no backend object.
 @returns A playable channel whose original cover has a unique address.
 */
+ (instancetype)broadcast {
    /// A synthetic title and creator expose accidental field swaps.
    LWNowPlayingChannel *channel = [[self alloc] initWithObject:nil];
    channel.identifier = NSUUID.UUID.UUIDString;
    channel.titleText = NSUUID.UUID.UUIDString;
    channel.artistText = NSUUID.UUID.UUIDString;
    channel.address = [NSURL URLWithString:LWFixtureStream];
    channel.original = [[NSURL URLWithString:LWFixtureCovers] URLByAppendingPathComponent:channel.identifier];
    return channel;
}
- (NSString *)channelId { return self.identifier; }
- (NSString *)name { return self.titleText; }
- (NSString *)creator { return self.artistText; }
- (NSURL *)streamURL { return self.address; }
- (NSURL *)coverartURL { return self.original; }
- (NSURL *)coverartThumbnail200URL { return self.thumbnail; }
- (LWChannelState)state { return LWChannelStateLive; }
- (BOOL)isEnabled { return YES; }
@end

/// Initialize only the local collections of a detached manager.
@interface LWChannelManager (NowPlayingFixture)
/// Returns an independent manager without starting a query or a listener.
- (instancetype)initSingleton;
@end

/// Only this catalog's player receives its successful publications.
@interface LWNowPlayingCatalog : LWChannelManager
/// The two fixture channels until an offline test removes one.
@property (nonatomic, copy) NSArray<LWChannel *> *channels;
@end
@implementation LWNowPlayingCatalog
- (NSArray<LWChannel *> *)liveChannels { return self.channels; }
- (NSError *)lastError { return nil; }
/// Advance the actual player's artwork revision and revalidate the selection.
- (void)publish {
    [NSNotificationCenter.defaultCenter postNotificationName:LWCatalogDidFinishLoadingNotification object:self];
}
@end

/// No player node or URL task is created. The test drives the inherited status callback.
@interface LWNowPlayingStream : LWAudioStream
/// Starts at zero and must reach one only once per connection.
@property (nonatomic) NSUInteger starts;
/// Pause, Stop and replacement must release the attempt.
@property (nonatomic) BOOL closed;
@end
@implementation LWNowPlayingStream
- (void)play { self.starts++; }
- (void)stop { self.closed = YES; }
@end

/// Exercise real session transitions with an in-memory stream for every attempt.
@interface LWNowPlayingPlayer : LWLivePlayer
/// Initially zero. A repeated Play must not allocate a new decoder.
@property (nonatomic) NSUInteger attempts;
/// Retained after closure to allow a late status report.
@property (nonatomic, strong) LWNowPlayingStream *latest;
@end
@implementation LWNowPlayingPlayer
- (LWAudioStream *)streamForURL:(NSURL *)url {
    self.attempts++;
    self.latest = [[LWNowPlayingStream alloc] initWithURL:url];
    return self.latest;
}
/// Keep channel selection independent of persistent volume settings.
- (float)initialLocalVolumeForChannel:(LWChannel *)channel { return 1; }
@end

/// Retain delivery after cancellation to model an already queued callback.
@interface LWDeferredCover : LWArtworkRequest
/// Original or fallback address supplied by the observer.
@property (nonatomic, copy) NSURL *source;
/// An image resolves the request. A missing image reports failure.
@property (nonatomic, copy) void (^reply)(UIImage *image);
/// False until the observer detaches this subscription.
@property (nonatomic) BOOL canceled;
@end
@implementation LWDeferredCover
- (void)cancel { self.canceled = YES; }
@end

/// A private cache and explicit completions replace every production transfer.
@interface LWNowPlayingLoader : LWArtworkLoader
/// Retain all attempts, including canceled requests, in delivery-independent order.
@property (nonatomic, strong) NSMutableArray<LWDeferredCover *> *requests;
/// Only listed URLs have a catalog image to borrow. Initially empty.
@property (nonatomic, copy) NSDictionary<NSURL *, UIImage *> *previews;
/// A known failure completes inline, before the loader returns its cancellation token.
@property (nonatomic, copy) NSURL *failedSource;
@end
@implementation LWNowPlayingLoader
/**
 Match the shared loader's URL order without borrowing an unrelated thumbnail.
 @param sources Validated cover URLs, starting with the preferred candidate.
 @returns The first matching catalog image, or `nil` on a miss.
 */
- (UIImage *)previewForSources:(NSArray<NSURL *> *)sources {
    for (NSURL *source in sources) {
        /// An absent entry lets the next candidate supply the preview.
        UIImage *image = self.previews[source];
        if (image) return image;
    }
    return nil;
}
- (LWArtworkRequest *)loadURL:(NSURL *)url pixels:(NSUInteger)pixels revision:(NSUInteger)revision
                     prefetch:(BOOL)prefetch completion:(void (^)(UIImage *))completion {
    /// Keep a separate handle for each visit to the same URL.
    LWDeferredCover *request = LWDeferredCover.new;
    request.source = url;
    request.revision = revision;
    request.reply = completion;
    [self.requests addObject:request];
    if ([self.failedSource isEqual:url]) completion(nil);
    return request;
}
@end

/**
 Draw a local bitmap whose point size identifies the source.
 @param edge Positive width and height in points.
 @returns An in-memory image with no asset or file dependency.
 */
static UIImage *LWTestCover(CGFloat edge) {
    /// The bitmap bounds are independent of the test runner's display scale.
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(edge, edge)];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {}];
}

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
    XCTAssertEqual(self.output.enabledCommands, LWRemoteStop | LWRemotePause | LWRemoteToggle);
    XCTAssertEqualObjects(self.output.nowPlayingInfo[MPNowPlayingInfoPropertyPlaybackRate], @1);
    XCTAssertEqual([self send:LWRemotePlay], MPRemoteCommandHandlerStatusCommandFailed);
    XCTAssertEqual(self.player.attempts, 1U);
    XCTAssertEqual(original.starts, 1U);
    XCTAssertEqual([self send:LWRemotePause], MPRemoteCommandHandlerStatusSuccess);
    XCTAssertTrue(original.closed);
    XCTAssertEqual(self.player.currentChannel, self.first);
    XCTAssertEqual(self.player.status, LWPlayerStatusPaused);
    XCTAssertEqualObjects(self.output.nowPlayingInfo[MPNowPlayingInfoPropertyPlaybackRate], @0);
    XCTAssertEqual(self.output.enabledCommands, LWRemoteStop | LWRemotePlay | LWRemoteToggle);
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
    XCTAssertEqual(self.output.enabledCommands, LWRemoteStop | LWRemotePlay | LWRemoteToggle);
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
    XCTAssertEqualObjects(self.output.nowPlayingInfo[MPMediaItemPropertyArtist], self.first.artistText);
    XCTAssertEqualObjects(self.output.nowPlayingInfo[MPNowPlayingInfoPropertyIsLiveStream], @YES);
    self.second.artistText = nil;
    [self.player requestIdentifier:self.second.channelId];
    XCTAssertTrue(old.canceled);
    XCTAssertNil(self.output.nowPlayingInfo[MPMediaItemPropertyArtist]);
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
    XCTAssertNil(self.output.nowPlayingInfo[MPMediaItemPropertyArtist]);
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
