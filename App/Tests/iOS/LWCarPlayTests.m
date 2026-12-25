#import <XCTest/XCTest.h>
#import "LWCarPlayController.h"
#import "LWArtworkLoader.h"
#import "LWCatalogViewController.h"
#import "LWChannel+Convenience.h"
#import "LWChannelManager.h"
#import "LWLivePlayer.h"
#import "LWPlaybackSession_Private.h"
#import "LWPlaybackAudioSession.h"
#import "LWUserManager.h"
#import "PFUser+Playable.h"
@import CarPlay;

#if DEBUG
/// The preview uses a detached manager and a guest whose writes finish in memory.
@interface LWCatalogViewController (CarPlayFixture)
/**
 Creates the same isolated catalog the iPhone tests display.
 @param mode Preview configuration for the initial publication.
 @returns A controller with no active scene or backend.
 */
+ (instancetype)previewForMode:(NSString *)mode;
/// The preview publishes its own sorted sections without touching the singleton.
@property (nonatomic, readonly) LWChannelManager *catalog;
/// Reads only the in-memory listener created for this preview.
@property (nonatomic, readonly) LWUserManager *users;
@end

/// Simulate a failure before any query reaches the catalog.
@interface LWUserManager (CarPlayFixture)
/**
 Publishes the local guest preparation result without calling Parse.
 @param error Synthetic first-save failure or `nil` for recovery.
 */
- (void)finishSessionRecoveryWithError:(NSError *)error;
@end

/// Reuse the production publication path without scheduling a query.
@interface LWChannelManager (CarPlayFixture)
/**
 Installs detached channel doubles in the same sections used for ordinary publications.
 @param channels Ordered podcasts with local cover sources, after clearing the previous identities.
 */
- (void)publishChannels:(NSArray<LWChannel *> *)channels;
/**
 Adopts a local snapshot or keeps the previous one on error.
 @param objects Detached records for a successful publication, otherwise `nil`.
 @param error Simulated network failure, otherwise `nil`.
 */
- (void)takeFetchedObjects:(NSArray *)objects error:(NSError *)error;
@end

/**
 Uses the offline transport from `LWLivePlayerTests.m` for both direct and playlist URLs.
 @param catalog Detached preview manager.
 @param defaults Private preferences removed by this test's teardown.
 @returns A live player that cannot open a connection or play audio.
 */
FOUNDATION_EXPORT LWLivePlayer *LWOfflineCatalogPlayer(LWChannelManager *catalog, NSUserDefaults *defaults);

/// Only the offline player receives simulated playlist replies.
@interface LWLivePlayer (CarPlayFixture)
/// The offline transport retains every resolver callback, even after cancellation.
@property (nonatomic, readonly) NSArray<void (^)(NSURL *)> *replies;
/// One entry per decoder created by the shared offline transport.
@property (nonatomic, readonly) NSArray<LWAudioStream *> *attempts;
/**
 Delivers a local response through the actual playlist parser.
 @param text Playlist body, empty for an invalid response.
 @param status Simulated HTTP status code.
 */
- (void)answer:(NSString *)text status:(NSInteger)status;
@end

/// Drive the pending selection deadline without waiting for wall time.
@interface LWCarPlayController (CarPlayFixture)
/// Absent once CarPlay has received the tap completion.
@property (nonatomic, readonly) NSTimer *deadline;
@end

/// Local files can change while the manager keeps the same podcast object.
@interface LWCarPlayArtworkChannel : LWChannel
/// First candidate, initially absent.
@property (nonatomic, strong) NSURL *original;
/// Optional second candidate, initially absent.
@property (nonatomic, strong) NSURL *thumbnail;
@end

@implementation LWCarPlayArtworkChannel
/// Supply a deterministic original without constructing a remote file.
- (NSURL *)coverartURL { return self.original; }
/// The test can supply an independent file or repeat the original.
- (NSURL *)coverartThumbnail200URL { return self.thumbnail; }
@end

/// Retain the delivery block after cancellation to simulate a stale reply.
@interface LWCarPlayArtworkRequest : LWArtworkRequest
/// Source captured when the row subscribed.
@property (nonatomic, strong) NSURL *source;
/// Physical pixel limit requested for the vehicle.
@property (nonatomic) NSUInteger edge;
/// Initially false. A removed row must detach when no other tab displays its podcast.
@property (nonatomic) BOOL canceled;
/// Deliver an in-memory bitmap or simulate a failed transfer with `nil`.
@property (nonatomic, copy) void (^reply)(UIImage *);
@end

@implementation LWCarPlayArtworkRequest
/// Only record detachment. Tests can still deliver a response after the controller lets go.
- (void)cancel { self.canceled = YES; }
@end

/// Isolate every lookup and subscription from the shared cache and the network.
@interface LWCarPlayArtworkLoader : LWArtworkLoader
/// Attempts stay in submission order, including those canceled during a refresh.
@property (nonatomic, strong) NSMutableArray<LWCarPlayArtworkRequest *> *attempts;
/// An optional source with an already-known failure completes inline.
@property (nonatomic, strong) NSURL *failedSource;
/// A test can seed one exact-size hit for the thumbnail before the first binding.
@property (nonatomic, strong) NSURL *cachedSource;
/// No cache hit unless a test supplies a bitmap.
@property (nonatomic, strong) UIImage *cachedImage;
@end

@implementation LWCarPlayArtworkLoader

/// Look up only the explicit fixture image, including a cached fallback.
- (UIImage *)imageForSources:(NSArray<NSURL *> *)sources pixels:(NSUInteger)pixels {
    return self.cachedSource && [sources containsObject:self.cachedSource] ? self.cachedImage : nil;
}

/// Record each attempt without calling the production task factory.
- (LWArtworkRequest *)loadURL:(NSURL *)url pixels:(NSUInteger)pixels revision:(NSUInteger)revision
                     prefetch:(BOOL)prefetch completion:(void (^)(UIImage *))completion {
    /// A separate token distinguishes repeated visits to the same URL.
    LWCarPlayArtworkRequest *request = LWCarPlayArtworkRequest.new;
    request.source = url;
    request.edge = pixels;
    request.revision = revision;
    request.reply = completion;
    [self.attempts addObject:request];
    if ([url isEqual:self.failedSource]) completion(nil);
    return request;
}
@end

/// Records actual list items and navigation requests without creating a scene or a media session.
@interface LWCarPlayRecording : NSObject <LWCarPlayPresenting>
/// Tests can restrict either list to the first eligible item by setting this to one.
@property (nonatomic) NSUInteger maximumItemCount;
/// The smaller axis bounds the square cover without a connected vehicle.
@property (nonatomic) CGSize maximumImageSize;
/// This scale is independent of the test runner's display.
@property (nonatomic) CGFloat displayScale;
/// Latest Live publication, including an empty array before the first result.
@property (nonatomic, copy) NSArray<CPListItem *> *live;
/// Latest Favorites publication with handlers distinct from the Live list.
@property (nonatomic, copy) NSArray<CPListItem *> *favorites;
/// Each empty state must supply a localized, noninteractive title.
@property (nonatomic, copy) NSString *liveTitle;
/// The Favorites title must remain meaningful while the Live tab has rows.
@property (nonatomic, copy) NSString *favoritesTitle;
/// Zero until a CarPlay selection becomes ready.
@property (nonatomic) NSUInteger presentations;
/// Each row completion increments this counter exactly once.
@property (nonatomic) NSUInteger completions;
@end

@implementation LWCarPlayRecording
- (void)updateItems:(NSArray<CPListItem *> *)items favoritesOnly:(BOOL)favoritesOnly emptyTitle:(NSString *)title {
    if (favoritesOnly) {
        self.favorites = items;
        self.favoritesTitle = title;
    } else {
        self.live = items;
        self.liveTitle = title;
    }
}
- (void)showNowPlaying { self.presentations++; }
@end

/// All addresses stay inside the offline transport, including playlist replacements.
static NSString *const LWDirectAddress = @"https://radio.invalid/live.mp3";
/// A separate path exercises the asynchronous switch from an existing stream.
static NSString *const LWPlaylistAddress = @"https://radio.invalid/next.m3u";
/// The parser rejects this manifest even when the channel is live.
static NSString *const LWUnsupportedAddress = @"https://radio.invalid/live.m3u8";
/// A successful HTTP response can still contain an empty playlist.
static const NSInteger LWPlaylistSuccess = 200;
/// Tests fire this timer explicitly, so it cannot expire during synchronous assertions.
static const NSTimeInterval LWFixtureDeadline = 60;

/// Subclass the transport in `LWLivePlayerTests.m` only when a test needs inline validation or deferred output.
@interface LWOfflinePlayer : LWLivePlayer
/**
 Records an in-memory playlist lookup without opening a network connection.
 @param url Catalog playlist address.
 @param completion Receives the parsed URL or `nil` for a rejected response.
 @returns `nil` because the fixture retains the reply itself.
 */
- (NSURLSessionDataTask *)resolvePlaylist:(NSURL *)url completion:(void (^)(NSURL *))completion;
@end

/// Hold activation independently of validation. No operation accesses the system audio session.
@interface LWCarPlayAudio : LWPlaybackAudioSession
/// The player's own event callback lets the fixture simulate output loss.
@property (nonatomic, copy) LWPlaybackAudioEventHandler event;
/// Each explicit activation waits for a test result. Stop discards the outstanding callback.
@property (nonatomic, copy) LWPlaybackAudioCompletion pendingActivation;
/// Repeated taps during activation must leave this count unchanged.
@property (nonatomic) NSUInteger activations;
@end

@implementation LWCarPlayAudio
/// The fixture has no device or route observers.
- (void)monitorPendingPlayback {}
/// Displacing an activation never changes the fixture's simulated output.
- (void)releaseForPendingPlayback { self.pendingActivation = nil; }
/// Keep only the most recent activation, just as the real adapter does.
- (void)activateForPlayback:(LWPlaybackAudioCompletion)completion {
    self.activations++;
    self.pendingActivation = completion;
}
/// Release only this fixture's pending work.
- (void)stopWithCompletion:(LWPlaybackAudioCompletion)completion {
    self.pendingActivation = nil;
    if (completion) completion(nil);
}
@end

/// The normal offline stream and parser can also deliver the playlist before the row handler returns.
@interface LWCarPlayControlledPlayer : LWOfflinePlayer
/// Absent until the parent initializer requests an audio adapter.
@property (nonatomic, strong) LWCarPlayAudio *output;
/// `nil` leaves validation outstanding. An empty response rejects the selection synchronously.
@property (nonatomic, copy) NSString *inlinePlaylist;
@end

@implementation LWCarPlayControlledPlayer
/// Bind all audio events to the test player without creating a system device.
- (LWPlaybackAudioSession *)audioSessionWithHandler:(LWPlaybackAudioEventHandler)handler {
    _output = [[LWCarPlayAudio alloc] initWithEventHandler:handler];
    _output.event = handler;
    return _output;
}
/// Use the same parser and recorded lookup for both delivery orders.
- (NSURLSessionDataTask *)resolvePlaylist:(NSURL *)url completion:(void (^)(NSURL *))completion {
    /// A synchronous response must be processed before the resolver returns its handle.
    NSURLSessionDataTask *task = [super resolvePlaylist:url completion:completion];
    if (self.inlinePlaylist) [self answer:self.inlinePlaylist status:LWPlaylistSuccess];
    return task;
}
@end

/// The test loader never passes either address to the URL loading system.
static NSString *const LWCarPlayOriginalAddress = @"https://covers.invalid/original";
/// The second candidate can already be in the decoded cache.
static NSString *const LWCarPlayThumbnailAddress = @"https://covers.invalid/thumbnail";
/// An insecure source is ineligible even when a thumbnail remains available.
static NSString *const LWCarPlayInsecureAddress = @"http://covers.invalid/insecure";

/// Model a rectangular image limit on a high-resolution vehicle display.
static const CGFloat LWCarPlayCoverWidth = 48;
/// The shorter axis determines the permitted square size in points.
static const CGFloat LWCarPlayCoverHeight = 40;
/// Three physical pixels per point on the initial test display.
static const CGFloat LWCarPlayScale = 3;
/// A different car scale invalidates the first requested size.
static const CGFloat LWCarPlayOtherScale = 2;

/// Exercises the installed handlers with the iPhone's actual filtering, favorites and playback state.
@interface LWCarPlayTests : XCTestCase
/// The detached phone root owns the same favorites object used for each tap.
@property (nonatomic, strong) LWCatalogViewController *phone;
/// Both offline transports share this preview's isolated preferences until teardown.
@property (nonatomic, strong) NSUserDefaults *defaults;
/// One offline player per test, also used to simulate explicit phone requests.
@property (nonatomic, strong) LWLivePlayer *player;
/// The recording outlives the controller to exercise obsolete handlers.
@property (nonatomic, strong) LWCarPlayRecording *display;
/// A separate loader records cover requests for this test alone.
@property (nonatomic, strong) LWCarPlayArtworkLoader *artwork;
/// Only this instance should observe the fixture's publications.
@property (nonatomic, strong) LWCarPlayController *controller;
/// First followed live show in the preview.
@property (nonatomic, strong) LWChannel *first;
/// A later favorite shares its follower count with an unfollowed show.
@property (nonatomic, strong) LWChannel *second;
@end

@implementation LWCarPlayTests

/**
 Attaches a new display to a detached phone catalog without opening either scene.
 @param mode Populated or loading preview with its own local user.
 */
- (void)attachPreview:(NSString *)mode {
    self.phone = [LWCatalogViewController previewForMode:mode];
    [self.phone catalogTabs];
    /// The player persists initial gain on first use, so even reads require an isolated suite.
    NSString *suite = NSUUID.UUID.UUIDString;
    /// Only this fixture can write into this domain.
    NSUserDefaults *defaults = [[NSUserDefaults alloc] initWithSuiteName:suite];
    [self addTeardownBlock:^{ [defaults removePersistentDomainForName:suite]; }];
    self.defaults = defaults;
    self.first = [self.phone.catalog loadedChannelWithId:@"bravo"];
    self.second = [self.phone.catalog loadedChannelWithId:@"golf"];
    self.first.parseObject[LWChannelFieldStreamUrl] = LWDirectAddress;
    self.second.parseObject[LWChannelFieldStreamUrl] = LWPlaylistAddress;
    [self.phone.catalog loadedChannelWithId:@"echo"].parseObject[LWChannelFieldStreamUrl] = LWDirectAddress;
    [self.phone.catalog loadedChannelWithId:@"charlie"].parseObject[LWChannelFieldStreamUrl] = LWUnsupportedAddress;
    [self.phone.catalog loadedChannelWithId:@"foxtrot"].parseObject[LWChannelFieldStreamUrl] = LWDirectAddress;
    self.display = LWCarPlayRecording.new;
    self.display.maximumItemCount = NSUIntegerMax;
    self.display.maximumImageSize = CGSizeMake(LWCarPlayCoverWidth, LWCarPlayCoverHeight);
    self.display.displayScale = LWCarPlayScale;
    self.artwork = LWCarPlayArtworkLoader.new;
    self.artwork.attempts = NSMutableArray.new;
    [self attachPlayer:LWOfflineCatalogPlayer(self.phone.catalog, self.defaults)];
}

/**
 Connect the same controller and recording to either offline transport.
 @param player Detached player owned by this test, initially idle.
 */
- (void)attachPlayer:(LWLivePlayer *)player {
    [self.controller disconnect];
    self.player = player;
    self.controller = [[LWCarPlayController alloc] initWithCatalog:self.phone.catalog userManager:self.phone.users favorites:self.phone.favorites
                                                           player:self.player artworkLoader:self.artwork presentation:self.display
                                                 selectionTimeout:LWFixtureDeadline];
}

/**
 Use the preview's local catalog with a manually controlled audio adapter.
 @returns An idle player with no access to the shared audio session or installation preferences.
 */
- (LWCarPlayControlledPlayer *)controlledPlayer {
    /// The detached output lets a late success race Stop or loss without wall time.
    LWCarPlayControlledPlayer *player = [[LWCarPlayControlledPlayer alloc] initWithCatalog:self.phone.catalog defaults:self.defaults];
    [self attachPlayer:player];
    return player;
}

/// Provide the preview's eligible and ineligible podcasts to each test.
- (void)setUp {
    [super setUp];
    [self attachPreview:@"grid"];
}

/// End fixture clocks independently of the CarPlay connection.
- (void)tearDown {
    [self.controller disconnect];
    [self.player stop];
    self.controller = nil;
    self.player = nil;
    self.phone = nil;
    [super tearDown];
}

/**
 Invokes the real row handler even if the display no longer contains that row.
 @param item Row from the current or a previous publication.
 */
- (void)tap:(CPListItem *)item {
    XCTAssertNotNil(item.handler);
    /// The completion must not retain the controller through the test instance.
    LWCarPlayRecording *display = self.display;
    if (item.handler) item.handler(item, ^{ display.completions++; });
}

/**
 Simulates the decoder reporting readiness or failure without creating an audio engine.
 @param status `LWAudioStreamStatusPlaying` or `LWAudioStreamStatusFailed`.
 */
- (void)report:(LWAudioStreamStatus)status {
    /// The offline stream receives the same status callback as a real connection.
    LWAudioStream *stream = self.player.stream;
    XCTAssertNotNil(stream.statusHandler);
    if (stream.statusHandler) stream.statusHandler(status, nil);
}

/// A subscription refresh can drop a favorite without changing the catalog or writing to Parse.
- (void)keepOnlySecondFavorite {
    self.phone.users.currentUser[kChannelsKeyPath] = @[self.second.channelId];
    [self.phone.favorites reload];
}

/**
 Replaces the preview identity before publishing the local files, leaving the player and favorites intact.
 @returns The followed podcast whose original and thumbnail the test can change independently.
 */
- (LWCarPlayArtworkChannel *)publishArtwork {
    /// Keep the preview's title, favorite membership, live state and playable address.
    LWCarPlayArtworkChannel *channel = [LWCarPlayArtworkChannel channelWithObject:self.first.parseObject];
    channel.original = [NSURL URLWithString:LWCarPlayOriginalAddress];
    channel.thumbnail = [NSURL URLWithString:LWCarPlayThumbnailAddress];
    [self.phone.catalog takeFetchedObjects:@[] error:nil];
    [self.phone.catalog publishChannels:@[channel, self.second]];
    [self.phone.favorites reload];
    self.first = channel;
    return channel;
}

/**
 Creates a decoded fixture with the dimensions requested by the display.
 @returns A single frame at one pixel per point, as returned by the shared loader.
 */
- (UIImage *)bitmap {
    /// Match the loader's bitmap scale independently of the test device.
    UIGraphicsImageRendererFormat *format = UIGraphicsImageRendererFormat.preferredFormat;
    format.scale = 1;
    /// Test the complete point limit after conversion to the vehicle's scale.
    CGFloat edge = LWCarPlayCoverHeight * self.display.displayScale;
    /// Keep the image entirely in memory.
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(edge, edge) format:format];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [context fillRect:context.format.bounds];
    }];
}

/// A tap can reach playback before either tab has artwork. A single response updates both installed rows.
- (void)testTitlesPlayBeforeOneCoverUpdatesBothTabs {
    [self publishArtwork];
    /// An image delivery must preserve these rows and their handlers.
    CPListItem *live = self.display.live.firstObject;
    /// The second tab has a different action for the same podcast.
    CPListItem *favorite = self.display.favorites.firstObject;
    XCTAssertEqualObjects(live.text, self.first.name);
    XCTAssertEqualObjects(favorite.text, live.text);
    XCTAssertNil(live.image);
    XCTAssertNil(favorite.image);
    [self tap:favorite];
    [self report:LWAudioStreamStatusPlaying];
    XCTAssertEqual(self.display.presentations, 1U);
    XCTAssertEqual(self.artwork.attempts.count, 1U);
    /// Both destinations use the car's shorter edge and scale.
    LWCarPlayArtworkRequest *request = self.artwork.attempts.firstObject;
    XCTAssertEqual(request.edge, (NSUInteger)(LWCarPlayCoverHeight * LWCarPlayScale));
    if (request.reply) request.reply(self.bitmap);
    XCTAssertEqual(live, self.display.live.firstObject);
    XCTAssertEqual(favorite, self.display.favorites.firstObject);
    XCTAssertNotNil(live.image);
    XCTAssertEqual(live.image.scale, LWCarPlayScale);
    XCTAssertEqual(live.image.size.width, LWCarPlayCoverHeight);
    XCTAssertEqual(live.image.CGImage, favorite.image.CGImage);
    XCTAssertTrue(favorite.isPlaying);
    XCTAssertNil(self.display.live.lastObject.image);
    [self tap:live];
    XCTAssertEqual(self.display.completions, 2U);
}

/// An in-flight request follows the podcast to its new position and drops the former favorite row.
- (void)testPendingCoverFollowsReorderAndUnfollow {
    [self publishArtwork];
    /// Neither detached row may receive the pending bitmap.
    CPListItem *oldLive = self.display.live.firstObject;
    /// Unfollowing removes this destination alone.
    CPListItem *oldFavorite = self.display.favorites.firstObject;
    /// The same subscription should survive both publications.
    LWCarPlayArtworkRequest *request = self.artwork.attempts.firstObject;
    self.second.followerCount = self.first.followerCount + 1;
    [self.phone.catalog takeFetchedObjects:@[self.first.parseObject, self.second.parseObject] error:nil];
    [self keepOnlySecondFavorite];
    XCTAssertEqualObjects(self.display.live.lastObject.userInfo, self.first.channelId);
    XCTAssertEqual(self.artwork.attempts.count, 1U);
    XCTAssertFalse(request.canceled);
    if (request.reply) request.reply(self.bitmap);
    XCTAssertNil(oldLive.image);
    XCTAssertNil(oldFavorite.image);
    XCTAssertNil(self.display.live.firstObject.image);
    XCTAssertNil(self.display.favorites.firstObject.image);
    XCTAssertNotNil(self.display.live.lastObject.image);
    [self.phone.favorites reload];
    XCTAssertNotNil(self.display.live.lastObject.image);
    XCTAssertEqual(self.artwork.attempts.count, 1U);
}

/// A changed source and a later return to the original must retire both previous requests.
- (void)testChangedCoverRejectsLateImageAndLateFailure {
    /// The catalog keeps this channel object throughout the test.
    LWCarPlayArtworkChannel *channel = [self publishArtwork];
    /// Keep the original URL for a second visit after replacement.
    NSURL *original = channel.original;
    /// A delayed success still targets the first visit.
    LWCarPlayArtworkRequest *first = self.artwork.attempts.lastObject;
    channel.original = [original URLByAppendingPathComponent:@"replacement"];
    [self.phone.favorites reload];
    /// A delayed failure must never request the old thumbnail.
    LWCarPlayArtworkRequest *replacement = self.artwork.attempts.lastObject;
    XCTAssertEqualObjects(replacement.source, channel.original);
    channel.original = original;
    [self.phone.favorites reload];
    XCTAssertTrue(first.canceled);
    XCTAssertTrue(replacement.canceled);
    if (first.reply) first.reply(self.bitmap);
    if (replacement.reply) replacement.reply(nil);
    XCTAssertEqual(self.artwork.attempts.count, 3U);
    XCTAssertNil(self.display.live.firstObject.image);
    XCTAssertNil(self.display.favorites.firstObject.image);
    /// Only this visit owns the two current rows.
    LWCarPlayArtworkRequest *current = self.artwork.attempts.lastObject;
    if (current.reply) current.reply(self.bitmap);
    XCTAssertNotNil(self.display.live.firstObject.image);
    channel.original = nil;
    channel.thumbnail = nil;
    [self.phone.favorites reload];
    XCTAssertNil(self.display.live.firstObject.image);
    XCTAssertNil(self.display.favorites.firstObject.image);
    XCTAssertEqualObjects(self.display.favorites.firstObject.text, channel.name);
}

/// An inline failure must leave the asynchronous fallback attached until disconnect.
- (void)testDisconnectCancelsFallbackAfterSynchronousCoverFailure {
    self.artwork.failedSource = [NSURL URLWithString:LWCarPlayOriginalAddress];
    /// A known failure synchronously invokes the completion before the loader returns.
    LWCarPlayArtworkChannel *channel = [self publishArtwork];
    /// Only the fallback remains pending.
    LWCarPlayArtworkRequest *fallback = self.artwork.attempts.lastObject;
    XCTAssertEqual(self.artwork.attempts.count, 2U);
    XCTAssertEqualObjects(self.artwork.attempts.firstObject.source, channel.original);
    XCTAssertEqualObjects(fallback.source, channel.thumbnail);
    [self.controller disconnect];
    XCTAssertTrue(fallback.canceled);
    if (fallback.reply) fallback.reply(self.bitmap);
    XCTAssertNil(self.display.live.firstObject.image);
    XCTAssertNil(self.display.favorites.firstObject.image);
}

/// An invalid original skips directly to the thumbnail. A failed refresh cannot enable another attempt.
- (void)testCoverRetryRequiresSuccessfulCatalogRefresh {
    /// A new source set replaces the pending subscription on the same podcast.
    LWCarPlayArtworkChannel *channel = [self publishArtwork];
    channel.original = [NSURL URLWithString:LWCarPlayInsecureAddress];
    [self.phone.favorites reload];
    /// The loader only accepts validated candidates.
    LWCarPlayArtworkRequest *thumbnail = self.artwork.attempts.lastObject;
    XCTAssertEqualObjects(thumbnail.source, channel.thumbnail);
    if (thumbnail.reply) thumbnail.reply(nil);
    /// A failed catalog publication leaves the title actionable with no new request.
    NSError *failure = [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorNotConnectedToInternet userInfo:nil];
    [self.phone.catalog takeFetchedObjects:nil error:failure];
    XCTAssertEqual(self.artwork.attempts.lastObject, thumbnail);
    XCTAssertEqual(self.artwork.attempts.count, 2U);
    [self tap:self.display.live.firstObject];
    XCTAssertEqual(self.player.currentChannel, channel);
    [self.phone.catalog takeFetchedObjects:@[channel.parseObject] error:nil];
    /// The new catalog generation can retry the failed file once.
    LWCarPlayArtworkRequest *retry = self.artwork.attempts.lastObject;
    XCTAssertGreaterThan(retry.revision, thumbnail.revision);
    XCTAssertEqual(retry.revision, self.player.artworkRevision);
    XCTAssertEqualObjects(retry.source, channel.thumbnail);
    if (retry.reply) retry.reply(self.bitmap);
    XCTAssertNotNil(self.display.favorites.firstObject.image);
}

/// Size changes and removal of the final visible row invalidate both outstanding destinations.
- (void)testCarScaleChangeAndRemovalCancelCoverRequests {
    [self publishArtwork];
    /// The first bitmap is too large for the replacement display.
    LWCarPlayArtworkRequest *first = self.artwork.attempts.lastObject;
    self.display.displayScale = LWCarPlayOtherScale;
    [self.phone.favorites reload];
    /// The second subscription belongs only to rows at the new scale.
    LWCarPlayArtworkRequest *second = self.artwork.attempts.lastObject;
    XCTAssertTrue(first.canceled);
    XCTAssertEqual(second.edge, (NSUInteger)(LWCarPlayCoverHeight * LWCarPlayOtherScale));
    [self.phone.catalog takeFetchedObjects:@[] error:nil];
    XCTAssertTrue(second.canceled);
    if (second.reply) second.reply(nil);
    XCTAssertEqual(self.artwork.attempts.count, 2U);
    XCTAssertEqual(self.display.live.count, 0U);
    XCTAssertEqual(self.display.favorites.count, 0U);
}

/// A decoded fallback is available immediately without a new request for either source.
- (void)testCachedThumbnailPopulatesBothTabsWithoutTransfer {
    self.artwork.cachedSource = [NSURL URLWithString:LWCarPlayThumbnailAddress];
    self.artwork.cachedImage = self.bitmap;
    [self publishArtwork];
    XCTAssertEqual(self.artwork.attempts.count, 0U);
    XCTAssertNotNil(self.display.live.firstObject.image);
    XCTAssertNotNil(self.display.favorites.firstObject.image);
}

/// A failed guest save precedes any catalog response. Recovery returns both tabs to loading.
- (void)testColdStartSessionFailureAndRecovery {
    [self.controller disconnect];
    [self attachPreview:@"loading"];
    /// Compare the localized states without assuming the runner's language.
    NSString *loading = self.display.liveTitle;
    XCTAssertGreaterThan(loading.length, 0U);
    /// The detached user manager only publishes the simulated outcome.
    NSError *failure = [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorNotConnectedToInternet userInfo:nil];
    [self.phone.users finishSessionRecoveryWithError:failure];
    XCTAssertNotEqualObjects(self.display.liveTitle, loading);
    XCTAssertEqualObjects(self.display.favoritesTitle, self.display.liveTitle);
    [self.phone.users finishSessionRecoveryWithError:nil];
    XCTAssertEqualObjects(self.display.liveTitle, loading);
    XCTAssertEqualObjects(self.display.favoritesTitle, loading);
    XCTAssertNil(self.player.currentChannel);
}

/// Missing addresses, HLS and offline favorites stay out. Each list applies its own vehicle limit.
- (void)testPlayableCatalogOrderAndIndependentTabLimits {
    XCTAssertEqualObjects([self.display.live valueForKey:@"text"], (@[@"Bravo", @"Echo", @"Golf"]));
    XCTAssertEqualObjects([self.display.favorites valueForKey:@"text"], (@[@"Bravo", @"Golf"]));
    self.display.maximumItemCount = 1;
    [self keepOnlySecondFavorite];
    XCTAssertEqual(self.display.live.count, 1U);
    XCTAssertEqualObjects(self.display.live.firstObject.userInfo, self.first.channelId);
    XCTAssertEqual(self.display.favorites.count, 1U);
    XCTAssertEqualObjects(self.display.favorites.firstObject.userInfo, self.second.channelId);
    XCTAssertNil(self.player.currentChannel);
    XCTAssertEqual(self.display.presentations, 0U);
}

/// A failed refresh retains rows. A successful empty result removes every action.
- (void)testCatalogFailureEmptyAndRecovery {
    /// Reuse detached records so the restored order comes from the actual manager.
    NSArray *records = @[self.second.parseObject, self.first.parseObject];
    /// An ordinary connection failure must leave the last publication intact.
    NSError *failure = [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorNotConnectedToInternet userInfo:nil];
    [self.phone.catalog takeFetchedObjects:nil error:failure];
    XCTAssertEqualObjects(self.display.live.firstObject.userInfo, self.first.channelId);
    [self.phone.catalog takeFetchedObjects:@[] error:nil];
    XCTAssertEqual(self.display.live.count, 0U);
    XCTAssertEqual(self.display.favorites.count, 0U);
    XCTAssertGreaterThan(self.display.liveTitle.length, 0U);
    XCTAssertGreaterThan(self.display.favoritesTitle.length, 0U);
    [self.phone.catalog takeFetchedObjects:records error:nil];
    XCTAssertEqualObjects([self.display.favorites valueForKey:@"userInfo"], (@[self.first.channelId, self.second.channelId]));
}

/// An old Favorites action must honor unfollowing. A Live action must validate the latest URL at the tap.
- (void)testStaleRowsRecheckMembershipAndPlayability {
    /// Keep both handlers after a subscription refresh replaces the displayed items.
    CPListItem *favorite = self.display.favorites.firstObject;
    /// This handler remains eligible after an unfollow, subject to URL validation.
    CPListItem *live = self.display.live.firstObject;
    [self keepOnlySecondFavorite];
    [self tap:favorite];
    XCTAssertNil(self.player.currentChannel);
    XCTAssertEqual(self.display.completions, 1U);
    self.first.parseObject[LWChannelFieldStreamUrl] = LWUnsupportedAddress;
    [self tap:live];
    XCTAssertNil(self.player.currentChannel);
    self.first.parseObject[LWChannelFieldStreamUrl] = LWPlaylistAddress;
    [self tap:live];
    XCTAssertEqualObjects(self.player.stream.url.absoluteString, LWPlaylistAddress);
    XCTAssertEqual(self.display.presentations, 0U);
}

/// A separate offline push revokes eligibility while the published catalog still contains the podcast.
- (void)testOfflinePushRemovesBothRowsAndRejectsLateTap {
    /// This handler still references a channel with a valid catalog address.
    CPListItem *old = self.display.live.firstObject;
    [NSNotificationCenter.defaultCenter postNotificationName:LWPushNotificationChannelStateUpdated object:nil
        userInfo:@{kUserInfoChannelIdKey:self.first.channelId, kUserInfoChannelStateKey:[LWChannel stateStringForChannelState:LWChannelStateOffline]}];
    XCTAssertFalse([[self.display.live valueForKey:@"userInfo"] containsObject:self.first.channelId]);
    XCTAssertFalse([[self.display.favorites valueForKey:@"userInfo"] containsObject:self.first.channelId]);
    [self tap:old];
    XCTAssertNil(self.player.currentChannel);
    XCTAssertEqual(self.display.completions, 1U);
}

/// One row stands for all registrations, plays the one on air and counts as a favorite through any of them.
- (void)testPodcastWithTwoRegistrationsHasOneRowAndPlaysTheBroadcast {
    PFObject *(^talk)(NSString *, NSString *, LWChannelState, NSInteger) = ^(NSString *identifier, NSString *name, LWChannelState state, NSInteger followers) {
        PFObject *object = [PFObject objectWithClassName:kLWChannelClassName dictionary:@{
            LWChannelFieldName: name, LWChannelFieldIsEnabled: @YES, LWChannelFieldFollowerCount: @(followers),
            LWChannelFieldState: [LWChannel stateStringForChannelState:state], LWChannelFieldStreamUrl: LWDirectAddress
        }];
        object.objectId = identifier;
        return object;
    };
    self.phone.users.currentUser[kChannelsKeyPath] = @[@"small"];
    [self.phone.favorites reload];
    [self.phone.catalog takeFetchedObjects:@[talk(@"large", @"Evening Talk", LWChannelStateOffline, 40),
                                             talk(@"small", @"Evening Talk Live", LWChannelStateLive, 2)] error:nil];
    XCTAssertEqual(self.display.live.count, 1U);
    XCTAssertEqual(self.display.favorites.count, 1U);
    XCTAssertEqualObjects(self.display.live.firstObject.text, @"Evening Talk");
    [self tap:self.display.live.firstObject];
    XCTAssertEqualObjects(self.player.currentChannel.channelId, @"small");
    [self report:LWAudioStreamStatusPlaying];
    XCTAssertTrue(self.display.live.firstObject.isPlaying);
    XCTAssertTrue(self.display.favorites.firstObject.isPlaying);
}

/// Repeated requests through both tabs share the phone's stream and present only when it is ready.
- (void)testSharedStreamOpensNowPlayingOnceOnReadiness {
    XCTAssertTrue([self.player requestIdentifier:self.first.channelId]);
    /// A duplicate connection would replace this object.
    LWAudioStream *original = self.player.stream;
    [self tap:self.display.live.firstObject];
    XCTAssertEqual(self.display.completions, 0U);
    [self tap:self.display.favorites.firstObject];
    XCTAssertEqual(self.display.completions, 1U);
    XCTAssertEqual(self.display.presentations, 0U);
    XCTAssertEqual(self.player.stream, original);
    [self report:LWAudioStreamStatusPlaying];
    [self.player publishPlayback];
    XCTAssertTrue(self.display.live.firstObject.isPlaying);
    XCTAssertTrue(self.display.favorites.firstObject.isPlaying);
    XCTAssertEqual(self.display.presentations, 1U);
    XCTAssertEqual(self.display.completions, 2U);
    [self.player pause];
    XCTAssertFalse(self.display.live.firstObject.isPlaying);
    XCTAssertFalse(self.display.favorites.firstObject.isPlaying);
}

/// Rejecting a playlist preserves the phone's stream. A later successful switch waits for its own audio.
- (void)testPlaylistSwitchCannotPresentPreviousPodcast {
    [self.player requestIdentifier:self.first.channelId];
    [self report:LWAudioStreamStatusPlaying];
    [self tap:self.display.favorites.lastObject];
    [self.player answer:@"" status:LWPlaylistSuccess];
    XCTAssertNil(self.controller.deadline);
    [self.player publishPlayback];
    XCTAssertEqual(self.player.currentChannel, self.first);
    XCTAssertEqual(self.display.completions, 1U);
    XCTAssertEqual(self.display.presentations, 0U);
    [self tap:self.display.favorites.lastObject];
    [self.player answer:LWDirectAddress status:LWPlaylistSuccess];
    XCTAssertEqual(self.player.currentChannel, self.second);
    XCTAssertEqual(self.display.presentations, 0U);
    [self report:LWAudioStreamStatusPlaying];
    XCTAssertEqual(self.display.completions, 2U);
    XCTAssertEqual(self.display.presentations, 1U);
}

/// A rejected playlist ends the tap immediately. Only the phone requests the same podcast again.
- (void)testInvalidPlaylistCompletesTapImmediatelyWithoutNowPlayingOnPhoneRetry {
    XCTAssertTrue([self.player requestIdentifier:self.first.channelId]);
    [self report:LWAudioStreamStatusPlaying];
    XCTAssertEqual(self.player.currentChannel, self.first);
    XCTAssertEqual(self.player.status, LWPlayerStatusPlaying);

    XCTAssertEqualObjects(self.display.favorites.lastObject.userInfo, self.second.channelId);
    [self tap:self.display.favorites.lastObject];
    XCTAssertEqual(self.display.completions, 0U);
    [self.player answer:@"" status:LWPlaylistSuccess];
    XCTAssertEqual(self.display.completions, 1U);
    XCTAssertEqual(self.display.presentations, 0U);
    XCTAssertEqual(self.player.currentChannel, self.first);
    XCTAssertEqual(self.player.status, LWPlayerStatusPlaying);

    XCTAssertTrue([self.player requestIdentifier:self.second.channelId]);
    [self.player answer:LWDirectAddress status:LWPlaylistSuccess];
    XCTAssertEqual(self.player.currentChannel, self.second);
    XCTAssertEqual(self.player.status, LWPlayerStatusWaiting);
    [self report:LWAudioStreamStatusPlaying];
    XCTAssertEqual(self.player.status, LWPlayerStatusPlaying);
    XCTAssertEqual(self.display.completions, 1U);
    XCTAssertEqual(self.display.presentations, 0U);
}

/// A phone switch can fail inside the decoder's first publication, before the row handler returns.
- (void)testInlinePhoneRejectionRetiresBufferingTapAndKeepsDecoder {
    /// Intercept only this fixture's first buffering publication.
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    /// Even a nested publication must not start another phone switch.
    __block BOOL requested = NO;
    /// Deliver both the switch and its rejection before the first selection returns to CarPlay.
    id observer = [center addObserverForName:LWPlaybackDidChangeNotification object:self.player queue:nil usingBlock:^(NSNotification *note) {
        if (requested) return;
        requested = YES;
        XCTAssertTrue([self.player requestIdentifier:self.second.channelId]);
        [self.player answer:@"" status:LWPlaylistSuccess];
    }];
    [self tap:self.display.live.firstObject];
    [center removeObserver:observer];
    XCTAssertTrue(requested);
    XCTAssertEqual(self.display.completions, 1U);
    [self report:LWAudioStreamStatusPlaying];
    XCTAssertEqual(self.display.presentations, 0U);
    [self tap:self.display.favorites.firstObject];
    XCTAssertEqual(self.player.attempts.count, 1U);
    XCTAssertEqual(self.display.presentations, 1U);
    XCTAssertEqual(self.display.completions, 2U);
}

/// The phone leaves a buffering decoder running. Pause still retires the car's pending navigation.
- (void)testPauseDuringBufferingEndsOnlyNavigation {
    [self tap:self.display.live.firstObject];
    [self.player pause];
    XCTAssertEqual(self.player.status, LWPlayerStatusWaiting);
    XCTAssertEqual(self.display.completions, 1U);
    [self report:LWAudioStreamStatusPlaying];
    XCTAssertEqual(self.player.status, LWPlayerStatusPlaying);
    XCTAssertEqual(self.display.completions, 1U);
    XCTAssertEqual(self.display.presentations, 0U);
}

/// A repeated tap joins the phone's lookup and completes only the superseded tap before playback.
- (void)testRepeatedPlaylistSelectionSharesLookupAndDecoder {
    XCTAssertTrue([self.player requestIdentifier:self.first.channelId]);
    [self report:LWAudioStreamStatusPlaying];
    XCTAssertTrue([self.player requestIdentifier:self.second.channelId]);
    [self tap:self.display.live.lastObject];
    [self tap:self.display.favorites.lastObject];
    XCTAssertTrue([self.player requestIdentifier:self.second.channelId]);
    XCTAssertEqual(self.player.replies.count, 1U);
    XCTAssertEqual(self.player.attempts.count, 1U);
    XCTAssertEqual(self.display.completions, 1U);
    [self.player answer:LWDirectAddress status:LWPlaylistSuccess];
    XCTAssertEqual(self.player.currentChannel, self.second);
    XCTAssertEqual(self.display.presentations, 0U);
    [self report:LWAudioStreamStatusPlaying];
    [self.player publishPlayback];
    XCTAssertEqual(self.player.attempts.count, 2U);
    XCTAssertEqual(self.display.completions, 2U);
    XCTAssertEqual(self.display.presentations, 1U);
}

/// Reselecting the current stream on the phone cancels validation without a playback transition.
- (void)testPhoneReselectionRetiresPlaylistBeforeIdenticalRetry {
    XCTAssertTrue([self.player requestIdentifier:self.first.channelId]);
    [self report:LWAudioStreamStatusPlaying];
    [self tap:self.display.favorites.lastObject];
    /// The original reply can arrive after a new lookup for the same catalog URL.
    void (^late)(NSURL *) = self.player.replies.lastObject;
    XCTAssertNotNil(late);
    XCTAssertTrue([self.player requestIdentifier:self.first.channelId]);
    XCTAssertEqual(self.display.completions, 1U);
    XCTAssertNil(self.controller.deadline);
    XCTAssertTrue([self.player requestIdentifier:self.second.channelId]);
    XCTAssertEqual(self.player.replies.count, 2U);
    if (late) late([NSURL URLWithString:LWDirectAddress]);
    XCTAssertEqual(self.player.currentChannel, self.first);
    [self.player answer:LWDirectAddress status:LWPlaylistSuccess];
    [self report:LWAudioStreamStatusPlaying];
    XCTAssertEqual(self.player.currentChannel, self.second);
    XCTAssertEqual(self.display.completions, 1U);
    XCTAssertEqual(self.display.presentations, 0U);
}

/// The phone can supersede a buffering selection while the old decoder still receives callbacks.
- (void)testPhonePlaylistSupersedesBufferingCarPlaySelection {
    [self tap:self.display.live.firstObject];
    XCTAssertTrue([self.player requestIdentifier:self.second.channelId]);
    XCTAssertEqual(self.display.completions, 1U);
    [self report:LWAudioStreamStatusPlaying];
    [self.player answer:LWDirectAddress status:LWPlaylistSuccess];
    [self report:LWAudioStreamStatusPlaying];
    XCTAssertEqual(self.player.currentChannel, self.second);
    XCTAssertEqual(self.display.completions, 1U);
    XCTAssertEqual(self.display.presentations, 0U);
}

/// The catalog can replace a pending URL with a different playable URL for the same podcast.
- (void)testChangedPlaylistAddressCancelsTapBeforePhoneSwitch {
    XCTAssertTrue([self.player requestIdentifier:self.first.channelId]);
    [self report:LWAudioStreamStatusPlaying];
    [self tap:self.display.favorites.lastObject];
    self.second.parseObject[LWChannelFieldStreamUrl] = LWDirectAddress;
    [self.phone.catalog takeFetchedObjects:@[self.first.parseObject, self.second.parseObject] error:nil];
    XCTAssertEqual(self.display.completions, 1U);
    [self.player answer:LWDirectAddress status:LWPlaylistSuccess];
    XCTAssertEqual(self.player.currentChannel, self.first);
    XCTAssertTrue([self.player requestIdentifier:self.second.channelId]);
    [self report:LWAudioStreamStatusPlaying];
    XCTAssertEqual(self.player.currentChannel, self.second);
    XCTAssertEqual(self.display.completions, 1U);
    XCTAssertEqual(self.display.presentations, 0U);
}

/// A decoder failure belongs to the old podcast while a replacement playlist remains eligible.
- (void)testPreviousStreamFailurePreservesPendingCarPlaySelection {
    XCTAssertTrue([self.player requestIdentifier:self.first.channelId]);
    [self report:LWAudioStreamStatusPlaying];
    [self tap:self.display.favorites.lastObject];
    [self report:LWAudioStreamStatusFailed];
    XCTAssertEqual(self.display.completions, 0U);
    [self.player answer:LWDirectAddress status:LWPlaylistSuccess];
    XCTAssertEqual(self.player.currentChannel, self.second);
    XCTAssertEqual(self.display.presentations, 0U);
    [self report:LWAudioStreamStatusPlaying];
    XCTAssertEqual(self.display.completions, 1U);
    XCTAssertEqual(self.display.presentations, 1U);
}

/// Neither an inline rejection nor an output failure replaces the playing stream.
- (void)testInlinePlaylistResultAndActivationFailureFinishEachTapOnce {
    /// The adapter holds output activation even when the playlist resolves inline.
    LWCarPlayControlledPlayer *player = [self controlledPlayer];
    XCTAssertTrue([player requestIdentifier:self.first.channelId]);
    XCTAssertNotNil(player.output.pendingActivation);
    if (player.output.pendingActivation) player.output.pendingActivation(nil);
    [self report:LWAudioStreamStatusPlaying];
    /// Each rejected switch must leave this exact decoder running.
    LWAudioStream *original = player.stream;
    player.inlinePlaylist = @"";
    [self tap:self.display.favorites.lastObject];
    XCTAssertEqual(self.display.completions, 1U);
    XCTAssertNil(self.controller.deadline);
    XCTAssertEqual(player.output.activations, 1U);
    player.inlinePlaylist = LWDirectAddress;
    [self tap:self.display.favorites.lastObject];
    [self tap:self.display.live.lastObject];
    XCTAssertEqual(player.replies.count, 2U);
    XCTAssertEqual(player.output.activations, 2U);
    XCTAssertEqual(self.display.completions, 2U);
    /// Replay the same callback to exercise a stale success after failure.
    LWPlaybackAudioCompletion activation = player.output.pendingActivation;
    XCTAssertNotNil(activation);
    if (!activation) return;
    activation([NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorCancelled userInfo:nil]);
    XCTAssertEqual(self.display.completions, 3U);
    activation(nil);
    XCTAssertEqual(player.stream, original);
    XCTAssertEqual(player.status, LWPlayerStatusPlaying);
    XCTAssertEqual(self.display.completions, 3U);
    XCTAssertEqual(self.display.presentations, 0U);
}

/// Rejection during the resolver call must leave the displaced start resumable without owning output.
- (void)testInlineRejectionWhileFirstActivationIsPending {
    /// A has no decoder until its pending activation succeeds.
    LWCarPlayControlledPlayer *player = [self controlledPlayer];
    [self tap:self.display.live.firstObject];
    /// The displaced activation may still finish after a synchronous rejection of B.
    LWPlaybackAudioCompletion late = player.output.pendingActivation;
    XCTAssertNotNil(late);
    player.inlinePlaylist = @"";
    [self tap:self.display.favorites.lastObject];
    XCTAssertEqual(self.display.completions, 2U);
    XCTAssertNil(self.controller.deadline);
    if (late) late(nil);
    XCTAssertEqual(player.currentChannel, self.first);
    XCTAssertEqual(player.status, LWPlayerStatusPaused);
    XCTAssertEqual(player.attempts.count, 0U);
    [player resumeLive];
    if (player.output.pendingActivation) player.output.pendingActivation(nil);
    [self report:LWAudioStreamStatusPlaying];
    XCTAssertEqual(player.attempts.count, 1U);
    XCTAssertEqual(self.display.completions, 2U);
    XCTAssertEqual(self.display.presentations, 0U);
}

/// The system can withdraw output while validation still has no new playback state to publish.
- (void)testOutputLossCancelsPlaylistWhileAlreadyPaused {
    /// Loss reaches the same event handler as a physical disconnect.
    LWCarPlayControlledPlayer *player = [self controlledPlayer];
    XCTAssertTrue([player requestIdentifier:self.first.channelId]);
    if (player.output.pendingActivation) player.output.pendingActivation(nil);
    [self report:LWAudioStreamStatusPlaying];
    [player pause];
    [self tap:self.display.favorites.lastObject];
    XCTAssertEqual(self.display.completions, 0U);
    XCTAssertNotNil(player.output.event);
    if (player.output.event) player.output.event(LWPlaybackAudioOutputLost);
    XCTAssertEqual(self.display.completions, 1U);
    [player answer:LWDirectAddress status:LWPlaylistSuccess];
    XCTAssertEqual(player.output.activations, 1U);
    XCTAssertEqual(player.status, LWPlayerStatusPaused);
    XCTAssertEqual(self.display.presentations, 0U);
    XCTAssertEqual(self.display.completions, 1U);
}

/// A late activation cannot revive a stopped selection or follow the next phone attempt.
- (void)testStopDuringActivationRejectsLateSuccess {
    /// Hold the callback past the stop and a second visit to the same channel.
    LWCarPlayControlledPlayer *player = [self controlledPlayer];
    [self tap:self.display.live.firstObject];
    /// The phone joins this activation without starting a second one.
    LWPlaybackAudioCompletion late = player.output.pendingActivation;
    XCTAssertNotNil(late);
    XCTAssertTrue([player requestIdentifier:self.first.channelId]);
    XCTAssertEqual(player.output.activations, 1U);
    [player stop];
    XCTAssertEqual(self.display.completions, 1U);
    XCTAssertTrue([player requestIdentifier:self.first.channelId]);
    if (late) late(nil);
    XCTAssertEqual(player.attempts.count, 0U);
    if (player.output.pendingActivation) player.output.pendingActivation(nil);
    [self report:LWAudioStreamStatusPlaying];
    XCTAssertEqual(player.attempts.count, 1U);
    XCTAssertEqual(self.display.presentations, 0U);
    XCTAssertEqual(self.display.completions, 1U);
}

/// The deadline ends navigation only. A successful response may still start shared playback.
- (void)testExpiredPlaylistTapCannotPresentAfterPlaybackStarts {
    XCTAssertTrue([self.player requestIdentifier:self.first.channelId]);
    [self report:LWAudioStreamStatusPlaying];
    [self tap:self.display.favorites.lastObject];
    [self.controller.deadline fire];
    XCTAssertEqual(self.display.completions, 1U);
    [self.player answer:LWDirectAddress status:LWPlaylistSuccess];
    [self report:LWAudioStreamStatusPlaying];
    XCTAssertEqual(self.player.currentChannel, self.second);
    XCTAssertEqual(self.display.presentations, 0U);
    XCTAssertEqual(self.display.completions, 1U);
}

/// Pausing on the phone cancels a pending playlist. A later phone request cannot revive its navigation.
- (void)testPhonePauseCancelsPendingNavigation {
    [self.player requestIdentifier:self.first.channelId];
    [self report:LWAudioStreamStatusPlaying];
    [self tap:self.display.favorites.lastObject];
    [self.player pause];
    XCTAssertEqual(self.display.completions, 1U);
    [self.player answer:LWDirectAddress status:LWPlaylistSuccess];
    XCTAssertEqual(self.player.currentChannel, self.first);
    [self.player requestIdentifier:self.second.channelId];
    [self.player answer:LWDirectAddress status:LWPlaylistSuccess];
    [self report:LWAudioStreamStatusPlaying];
    XCTAssertEqual(self.player.currentChannel, self.second);
    XCTAssertEqual(self.display.presentations, 0U);
    XCTAssertEqual(self.display.completions, 1U);
}

/// A failed attempt finishes without navigation. Only a new tap can retry that channel.
- (void)testFailedStartRequiresExplicitRetry {
    [self tap:self.display.live.firstObject];
    [self report:LWAudioStreamStatusFailed];
    XCTAssertEqual(self.display.completions, 1U);
    XCTAssertEqual(self.display.presentations, 0U);
    [self tap:self.display.live.firstObject];
    XCTAssertEqual(self.player.status, LWPlayerStatusWaiting);
    [self report:LWAudioStreamStatusPlaying];
    XCTAssertEqual(self.display.presentations, 1U);
    XCTAssertEqual(self.display.completions, 2U);
}

/// Disconnect releases the selection, leaves the phone playing and makes all retained handlers inert.
- (void)testDisconnectCompletesPendingTapAndPreservesPlayback {
    /// A different podcast would replace the current stream if this tap reached the player.
    CPListItem *old = self.display.live.lastObject;
    [self tap:self.display.live.firstObject];
    /// The phone owns the same attempt before and after the disconnect.
    LWAudioStream *original = self.player.stream;
    [self.controller disconnect];
    XCTAssertEqual(self.display.completions, 1U);
    [self report:LWAudioStreamStatusPlaying];
    [self tap:old];
    XCTAssertEqual(self.player.stream, original);
    XCTAssertEqual(self.display.completions, 2U);
    XCTAssertEqual(self.display.presentations, 0U);
    XCTAssertFalse(self.display.live.firstObject.isPlaying);
    [self.phone.catalog takeFetchedObjects:@[] error:nil];
    XCTAssertEqual(self.display.live.lastObject, old);
}

@end
#endif
