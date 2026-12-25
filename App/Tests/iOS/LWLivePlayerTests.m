#import <XCTest/XCTest.h>
#import "LWLivePlayer.h"
#import "LWSettingsPreferences.h"
#import "LWPlaybackSession_Private.h"
#import "LWChannelManager.h"
#import "LWChannel.h"
#import "LWFullPlayerViewController.h"
#import "LWCoverClouds.h"
#import <QuartzCore/CAMetalLayer.h>
#import "LWPlayerPanel.h"
#import "LWPlayerSpectrum.h"
#import "LWSpectrumLevels.h"
#import "LWPodcastPresentation.h"
#import "LWCatalogViewController.h"
#import "LWPodcastDetailsViewController.h"
#import "LWPodcastCover.h"
#import "LWArtworkView.h"

/// The manager's designated setup allocates only local collections. No singleton or query is needed.
@interface LWChannelManager (PlayerFixture)
- (instancetype)initSingleton;
@end

#if DEBUG
/// The existing preview supplies a detached user, channel manager and local Parse objects.
@interface LWCatalogViewController (PlayerFixture)
+ (instancetype)previewForMode:(NSString *)mode;
@property (nonatomic, readonly) LWChannelManager *catalog;
@property (nonatomic, readonly) UICollectionView *grid;
@property (nonatomic, readonly) NSArray<LWChannel *> *rows;
@end

/// Observe the same presentation factory used by the mini player's expansion callback.
@interface UITabBarController (PlayerFixture)
@property (nonatomic, readonly) LWPlayerPanel *mini;
@property (nonatomic, readonly) LWFullPlayerViewController *fullPlayer;
@end

/// Exercise the private tab controller's actual expansion callback in the hostless bundle.
@interface LWCatalogTabs : UITabBarController
/// The detached presentation uses the scene's mini player without a favorites store.
- (void)attachPlayer:(LWLivePlayer *)player favorites:(LWPodcastFavorites *)favorites;
@end

/// Hold the presentation flag through the appearance callbacks and count requests before UIKit dismisses.
@interface LWControlledFullPlayer : LWFullPlayerViewController
/// The fixture owns the presentation while the player observes playback normally.
@property (nonatomic, weak) UIViewController *host;
/// True through the destination’s appearance callback, then false before completion.
@property (nonatomic) BOOL expanding;
/// Records the flag that the real appearance callback sees.
@property (nonatomic) BOOL appearedDuringExpansion;
/// Includes any duplicate requests while dismissal is pending.
@property (nonatomic) NSUInteger dismissals;
@end

@implementation LWControlledFullPlayer
- (UIViewController *)presentingViewController { return self.host; }
- (BOOL)isBeingPresented { return self.expanding; }
- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    self.appearedDuringExpansion = self.isBeingPresented;
}
/// Keep the presenting relationship intact so a second request remains observable.
- (void)dismissViewControllerAnimated:(BOOL)animated completion:(dispatch_block_t)completion {
    self.dismissals++;
}
@end

/// UIKit supplies the appearance callbacks. The test controls when the presentation finishes.
@interface LWControlledTabs : LWCatalogTabs
/// The presentation created by the registered expansion action.
@property (nonatomic, strong) LWControlledFullPlayer *destination;
/// Absent when the presenter supplies no completion callback.
@property (nonatomic, copy) dispatch_block_t completion;
@end

@implementation LWControlledTabs
/// Substitute only the controller that reports transition state and intercepts dismissal.
- (LWFullPlayerViewController *)fullPlayer {
    return [[LWControlledFullPlayer alloc] initWithCompactPanel:self.mini favorites:nil];
}

/// Start the lifecycle without a window or application host.
- (void)presentViewController:(UIViewController *)controller animated:(BOOL)animated completion:(dispatch_block_t)completion {
    self.destination = (LWControlledFullPlayer *)controller;
    self.destination.host = self;
    self.destination.expanding = YES;
    self.completion = completion;
    [controller loadViewIfNeeded];
    [controller beginAppearanceTransition:YES animated:animated];
}

/// Complete the appearance first so the fixture can deliver a new selection before completion.
- (void)finishAppearance {
    [self.destination endAppearanceTransition];
    self.destination.expanding = NO;
}

/// Release the callback once, just as a completed presentation does.
- (void)finishExpansion {
    if (self.completion) self.completion();
    self.completion = nil;
}
@end

/// Every image request starts with a binding, even when the cache already has the image.
@interface LWArtworkView (PlayerFixture)
@property (nonatomic, readonly) id<LWArtworkPrefetch> binding;
@end

/// Read the installed live action after a real navigation selection.
@interface LWPodcastDetailsViewController (PlayerFixture)
@property (nonatomic, readonly) UIStackView *actions;
@end
#endif

/// Fixture channels have no Parse object, file URL, account or backend connection.
@interface LWLocalBroadcast : LWChannel
/// A unique identifier keeps synthetic live events local to the fixture.
@property (nonatomic, copy) NSString *identifier;
/// May change after the playback action is created.
@property (nonatomic, strong) NSURL *address;
/// Updated by a simulated listener event before the notification, as in the catalog.
@property (nonatomic) NSInteger audience;
/// State is live until the fixture explicitly ends the broadcast.
@property (nonatomic) BOOL offline;
@end

@implementation LWLocalBroadcast
+ (instancetype)broadcast {
    LWLocalBroadcast *channel = [[self alloc] initWithObject:nil];
    channel.identifier = NSUUID.UUID.UUIDString;
    channel.address = [NSURL URLWithString:@"https://example.invalid/live.m3u"];
    return channel;
}
- (NSString *)channelId { return self.identifier; }
- (NSURL *)streamURL { return self.address; }
- (BOOL)isEnabled { return YES; }
- (LWChannelState)state { return self.offline ? LWChannelStateOffline : LWChannelStateLive; }
- (NSInteger)listenerCount { return self.audience; }
@end

/// Exposes only the unfiltered catalog, with independently controllable publication success.
@interface LWPlaybackCatalog : LWChannelManager
@property (nonatomic, copy) NSArray<LWChannel *> *published;
@property (nonatomic, strong) NSError *failure;
@end

@implementation LWPlaybackCatalog
- (NSArray<LWChannel *> *)liveChannels { return self.published; }
- (NSError *)lastError { return self.failure; }
/// A filtered lookup must never be used for a playback decision.
- (LWChannel *)channelWithId:(NSString *)identifier { return nil; }
/// Only the detached session is listening for this publication.
- (void)publish {
    [NSNotificationCenter.defaultCenter postNotificationName:LWCatalogDidFinishLoadingNotification object:self];
}
@end

/// Replaces network and audio with explicit main-thread status delivery.
@interface LWOfflineStream : LWAudioStream
/// Each attempt must open exactly once even when both views attach.
@property (nonatomic) NSUInteger starts;
/// Canceling a connection must release the previous attempt.
@property (nonatomic) BOOL closed;
@end
@implementation LWOfflineStream
- (void)play { self.starts++; }
- (void)stop { self.closed = YES; }
- (void)startAudio { self.statusHandler(LWAudioStreamStatusPlaying, nil); }
- (void)interrupt { self.statusHandler(LWAudioStreamStatusFailed, [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorNetworkConnectionLost userInfo:nil]); }
@end

/// Exercise the production M3U and PLS parser with in-memory HTTP responses.
@interface LWAudioStream (PlaylistFixture)
+ (NSURL *)streamAddressInPlaylistData:(NSData *)data response:(NSURLResponse *)response;
@end

/// Hold results beyond cancellation to reproduce out-of-order delivery.
typedef void (^LWPlaylistReply)(NSURL *address);

/// Keep previous attempts alive to deliver callbacks queued before a switch.
@interface LWOfflinePlayer : LWLivePlayer
@property (nonatomic, strong) NSMutableArray<LWOfflineStream *> *attempts;
@property (nonatomic, readonly) LWOfflineStream *latest;
/// One entry per playlist lookup. No URL session or audio connection is created.
@property (nonatomic, strong) NSMutableArray<LWPlaylistReply> *replies;
/// Catalog URL passed to the most recent lookup, including its query.
@property (nonatomic, copy) NSURL *playlist;
@end
@implementation LWOfflinePlayer
/// Retain the delivery block until the test supplies a response, even after cancellation.
- (NSURLSessionDataTask *)resolvePlaylist:(NSURL *)url completion:(LWPlaylistReply)completion {
    if (!self.replies) self.replies = NSMutableArray.new;
    self.playlist = url;
    [self.replies addObject:[completion copy]];
    return nil;
}

/**
 Completes only the most recent lookup through the shared parser.
 @param text Synthetic M3U or PLS body.
 @param status HTTP result code, including failed requests with a plausible body.
 */
- (void)answer:(NSString *)text status:(NSInteger)status {
    if (!self.replies.count) return;
    /// A response from a detached fixture never enters the URL loading system.
    NSHTTPURLResponse *response = [[NSHTTPURLResponse alloc] initWithURL:self.playlist statusCode:status HTTPVersion:nil headerFields:nil];
    self.replies.lastObject([LWAudioStream streamAddressInPlaylistData:[text dataUsingEncoding:NSUTF8StringEncoding] response:response]);
}

- (LWAudioStream *)streamForURL:(NSURL *)url {
    if (!self.attempts) self.attempts = NSMutableArray.new;
    [self.attempts addObject:[[LWOfflineStream alloc] initWithURL:url]];
    return self.latest;
}
- (LWOfflineStream *)latest { return self.attempts.lastObject; }
@end

#if DEBUG
/**
 Shares the offline transport with `LWCatalogViewTests` in the same hostless test bundle.
 @param catalog Detached catalog with local objects only.
 @param defaults Fixture preferences removed by the caller at teardown.
 @returns A session that intercepts both direct streams and playlist lookups.
 */
FOUNDATION_EXPORT LWLivePlayer *LWOfflineCatalogPlayer(LWChannelManager *catalog, NSUserDefaults *defaults);
LWLivePlayer *LWOfflineCatalogPlayer(LWChannelManager *catalog, NSUserDefaults *defaults) {
    return [[LWOfflinePlayer alloc] initWithCatalog:catalog defaults:defaults];
}
#endif

/// Inspect the clock without sleeping or waiting for the run loop.
@interface LWPlaybackSession (ClockFixture)
@property (nonatomic, readonly) NSTimer *playingTimeTimer;
@property (nonatomic) NSTimeInterval startedPlayingAt;
@end

/// Read the mounted controls without extending the public player API.
@interface LWPlayerPanel (PanelFixture)
@property (nonatomic, readonly) UIButton *primary;
@property (nonatomic, readonly) UIButton *stopButton;
@property (nonatomic, readonly) UISlider *volume;
@property (nonatomic, readonly) UIButton *open;
@property (nonatomic, readonly) LWArtworkView *art;
/// The compact title should follow the same ink as the clock on the full panel.
@property (nonatomic, readonly) UILabel *title;
@property (nonatomic, readonly) UILabel *clock;
@property (nonatomic, readonly) UILabel *message;
@property (nonatomic, readonly) UIActivityIndicatorView *spinner;
@property (nonatomic, readonly) LWPlayerSpectrum *spectrum;
/// Background or glass tint, independent of the system version.
@property (nonatomic, readonly) UIColor *surfaceColor;
@end

/// Inspect demand and grouped samples without rendering or opening an audio device.
@interface LWPlayerSpectrum (SpectrumFixture)
@property (nonatomic, readonly) NSArray<NSNumber *> *bands;
/// Anchor simulated display ticks to the actual subscription callback without sleeping.
@property (nonatomic, readonly) NSTimeInterval lastSampleTime;
/// Floor marks use a slower clock than the bars.
@property (nonatomic, readonly) LWSpectrumLevels *levels;
/// Only a subscribed meter can request display updates.
@property (nonatomic, readonly) UIUpdateLink *updateLink;
/// Supply a measured window or a display tick at a controlled time in seconds.
- (void)updateWithSamples:(NSArray<NSNumber *> *)samples atTime:(NSTimeInterval)now;
/// Inspect the same column used to paint each bar and its mark.
- (CGRect)columnAtIndex:(NSUInteger)index;
/// Inspect the painted extent for a normalized level inside a measured column.
- (CGRect)barRectForLevel:(CGFloat)level inColumn:(CGRect)column;
/// Deliver a lifecycle transition to one meter without posting a global notification.
- (void)sceneChanged:(NSNotification *)note;
@end

/// The full presentation owns exactly one panel.
@interface LWFullPlayerViewController (FullFixture)
@property (nonatomic, readonly) LWPlayerPanel *panel;
@property (nonatomic, readonly) UILabel *listeners;
@property (nonatomic, readonly) LWPodcastCover *cover;
@property (nonatomic, readonly) UIScrollView *scroll;
@property (nonatomic, strong) UIPanGestureRecognizer *drag;
- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)recognizer;
@end

/// Supplies the first movement of a finger without a touch.
@interface LWFixedDrag : UIPanGestureRecognizer
/// Points per second in both directions, initially zero.
@property (nonatomic) CGPoint speed;
@end

@implementation LWFixedDrag
- (CGPoint)velocityInView:(UIView *)view { return self.speed; }
@end

/// Holds back every drawable like iOS does for a covered layer.
@interface LWStarvedLayer : CAMetalLayer
/// Released by the test once a drawable may be refused.
@property (nonatomic, strong) dispatch_semaphore_t gate;
/// Fulfilled by each request, off the main thread.
@property (nonatomic, copy) void (^requested)(BOOL main);
@end
@implementation LWStarvedLayer
- (id<CAMetalDrawable>)nextDrawable {
    self.requested(NSThread.isMainThread);
    if (!NSThread.isMainThread) dispatch_semaphore_wait(self.gate, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC));
    return nil;
}
@end

/// The real view above the starved layer.
@interface LWStarvedClouds : LWCoverClouds
@end
/// Requests a frame like the update link does.
@interface LWCoverClouds (Frames)
- (void)draw;
@end
@implementation LWStarvedClouds
+ (Class)layerClass { return LWStarvedLayer.class; }
@end

/// No fixture displays a window or opens a stream. The hidden window supplies UIKit attachment callbacks.
@interface LWLivePlayerTests : XCTestCase
/// Each test owns a fresh installation and removes it even on failure.
@property (nonatomic, strong) NSUserDefaults *defaults;
@property (nonatomic, strong) LWPlaybackCatalog *catalog;
@property (nonatomic, strong) LWLocalBroadcast *first;
@property (nonatomic, strong) LWLocalBroadcast *second;
@property (nonatomic, strong) LWOfflinePlayer *player;
/// Hidden window retained only for tests that attach real player panels.
@property (nonatomic, strong) UIWindow *meterHost;
@end

@implementation LWLivePlayerTests

/// A query with multiple equals signs must survive playlist parsing unchanged.
static NSString *const kResolvedStream = @"https://media.invalid/show?token=a=b&live=1";
/// A successful playlist response can still contain an unusable address.
static const NSInteger kPlaylistOK = 200;

- (void)setUp {
    [super setUp];
    NSString *suite = [NSString stringWithFormat:@"%@.%@", NSStringFromClass(self.class), NSUUID.UUID.UUIDString];
    NSUserDefaults *defaults = [[NSUserDefaults alloc] initWithSuiteName:suite];
    [self addTeardownBlock:^{ [defaults removePersistentDomainForName:suite]; }];
    self.defaults = defaults;
    self.first = LWLocalBroadcast.broadcast;
    self.second = LWLocalBroadcast.broadcast;
    self.catalog = [[LWPlaybackCatalog alloc] initSingleton];
    self.catalog.published = @[self.first, self.second];
    self.player = [[LWOfflinePlayer alloc] initWithCatalog:self.catalog defaults:defaults];
}

- (void)tearDown {
    [self.player stop];
    self.meterHost = nil;
    self.player = nil;
    [super tearDown];
}

/// Even a published fixture with a valid URL must not enable the real transport in a test bundle.
- (void)testUnconfiguredSceneCannotCreatePlayback {
    LWLivePlayer *session = [LWLivePlayer scenePlayerWithCatalog:self.catalog];
    XCTAssertNil(session);
#if DEBUG
    /// A populated catalog alone cannot install playback controls on any stack.
    LWCatalogViewController *page = [LWCatalogViewController previewForMode:@"grid"];
    UITabBarController *tabs = [page catalogTabsWithPlayer:session];
    XCTAssertNil(tabs.mini);
    for (UINavigationController *stack in tabs.viewControllers) {
        LWCatalogViewController *root = (LWCatalogViewController *)stack.viewControllers.firstObject;
        XCTAssertNil(root.listenAction);
    }
#endif
    XCTAssertTrue([self.player canPlayIdentifier:self.first.channelId]);
    XCTAssertEqual(self.player.attempts.count, 0u);
}

#if DEBUG
/**
 Invokes the installed `UIAction` directly. The hostless bundle has no application to dispatch selectors.
 @param button Listen Live button from the current details stack.
 */
- (void)listenFromButton:(UIButton *)button {
    /// Only a primary action can start playback. An unrelated thumb should fail this check.
    __block UIAction *listen = nil;
    [button enumerateEventHandlers:^(UIAction *action, id target, SEL selector, UIControlEvents events, BOOL *stop) {
        if (action && (events & UIControlEventPrimaryActionTriggered)) listen = action;
    }];
    XCTAssertNotNil(listen);
    XCTAssertEqualObjects(listen.image, [UIImage systemImageNamed:@"play.fill"]);
    if (listen) [button sendAction:listen];
}

/// Start a separate presentation of the current attempt through the actual mini player target.
- (LWControlledTabs *)beginExpansion {
    XCTAssertTrue([self.player requestIdentifier:self.first.channelId]);
    LWControlledTabs *tabs = LWControlledTabs.new;
    [tabs attachPlayer:self.player favorites:nil];
    [self activate:tabs.mini.open target:tabs.mini event:UIControlEventTouchUpInside];
    XCTAssertTrue(tabs.destination.isBeingPresented);
    XCTAssertEqual(tabs.destination.panel.player, self.player);
    return tabs;
}

/// Neither an explicit stop nor an offline event needs another notification after presentation.
- (void)testStopAndOfflineDuringExpansionDismissOnceAfterAppearance {
    for (NSNumber *offline in @[@NO, @YES]) {
        LWControlledTabs *tabs = [self beginExpansion];
        if (offline.boolValue) {
            [NSNotificationCenter.defaultCenter postNotificationName:LWPushNotificationChannelStateUpdated object:nil
                                                           userInfo:@{kUserInfoChannelIdKey:self.first.channelId, kUserInfoChannelStateKey:@"offline"}];
        } else {
            [self activate:tabs.mini.stopButton target:tabs.mini event:UIControlEventTouchUpInside];
        }
        XCTAssertNil(self.player.currentChannel);
        [self.player publishPlayback];
        XCTAssertEqual(tabs.destination.dismissals, 0u);
        [tabs finishAppearance];
        XCTAssertTrue(tabs.destination.appearedDuringExpansion);
        XCTAssertEqual(tabs.destination.dismissals, 0u);
        [tabs finishExpansion];
        XCTAssertEqual(tabs.destination.dismissals, 1u);
        [self.player publishPlayback];
        XCTAssertEqual(tabs.destination.dismissals, 1u);
    }
}

/// A new show can arrive after the stop and before the presenter releases its completion.
- (void)testNewPodcastDuringExpansionKeepsFullPlayerOpen {
    LWControlledTabs *tabs = [self beginExpansion];
    [self.player stop];
    [tabs finishAppearance];
    XCTAssertTrue(tabs.destination.appearedDuringExpansion);
    XCTAssertEqual(tabs.destination.dismissals, 0u);
    XCTAssertTrue([self.player requestIdentifier:self.second.channelId]);
    [self.player.latest startAudio];
    [tabs finishExpansion];
    XCTAssertEqual(tabs.destination.dismissals, 0u);
    XCTAssertEqual(tabs.destination.panel.player.currentChannel, self.second);
    XCTAssertFalse(tabs.destination.panel.hidden);
    XCTAssertEqual(self.player.attempts.count, 2u);
    [self.player stop];
    XCTAssertEqual(tabs.destination.dismissals, 1u);
}

/// All stacks resolve the original ID at activation. Opening and reopening the full player preserves the attempt and clock.
- (void)testLiveDetailsAcrossTabsShareStreamClockAndArtwork {
    /// Bravo is live, followed and visible in each unfiltered fixture tab.
    LWCatalogViewController *root = [LWCatalogViewController previewForMode:@"grid"];
    LWChannel *show = [root.catalog loadedChannelWithId:@"bravo"];
    show.parseObject[LWChannelFieldStreamUrl] = @"https://catalog.invalid/original";
    self.player = [[LWOfflinePlayer alloc] initWithCatalog:root.catalog defaults:self.defaults];
    UITabBarController *tabs = [root catalogTabsWithPlayer:self.player];
    XCTAssertTrue(tabs.mini.hidden);
    XCTAssertNil(tabs.fullPlayer);
    XCTAssertEqual(tabs.viewControllers.count, 3u);
    for (UINavigationController *stack in tabs.viewControllers) {
        LWCatalogViewController *page = (LWCatalogViewController *)stack.viewControllers.firstObject;
        [page loadViewIfNeeded];
        XCTAssertEqual(page.favorites, root.favorites);
        XCTAssertNotNil(page.listenAction);
        if (!page.listenAction) return;
        XCTAssertNil(page.listenAction([root.catalog loadedChannelWithId:@"charlie"]));
        /// Use the real collection selection and verify that a stale action sees the new URL.
        NSUInteger position = [page.rows indexOfObject:show];
        XCTAssertNotEqual(position, NSNotFound);
        if (position == NSNotFound) return;
        [page.grid.delegate collectionView:page.grid didSelectItemAtIndexPath:[NSIndexPath indexPathForItem:position inSection:0]];
        LWPodcastDetailsViewController *details = (LWPodcastDetailsViewController *)stack.topViewController;
        XCTAssertEqual(details.actions.arrangedSubviews.count, 2u);
        UIButton *listen = (UIButton *)details.actions.arrangedSubviews.firstObject;
        show.parseObject[LWChannelFieldStreamUrl] = kResolvedStream;
        [self listenFromButton:listen];
        [self listenFromButton:listen];
        XCTAssertEqual(self.player.attempts.count, 1u);
        XCTAssertEqualObjects(self.player.latest.url, show.streamURL);
        XCTAssertEqual(tabs.mini.player, self.player);
        XCTAssertFalse(tabs.mini.hidden);
        if (self.player.status == LWPlayerStatusWaiting) [self.player.latest startAudio];
        NSTimer *clock = self.player.playingTimeTimer;
        XCTAssertTrue(clock.valid);
        /// Expansion must neither replace the source nor bind the destination to a loader.
        id<LWArtworkPrefetch> source = tabs.mini.art.binding;
        XCTAssertNotNil(source);
        LWFullPlayerViewController *full = tabs.fullPlayer;
        [full loadViewIfNeeded];
        XCTAssertEqual(tabs.mini.art.binding, source);
        XCTAssertNil(full.cover.artwork.binding);
        XCTAssertEqual(full.panel.player, self.player);
        XCTAssertEqual(full.cover.artwork.image, tabs.mini.art.image);
        /// A deferred decode updates the already expanded view, including after a second presentation.
        UIImage *image = [UIImage systemImageNamed:@"safari"];
        tabs.mini.art.image = image;
        XCTAssertEqual(full.cover.artwork.image, image);
        XCTAssertEqual(self.player.playingTimeTimer, clock);
        XCTAssertEqual(self.player.latest.starts, 1u);
        XCTAssertEqual(self.player.replies.count, 0u);
    }
    [NSNotificationCenter.defaultCenter postNotificationName:LWPushNotificationChannelStateUpdated object:nil
                                                    userInfo:@{kUserInfoChannelIdKey:show.channelId, kUserInfoChannelStateKey:@"offline"}];
    XCTAssertTrue(tabs.mini.hidden);
    XCTAssertNil(tabs.fullPlayer);
    XCTAssertTrue(self.player.latest.closed);
    XCTAssertNil(root.listenAction(show));
    /// A failed refresh must not leave the original action visible on any stack.
    for (UINavigationController *stack in tabs.viewControllers) {
        LWPodcastDetailsViewController *details = (LWPodcastDetailsViewController *)stack.topViewController;
        XCTAssertEqual(details.actions.arrangedSubviews.count, 1u);
    }
    [NSNotificationCenter.defaultCenter postNotificationName:LWPushNotificationChannelStateUpdated object:nil
                                                    userInfo:@{kUserInfoChannelIdKey:show.channelId, kUserInfoChannelStateKey:@"live"}];
    for (UINavigationController *stack in tabs.viewControllers) {
        LWPodcastDetailsViewController *details = (LWPodcastDetailsViewController *)stack.topViewController;
        XCTAssertEqual(details.actions.arrangedSubviews.count, 2u);
    }
    XCTAssertNil(self.player.currentChannel);
    XCTAssertEqual(self.player.attempts.count, 1u);
}
#endif

/// A first playlist starts immediately. A replacement opens only once with the resolved URL.
- (void)testPlaylistSwitchKeepsPlayingUntilValidated {
    XCTAssertTrue([self.player requestIdentifier:self.first.channelId]);
    XCTAssertEqual(self.player.status, LWPlayerStatusWaiting);
    XCTAssertEqual(self.player.replies.count, 0U);
    LWOfflineStream *original = self.player.latest;
    [original startAudio];
    NSTimer *clock = self.player.playingTimeTimer;
    self.second.address = [NSURL URLWithString:@"https://example.invalid/list.PLS?source=live"];
    XCTAssertTrue([self.player requestIdentifier:self.second.channelId]);
    XCTAssertTrue([self.player requestIdentifier:self.second.channelId]);
    XCTAssertEqualObjects(self.player.playlist, self.second.address);
    XCTAssertEqual(self.player.replies.count, 1U);
    XCTAssertEqual(self.player.attempts.count, 1U);
    XCTAssertEqual(self.player.playingTimeTimer, clock);
    XCTAssertEqual(self.player.status, LWPlayerStatusPlaying);
    XCTAssertEqual(self.player.currentChannel, self.first);
    XCTAssertFalse(original.closed);
    /// A refreshed instance with the same identity and URL must supply the replacement metadata.
    LWLocalBroadcast *fresh = LWLocalBroadcast.broadcast;
    fresh.identifier = self.second.channelId;
    fresh.address = self.second.address;
    self.catalog.published = @[self.first, fresh];
    [self.catalog publish];
    [self.player answer:[@"[playlist]\nFile1=" stringByAppendingString:kResolvedStream] status:kPlaylistOK];
    XCTAssertTrue(original.closed);
    XCTAssertFalse(clock.valid);
    XCTAssertEqual(self.player.currentChannel, fresh);
    XCTAssertEqualObjects(self.player.latest.url.absoluteString, kResolvedStream);
    XCTAssertEqual(self.player.latest.starts, 1U);
    XCTAssertEqual(self.player.status, LWPlayerStatusWaiting);
    XCTAssertTrue([self.player requestIdentifier:fresh.channelId]);
    [self.player answer:kResolvedStream status:kPlaylistOK];
    XCTAssertEqual(self.player.attempts.count, 2U);
    XCTAssertEqual(self.player.replies.count, 1U);
}

/// StudioLink names its streams with `http` and port 80 inside a playlist it serves over HTTPS.
- (void)testPlaylistEntryUsesSecureConnectionOfItsServer {
    NSURL *playlist = [NSURL URLWithString:@"https://stream.example.invalid/show.mp3.m3u"];
    NSDictionary<NSString *, NSString *> *entries = @{
        @"http://stream.example.invalid:80/show.mp3\n": @"https://stream.example.invalid/show.mp3",
        @"[playlist]\nFile1=HTTP://Stream.example.invalid/show.mp3?a=b": @"https://Stream.example.invalid/show.mp3?a=b"
    };
    [entries enumerateKeysAndObjectsUsingBlock:^(NSString *body, NSString *expected, BOOL *stop) {
        NSData *data = [body dataUsingEncoding:NSUTF8StringEncoding];
        NSHTTPURLResponse *secure = [[NSHTTPURLResponse alloc] initWithURL:playlist statusCode:kPlaylistOK HTTPVersion:nil headerFields:nil];
        XCTAssertEqualObjects([LWAudioStream streamAddressInPlaylistData:data response:secure].absoluteString, expected);
        /// A server that has not proven HTTPS stays blocked.
        NSURL *plain = [NSURL URLWithString:@"http://stream.example.invalid/show.mp3.m3u"];
        NSHTTPURLResponse *insecure = [[NSHTTPURLResponse alloc] initWithURL:plain statusCode:kPlaylistOK HTTPVersion:nil headerFields:nil];
        XCTAssertNil([LWAudioStream streamAddressInPlaylistData:data response:insecure]);
    }];
}

/// Empty, blocked, malformed and failed responses never replace the current stream.
- (void)testPlaylistFailurePreservesStreamAndClock {
    [self.player requestIdentifier:self.first.channelId];
    LWOfflineStream *original = self.player.latest;
    [original startAudio];
    NSTimer *clock = self.player.playingTimeTimer;
    for (NSString *body in @[@"", @"#EXTM3U\n;no address", @"File1=relative", @"https:///missing-host",
                            @"http://elsewhere.invalid/audio", @"File1=http://elsewhere.invalid/audio", @"http://example.invalid:8000/audio", @"https://example.invalid/nested.m3u",
                            @"http://elsewhere.invalid/blocked\nhttps://example.invalid/other"]) {
        XCTAssertTrue([self.player requestIdentifier:self.second.channelId]);
        [self.player answer:body status:kPlaylistOK];
        XCTAssertFalse(original.closed);
    }
    XCTAssertTrue([self.player requestIdentifier:self.second.channelId]);
    [self.player answer:kResolvedStream status:503];
    XCTAssertTrue([self.player requestIdentifier:self.second.channelId]);
    LWPlaylistReply unavailable = self.player.replies.lastObject;
    XCTAssertNotNil(unavailable);
    if (unavailable) unavailable(nil);
    XCTAssertTrue([self.player requestIdentifier:self.second.channelId]);
    LWPlaylistReply blocked = self.player.replies.lastObject;
    if (blocked) blocked([NSURL URLWithString:@"http://example.invalid/blocked"]);
    XCTAssertEqual(self.player.attempts.count, 1U);
    XCTAssertEqual(self.player.playingTimeTimer, clock);
    XCTAssertEqual(self.player.currentChannel, self.first);
    XCTAssertEqual(self.player.status, LWPlayerStatusPlaying);
    XCTAssertFalse(original.closed);
    XCTAssertNil(self.player.lastError);
}

/**
 Checks that rejecting a replacement leaves the same audio attempt and clock running.
 @param clock Timer captured when the first fixture started playing.
 */
- (void)assertFirstStreamStillPlayingWithClock:(NSTimer *)clock {
    XCTAssertEqual(self.player.currentChannel, self.first);
    XCTAssertEqual(self.player.status, LWPlayerStatusPlaying);
    XCTAssertEqual(self.player.attempts.count, 1U);
    XCTAssertEqual(self.player.latest.starts, 1U);
    XCTAssertFalse(self.player.attempts.firstObject.closed);
    XCTAssertEqual(self.player.playingTimeTimer, clock);
    XCTAssertTrue(clock.valid);
    XCTAssertNil(self.player.lastError);
}

/// The catalog path determines eligibility. A query can independently mention an HLS playlist.
- (void)testHLSCatalogURLPreservesStreamAndClock {
    XCTAssertTrue([self.player requestIdentifier:self.first.channelId]);
    [self.player.latest startAudio];
    /// A rejected direct request must never enter playlist resolution or reset this timer.
    NSTimer *clock = self.player.playingTimeTimer;
    for (NSString *url in @[@"https://example.invalid/live.m3u8", @"https://example.invalid/live.M3U8?token=a=b"]) {
        self.second.address = [NSURL URLWithString:url];
        XCTAssertFalse([self.player canPlayIdentifier:self.second.channelId]);
        XCTAssertFalse([self.player requestIdentifier:self.second.channelId]);
        XCTAssertEqual(self.player.replies.count, 0U);
        [self assertFirstStreamStillPlayingWithClock:clock];
    }
    self.second.address = [NSURL URLWithString:@"https://example.invalid/live.mp3?source=other.m3u8"];
    XCTAssertTrue([self.player canPlayIdentifier:self.second.channelId]);
    XCTAssertTrue([self.player requestIdentifier:self.second.channelId]);
    XCTAssertEqual(self.player.currentChannel, self.second);
    XCTAssertEqualObjects(self.player.latest.url, self.second.address);
}

/// HLS variants and segments in an M3U cannot replace a live stream, even with a late tag.
- (void)testHLSPlaylistPreservesStreamAndClock {
    XCTAssertTrue([self.player requestIdentifier:self.first.channelId]);
    [self.player.latest startAudio];
    /// The original clock stays active throughout the invalid manifest responses.
    NSTimer *clock = self.player.playingTimeTimer;
    for (NSString *body in @[@"https://example.invalid/live.m3u8",
                             @"#EXTM3U\nhttps://example.invalid/live.M3U8?token=a=b\nhttps://example.invalid/other",
                             @"#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=64000\nhttps://example.invalid/variant",
                             @"#EXTM3U\n#EXT-X-TARGETDURATION:6\n#EXTINF:6,\nhttps://example.invalid/segment.ts",
                             @"#EXTM3U\r\n#EXTINF:6,\r\nhttps://example.invalid/segment.mp3\r\n  #EXT-X-ENDLIST"]) {
        XCTAssertTrue([self.player requestIdentifier:self.second.channelId]);
        [self.player answer:body status:kPlaylistOK];
        [self assertFirstStreamStillPlayingWithClock:clock];
    }
    XCTAssertTrue([self.player requestIdentifier:self.second.channelId]);
    [self.player answer:[@"#EXTM3U\n#EXTINF:-1,Live\n" stringByAppendingString:kResolvedStream] status:kPlaylistOK];
    XCTAssertEqual(self.player.currentChannel, self.second);
    XCTAssertEqualObjects(self.player.latest.url.absoluteString, kResolvedStream);
}

/// Both the final response URL and an independently delivered resolver result must exclude HLS.
- (void)testHLSResponseAndResolverResultPreserveStreamAndClock {
    XCTAssertTrue([self.player requestIdentifier:self.first.channelId]);
    [self.player.latest startAudio];
    /// Both attempts retain the original clock until a plain M3U succeeds.
    NSTimer *clock = self.player.playingTimeTimer;
    /// Only the response URL changes on a redirect. The catalog still names the M3U.
    NSURL *manifest = [NSURL URLWithString:@"https://example.invalid/list.M3u8?source=live"];
    XCTAssertTrue([self.player requestIdentifier:self.second.channelId]);
    self.player.playlist = manifest;
    [self.player answer:kResolvedStream status:kPlaylistOK];
    [self assertFirstStreamStillPlayingWithClock:clock];

    XCTAssertTrue([self.player requestIdentifier:self.second.channelId]);
    /// Bypass the parser to exercise the final check in `LWLivePlayer` independently.
    LWPlaylistReply reply = self.player.replies.lastObject;
    XCTAssertNotNil(reply);
    if (reply) reply(manifest);
    [self assertFirstStreamStillPlayingWithClock:clock];

    XCTAssertTrue([self.player requestIdentifier:self.second.channelId]);
    [self.player answer:kResolvedStream status:kPlaylistOK];
    XCTAssertEqual(self.player.currentChannel, self.second);
    XCTAssertEqualObjects(self.player.latest.url.absoluteString, kResolvedStream);
}

/// PLS metadata cannot authorize a switch. A numbered field preserves the entire query.
- (void)testPLSRequiresNumberedFileEntryBeforeSwitch {
    self.second.address = [NSURL URLWithString:@"https://example.invalid/live.pls"];
    XCTAssertTrue([self.player requestIdentifier:self.first.channelId]);
    [self.player.latest startAudio];
    /// All rejected fields must leave this same timer active.
    NSTimer *clock = self.player.playingTimeTimer;
    for (NSString *key in @[@"FileName", @"File", @"File0", @"File-1", @"File1Extra", @"File 1"]) {
        XCTAssertTrue([self.player requestIdentifier:self.second.channelId]);
        [self.player answer:[NSString stringWithFormat:@"[playlist]\n%@=%@", key, kResolvedStream] status:kPlaylistOK];
        [self assertFirstStreamStillPlayingWithClock:clock];
    }
    XCTAssertTrue([self.player requestIdentifier:self.second.channelId]);
    [self.player answer:[@"[playlist]\n" stringByAppendingString:kResolvedStream] status:kPlaylistOK];
    [self assertFirstStreamStillPlayingWithClock:clock];
    XCTAssertTrue([self.player requestIdentifier:self.second.channelId]);
    [self.player answer:[@"[playlist]\nFileName=https://example.invalid/wrong\nfIlE12 = " stringByAppendingString:kResolvedStream] status:kPlaylistOK];
    XCTAssertEqual(self.player.currentChannel, self.second);
    XCTAssertEqualObjects(self.player.latest.url.absoluteString, kResolvedStream);
}

/// A target that disappears, changes address or goes offline cannot reclaim a selection.
- (void)testPlaylistRechecksCatalogAndRejectsOfflineReversal {
    [self.player requestIdentifier:self.first.channelId];
    LWOfflineStream *original = self.player.latest;
    [original startAudio];
    NSURL *playlist = self.second.address;
    [self.player requestIdentifier:self.second.channelId];
    self.second.address = [NSURL URLWithString:@"https://example.invalid/new.m3u"];
    [self.player answer:kResolvedStream status:kPlaylistOK];
    self.second.address = playlist;
    [self.player requestIdentifier:self.second.channelId];
    self.catalog.published = @[self.first];
    [self.catalog publish];
    self.catalog.published = @[self.first, self.second];
    [self.catalog publish];
    [self.player answer:kResolvedStream status:kPlaylistOK];
    [self.player requestIdentifier:self.second.channelId];
    [NSNotificationCenter.defaultCenter postNotificationName:LWPushNotificationChannelStateUpdated object:nil
        userInfo:@{kUserInfoChannelIdKey:self.second.channelId, kUserInfoChannelStateKey:@"offline"}];
    [self.catalog publish];
    [self.player answer:kResolvedStream status:kPlaylistOK];
    XCTAssertEqual(self.player.replies.count, 3U);
    XCTAssertEqual(self.player.attempts.count, 1U);
    XCTAssertEqual(self.player.currentChannel, self.first);
    XCTAssertEqual(self.player.status, LWPlayerStatusPlaying);
    XCTAssertFalse(original.closed);
}

/// A delayed lookup cannot override a newer direct selection or another pending playlist.
- (void)testNewDestinationSupersedesPendingPlaylist {
    LWLocalBroadcast *third = LWLocalBroadcast.broadcast;
    self.catalog.published = @[self.first, self.second, third];
    [self.player requestIdentifier:self.first.channelId];
    [self.player.latest startAudio];
    [self.player requestIdentifier:self.second.channelId];
    LWPlaylistReply firstReply = self.player.replies.lastObject;
    [self.player requestIdentifier:third.channelId];
    XCTAssertEqual(self.player.replies.count, 2U);
    if (firstReply) firstReply([NSURL URLWithString:kResolvedStream]);
    XCTAssertEqual(self.player.currentChannel, self.first);
    self.second.address = [NSURL URLWithString:@"https://example.invalid/direct"];
    [self.player requestIdentifier:self.second.channelId];
    [self.player answer:kResolvedStream status:kPlaylistOK];
    XCTAssertEqual(self.player.currentChannel, self.second);
    XCTAssertEqualObjects(self.player.latest.url, self.second.address);
    XCTAssertEqual(self.player.attempts.count, 2U);
}

/// Reselecting the current channel, pausing and stopping revoke pending results permanently.
- (void)testLatePlaylistAfterSelectionPauseAndStop {
    [self.player requestIdentifier:self.first.channelId];
    [self.player.latest startAudio];
    [self.player requestIdentifier:self.second.channelId];
    LWPlaylistReply stale = self.player.replies.lastObject;
    [self.player requestIdentifier:self.first.channelId];
    [self.player requestIdentifier:self.second.channelId];
    XCTAssertEqual(self.player.replies.count, 2U);
    if (stale) stale([NSURL URLWithString:kResolvedStream]);
    XCTAssertEqual(self.player.currentChannel, self.first);
    [self.player pause];
    [self.player answer:kResolvedStream status:kPlaylistOK];
    XCTAssertEqual(self.player.status, LWPlayerStatusPaused);
    [self.player requestIdentifier:self.second.channelId];
    [self.player stop];
    [self.player answer:kResolvedStream status:kPlaylistOK];
    XCTAssertEqual(self.player.replies.count, 3U);
    XCTAssertNil(self.player.currentChannel);
    XCTAssertEqual(self.player.attempts.count, 1U);
}

/// The clock starts on audio. Pause closes the transport. A second request resumes exactly once.
- (void)testWaitingClockPauseAndRepeatedRequests {
    XCTAssertTrue([self.player requestIdentifier:self.first.channelId]);
    LWOfflineStream *original = self.player.latest;
    [self.player pause];
    XCTAssertEqual(self.player.status, LWPlayerStatusWaiting);
    XCTAssertNil(self.player.playingTimeTimer);
    XCTAssertEqual(self.player.elapsed, 0);
    XCTAssertTrue([self.player requestIdentifier:self.first.channelId]);
    [original startAudio];
    XCTAssertTrue(self.player.playingTimeTimer.valid);
    self.player.startedPlayingAt -= 12;
    [self.player.playingTimeTimer fire];
    XCTAssertGreaterThanOrEqual(self.player.elapsed, 12);
    XCTAssertTrue([self.player requestIdentifier:self.first.channelId]);
    XCTAssertEqual(self.player.attempts.count, 1U);
    XCTAssertEqual(original.starts, 1U);
    [self.player pause];
    XCTAssertTrue(original.closed);
    XCTAssertNil(self.player.playingTimeTimer);
    XCTAssertEqual(self.player.currentChannel, self.first);
    XCTAssertGreaterThanOrEqual(self.player.elapsed, 12);
    XCTAssertTrue([self.player requestIdentifier:self.first.channelId]);
    XCTAssertEqual(self.player.attempts.count, 2U);
    XCTAssertEqual(self.player.elapsed, 0);
    [original interrupt];
    XCTAssertEqual(self.player.status, LWPlayerStatusWaiting);
    [self.player stop];
    [self.player.latest startAudio];
    XCTAssertNil(self.player.currentChannel);
    XCTAssertNil(self.player.playingTimeTimer);
}

/// Rejected destinations keep the original attempt and do not silence it.
- (void)testInvalidReplacementAndLateStatusOrSpectrum {
    [self.player requestIdentifier:self.first.channelId];
    LWOfflineStream *original = self.player.latest;
    [original startAudio];
    XCTAssertFalse([self.player requestIdentifier:NSUUID.UUID.UUIDString]);
    for (NSString *invalid in @[@"relative", @"https:///missing-host", @"httpx://example.invalid", @"file:///audio", @"https://user@example.invalid", @"https://example.invalid:99999", @"http://example.invalid/live", @"http://example.invalid/live.m3u", @"http://example.invalid/live.pls"]) {
        self.second.address = [NSURL URLWithString:invalid];
        XCTAssertFalse([self.player requestIdentifier:self.second.channelId]);
    }
    self.second.address = self.first.address;
    self.second.offline = YES;
    XCTAssertFalse([self.player requestIdentifier:self.second.channelId]);
    XCTAssertFalse(original.closed);
    XCTAssertEqual(self.player.currentChannel, self.first);
    __block NSUInteger deliveries = 0;
    id token = [self.player addSpectrumWatcher:^(NSArray<NSNumber *> *bands) { deliveries++; }];
    void (^lateFrame)(NSArray<NSNumber *> *) = original.spectrumHandler;
    self.second.offline = NO;
    XCTAssertTrue([self.player requestIdentifier:self.second.channelId]);
    [self.player answer:kResolvedStream status:kPlaylistOK];
    XCTAssertTrue(original.closed);
    [original interrupt];
    XCTAssertNotNil(lateFrame);
    if (lateFrame) lateFrame(@[@1]);
    XCTAssertEqual(deliveries, 0U);
    XCTAssertEqual(self.player.currentChannel, self.second);
    XCTAssertEqual(self.player.status, LWPlayerStatusWaiting);
    [self.player removeSpectrumWatcher:token];
}

/**
 The hostless runner has no `UIApplication`. Invoke the action registered by the player so a missing or incorrect binding fails the test.
 @param control Enabled button, slider, or analyzer whose action changes the player or its presentation.
 @param target Panel that owns the control, or the analyzer itself for a style change.
 @param event `UIControlEventValueChanged` for the slider or `UIControlEventTouchUpInside` for a tap.
 */
- (void)activate:(UIControl *)control target:(UIView *)target event:(UIControlEvents)event {
    XCTAssertTrue(control.enabled, @"Disabled control: %@", control);
    if (!control.enabled) return;
    /// A single binding must match both the intended receiver and the event.
    NSArray<NSString *> *selectors = [control actionsForTarget:target forControlEvent:event];
    XCTAssertEqual(selectors.count, 1U, @"Expected one action from %@ to %@, found %@", control, target, selectors);
    if (selectors.count != 1) return;
    /// Resolve the selector from the control so the test cannot supply a missing action.
    SEL action = NSSelectorFromString(selectors.firstObject);
    /// Player actions take only the implicit arguments `self` and `_cmd`.
    NSMethodSignature *signature = [target methodSignatureForSelector:action];
    const NSUInteger implicitArguments = 2;
    XCTAssertEqual(signature.numberOfArguments, implicitArguments, @"Expected a zero-argument action: %@", selectors.firstObject);
    if (signature.numberOfArguments != implicitArguments) return;
    /// Deliver the registered action synchronously before checking the resulting state.
    NSInvocation *call = [NSInvocation invocationWithMethodSignature:signature];
    call.selector = action;
    [call invokeWithTarget:target];
}

/// Both presentations render the same interruption. Only tapping Try Again opens another attempt.
- (void)testInterruptedStreamRetryInBothPlayersAndStop {
    [self.player requestIdentifier:self.first.channelId];
    __block BOOL expanded = NO;
    LWPlayerPanel *mini = [[LWPlayerPanel alloc] initWithPlayer:self.player expand:^{ expanded = YES; }];
    [self activate:mini.open target:mini event:UIControlEventTouchUpInside];
    XCTAssertTrue(expanded);
    LWFullPlayerViewController *full = [[LWFullPlayerViewController alloc] initWithCompactPanel:mini favorites:nil];
    [full loadViewIfNeeded];
    XCTAssertEqualObjects(full.panel.clock.text, @"00:00:00");
    XCTAssertTrue(full.panel.spinner.isAnimating);
    XCTAssertFalse(mini.primary.enabled);
    XCTAssertTrue(mini.stopButton.enabled);
    [self.player.latest startAudio];
    [self.player.latest interrupt];
    [self.catalog publish];
    [self.player requestIdentifier:self.first.channelId];
    XCTAssertEqual(self.player.attempts.count, 1U);
    XCTAssertNotNil(self.player.lastError);
    XCTAssertNil(self.player.playingTimeTimer);
    for (LWPlayerPanel *panel in @[mini, full.panel]) {
        XCTAssertFalse(panel.hidden);
        XCTAssertFalse(panel.message.hidden);
        XCTAssertEqualObjects(panel.message.text, NSLocalizedStringFromTable(@"Connection interrupted", @"Playback", @"Failure"));
        XCTAssertEqualObjects(panel.primary.currentTitle, NSLocalizedStringFromTable(@"Try Again", @"Playback", @"Retry"));
        XCTAssertEqualObjects(panel.primary.accessibilityLabel, panel.primary.currentTitle);
        XCTAssertTrue(panel.primary.isAccessibilityElement);
        XCTAssertTrue(panel.primary.enabled);
        [self activate:panel.primary target:panel event:UIControlEventTouchUpInside];
        XCTAssertEqual(self.player.status, LWPlayerStatusWaiting);
        XCTAssertNil(self.player.lastError);
        XCTAssertTrue(mini.spinner.isAnimating);
        XCTAssertFalse(full.panel.primary.enabled);
        [self.player.latest interrupt];
    }
    XCTAssertEqual(self.player.attempts.count, 3U);
    [self activate:mini.stopButton target:mini event:UIControlEventTouchUpInside];
    XCTAssertTrue(mini.hidden);
    XCTAssertTrue(full.panel.hidden);
    XCTAssertNil(self.player.currentChannel);
    XCTAssertNil(self.player.lastError);
}

/// Other directions and scrolled content must keep their own gestures.
- (void)testOnlyDownwardDragFromTopClosesFullPlayer {
    [self.player requestIdentifier:self.first.channelId];
    LWPlayerPanel *mini = [[LWPlayerPanel alloc] initWithPlayer:self.player expand:^{}];
    LWFullPlayerViewController *full = [[LWFullPlayerViewController alloc] initWithCompactPanel:mini favorites:nil];
    [full loadViewIfNeeded];
    LWFixedDrag *drag = LWFixedDrag.new;
    full.drag = drag;
    drag.speed = CGPointMake(20, 300);
    XCTAssertFalse([full gestureRecognizerShouldBegin:drag]);
    [full presentationDidFinish];
    XCTAssertTrue([full gestureRecognizerShouldBegin:drag]);
    drag.speed = CGPointMake(300, 20);
    XCTAssertFalse([full gestureRecognizerShouldBegin:drag]);
    drag.speed = CGPointMake(0, -300);
    XCTAssertFalse([full gestureRecognizerShouldBegin:drag]);
    drag.speed = CGPointMake(0, 300);
    full.scroll.contentOffset = CGPointMake(0, 40);
    XCTAssertFalse([full gestureRecognizerShouldBegin:drag]);
}

/// A failed start must use the latest valid address and keep the controls available until a decision.
- (void)testFailedStartRevalidatesRetryAndRetainsLocalControls {
    LWPlayerPanel *full = [[LWPlayerPanel alloc] initWithPlayer:self.player];
    XCTAssertTrue(full.hidden);
    [self.player requestIdentifier:self.first.channelId];
    [self.player.latest interrupt];
    XCTAssertEqual(self.player.status, LWPlayerStatusEnded);
    self.first.address = nil;
    [self.catalog publish];
    XCTAssertFalse(full.primary.enabled);
    [self.player resumeLive];
    XCTAssertEqual(self.player.attempts.count, 1U);
    XCTAssertFalse(full.hidden);
    self.first.address = [NSURL URLWithString:@"https://example.invalid/replacement?live=1"];
    [self.catalog publish];
    XCTAssertTrue(full.primary.enabled);
    full.volume.value = 0.25f;
    [self activate:full.volume target:full event:UIControlEventValueChanged];
    [self activate:full.primary target:full event:UIControlEventTouchUpInside];
    XCTAssertEqualObjects(self.player.latest.url, self.first.address);
    XCTAssertEqual(self.player.latest.volume, 0.25f);
    [self.player.latest startAudio];
    [self activate:full.primary target:full event:UIControlEventTouchUpInside];
    XCTAssertEqual(self.player.status, LWPlayerStatusPaused);
    [self activate:full.primary target:full event:UIControlEventTouchUpInside];
    XCTAssertEqual(self.player.status, LWPlayerStatusWaiting);
    XCTAssertEqual(self.player.attempts.count, 3U);
    [self activate:full.stopButton target:full event:UIControlEventTouchUpInside];
    XCTAssertTrue(full.hidden);
    XCTAssertTrue(self.player.latest.closed);
}

/// Only an event for the current channel or a successful publication may remove it.
- (void)testOfflineOutsideFilterAndFailedRefresh {
    [self.player requestIdentifier:self.first.channelId];
    [self.player.latest startAudio];
    self.catalog.failure = [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorNotConnectedToInternet userInfo:nil];
    [self.catalog publish];
    XCTAssertEqual(self.player.status, LWPlayerStatusPlaying);
    for (LWChannel *channel in @[self.second, self.first]) {
        [NSNotificationCenter.defaultCenter postNotificationName:LWPushNotificationChannelStateUpdated object:nil
                                                       userInfo:@{kUserInfoChannelIdKey:channel.channelId, kUserInfoChannelStateKey:@"offline"}];
        if (channel == self.second) XCTAssertEqual(self.player.status, LWPlayerStatusPlaying);
    }
    XCTAssertNil(self.player.currentChannel);
    XCTAssertFalse([self.player requestIdentifier:self.first.channelId]);
    self.catalog.failure = nil;
    [self.catalog publish];
    XCTAssertTrue([self.player requestIdentifier:self.first.channelId]);
    self.catalog.published = @[self.second];
    [self.catalog publish];
    XCTAssertNil(self.player.currentChannel);
}

/// Listener notifications are scoped to the current identity, even after reusing the full view.
- (void)testListenerUpdateAfterSwitch {
    [self.player requestIdentifier:self.first.channelId];
    LWPlayerPanel *mini = [[LWPlayerPanel alloc] initWithPlayer:self.player expand:^{ XCTFail(@"Unexpected presentation"); }];
    LWFullPlayerViewController *full = [[LWFullPlayerViewController alloc] initWithCompactPanel:mini favorites:nil];
    [full loadViewIfNeeded];
    [self.player requestIdentifier:self.second.channelId];
    [self.player answer:kResolvedStream status:kPlaylistOK];
    self.second.audience = 42;
    for (LWChannel *channel in @[self.second, self.first]) {
        [NSNotificationCenter.defaultCenter postNotificationName:LWPushNotificationChannelListenerCountUpdated object:nil
                                                       userInfo:@{kUserInfoChannelIdKey:channel.channelId, kUserInfoListenerCountKey:@(channel.listenerCount)}];
        XCTAssertEqualObjects(full.listeners.text, self.second.audienceText);
    }
}

/// Test persisted local gain independently of the stream and speaker volumes.
- (void)testPerPodcastVolumeAndGlobalVolume {
    self.first.address = [NSURL URLWithString:kResolvedStream];
    self.second.address = [NSURL URLWithString:@"https://media.invalid/second"];
    [self.player requestIdentifier:self.first.channelId];
    XCTAssertEqual(self.player.latest.volume, 0.75f);
    self.player.localVolume = 0.25f;
    [self.player requestIdentifier:self.second.channelId];
    XCTAssertEqual(self.player.latest.volume, 0.75f);
    self.player.localVolume = 2;
    XCTAssertEqual(self.player.latest.volume, 1);
    [self.player requestIdentifier:self.first.channelId];
    XCTAssertEqual(self.player.latest.volume, 0.25f);
    self.defaults.volumeLevelPersistenceBehaviour = LWPlayerVolumeLevelPersistenceBehaviourGlobal;
    self.player.localVolume = 0.5f;
    [self.player requestIdentifier:self.second.channelId];
    XCTAssertEqual(self.player.latest.volume, 0.5f);
    XCTAssertEqual([self.defaults playerVolumeForChannelId:self.first.channelId], 0.25f);
}

/**
 Attaches both layouts to a hidden XR-sized window using the offline transport.
 @returns The mini player followed by the full player, both ready for synthetic FFT readings.
 */
- (NSArray<LWPlayerPanel *> *)attachedPlayers {
    [self.player requestIdentifier:self.first.channelId];
    [self.player.latest startAudio];
    /// XR portrait dimensions and panel widths in points, independent of the test runner's display.
    const CGSize portrait = CGSizeMake(414, 896);
    const CGFloat miniWidth = 390;
    const CGFloat fullWidth = 378;
    self.meterHost = [[UIWindow alloc] initWithFrame:(CGRect){CGPointZero, portrait}];
    /// Only the mini player has an expansion action.
    LWPlayerPanel *mini = [[LWPlayerPanel alloc] initWithPlayer:self.player expand:^{ XCTFail(@"Unexpected presentation"); }];
    LWPlayerPanel *full = [[LWPlayerPanel alloc] initWithPlayer:self.player];
    for (LWPlayerPanel *panel in @[mini, full]) {
        [self.meterHost addSubview:panel];
        panel.frame = CGRectMake(0, 0, panel == mini ? miniWidth : fullWidth, panel.intrinsicContentSize.height);
        [panel layoutIfNeeded];
    }
    XCTAssertTrue(self.meterHost.hidden);
    return @[mini, full];
}

/**
 Builds a uniform bitmap without a catalog URL or an artwork request.
 @param color Opaque sample for the current simulated cover.
 @returns A decoded image that follows the production artwork setter.
 */
static UIImage *LWPlayerTestCover(UIColor *color) {
    /// A single point suffices because the whole image has the same color.
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(1, 1)];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [color setFill];
        [context fillRect:renderer.format.bounds];
    }];
}

/// Medium-bright covers used to turn tinted controls black or white.
- (void)testTintedControlsKeepTheCoverColor {
    LWSettingsPreferences *settings = [[LWSettingsPreferences alloc] initWithDefaults:self.defaults];
    settings.playerColor = LWSettingsPlayerColorDynamic;
    settings.tintsPlayerDecorations = YES;
    /// Less saturation reads as gray or white.
    const CGFloat visible = 0.15;
    const NSUInteger hues = 12;
    for (NSNumber *contrast in @[@(UIAccessibilityContrastNormal), @(UIAccessibilityContrastHigh)]) {
        UITraitCollection *traits = [UITraitCollection traitCollectionWithAccessibilityContrast:contrast.integerValue];
        for (NSUInteger index = 0; index < hues; index++) {
            for (NSNumber *saturation in @[@0.35, @0.6, @0.85]) {
                for (NSNumber *brightness in @[@0.3, @0.45, @0.6, @0.9]) {
                    UIColor *color = [UIColor colorWithHue:(CGFloat)index / hues saturation:saturation.doubleValue
                                                brightness:brightness.doubleValue alpha:1];
                    UIColor *ink = nil;
                    [LWPlayerPanel surfaceForCover:LWPlayerTestCover(color) preferences:settings traits:traits foreground:&ink];
                    CGFloat amount = 0, level = 0;
                    [ink getHue:NULL saturation:&amount brightness:&level alpha:NULL];
                    XCTAssertGreaterThan(amount, visible, @"%@", color);
                    XCTAssertGreaterThan(level, 0.9, @"%@", color);
                }
            }
        }
    }
}

/// The two panels reflect live settings changes without restarting playback or the analyzer.
- (void)testPanelPreferencesFollowCoverAndControlChanges {
    /// A separate settings object exercises notification delivery through the shared suite.
    LWSettingsPreferences *settings = [[LWSettingsPreferences alloc] initWithDefaults:self.defaults];
    NSArray<LWPlayerPanel *> *players = [self attachedPlayers];
    LWPlayerPanel *mini = players.firstObject;
    LWPlayerPanel *full = players.lastObject;
    /// Keep a reference to the original subscription and the missing-cover presentation.
    UIUpdateLink *link = full.spectrum.updateLink;
    UIColor *neutral = mini.surfaceColor;
    /// A passive destination mirrors the same image throughout the preference changes.
    LWArtworkView *mirror = LWArtworkView.new;
    [mini mirrorArtworkIn:mirror panel:full];
    settings.playerColor = LWSettingsPlayerColorDynamic;
    XCTAssertEqualObjects(full.surfaceColor, neutral);
    mini.art.image = LWPlayerTestCover(UIColor.blueColor);
    /// A blue cover needs light text. Every transport except the round primary uses the same ink.
    UIColor *cover = mini.surfaceColor;
    XCTAssertNotEqualObjects(cover, neutral);
    XCTAssertEqualObjects(full.surfaceColor, cover);
    XCTAssertEqualObjects(mini.title.textColor, UIColor.whiteColor);
    settings.tintsPlayerDecorations = YES;
    UIColor *ink = full.clock.textColor;
    /// Tinted controls can darken the panel, equally in both layouts.
    UIColor *tinted = full.surfaceColor;
    XCTAssertNotEqualObjects(ink, UIColor.whiteColor);
    XCTAssertEqualObjects(mini.title.textColor, ink);
    XCTAssertEqualObjects(full.primary.backgroundColor, ink);
    XCTAssertEqualObjects(full.primary.tintColor, tinted);
    XCTAssertEqualObjects(full.volume.minimumTrackTintColor, ink);
    for (LWPlayerPanel *panel in players) {
        XCTAssertEqualObjects(panel.surfaceColor, tinted);
        XCTAssertEqualObjects(panel.stopButton.tintColor, ink);
        XCTAssertEqualObjects(panel.spectrum.tintColor, ink);
        XCTAssertEqualObjects(panel.message.textColor, ink);
    }
    settings.playerColor = LWSettingsPlayerColorSystem;
    for (LWPlayerPanel *panel in players) XCTAssertEqualObjects(panel.surfaceColor, UIColor.systemBlueColor);
    settings.playerColor = LWSettingsPlayerColorNone;
    for (LWPlayerPanel *panel in players) XCTAssertEqualObjects(panel.surfaceColor, neutral);
    settings.playerColor = LWSettingsPlayerColorDynamic;
    XCTAssertEqualObjects(full.surfaceColor, tinted);
    XCTAssertEqualObjects(full.clock.textColor, ink);
    XCTAssertEqual(mirror.image, mini.art.image);
    XCTAssertNotNil(link);
    XCTAssertEqual(full.spectrum.updateLink, link);
    XCTAssertEqual(self.player.attempts.count, 1U);
}

/// Expansion takes the current image immediately. Late artwork and clearing affect the same two views.
- (void)testFullPlayerFollowsCurrentAndReplacementArtwork {
    /// Start with a cover before the full controller exists and enable tinting during playback.
    LWSettingsPreferences *settings = [[LWSettingsPreferences alloc] initWithDefaults:self.defaults];
    [self.player requestIdentifier:self.first.channelId];
    LWPlayerPanel *mini = [[LWPlayerPanel alloc] initWithPlayer:self.player expand:^{ XCTFail(@"Unexpected presentation"); }];
    UIColor *neutral = mini.surfaceColor;
    mini.art.image = LWPlayerTestCover(UIColor.redColor);
    XCTAssertEqualObjects(mini.surfaceColor, neutral);
    settings.playerColor = LWSettingsPlayerColorDynamic;
    UIColor *first = mini.surfaceColor;
    XCTAssertNotEqualObjects(first, neutral);
    LWFullPlayerViewController *full = [[LWFullPlayerViewController alloc] initWithCompactPanel:mini favorites:nil];
    [full loadViewIfNeeded];
    XCTAssertEqualObjects(full.panel.surfaceColor, first);
    XCTAssertEqualObjects(full.panel.spinner.color, first);
    /// The brighter replacement needs dark text. The retry label must release the inverted circle colors.
    mini.art.image = LWPlayerTestCover(UIColor.yellowColor);
    XCTAssertEqual(full.cover.artwork.image, mini.art.image);
    XCTAssertNotEqualObjects(mini.surfaceColor, first);
    XCTAssertEqualObjects(full.panel.surfaceColor, mini.surfaceColor);
    XCTAssertEqualObjects(full.panel.clock.textColor, UIColor.blackColor);
    [self.player.latest interrupt];
    XCTAssertEqualObjects(full.panel.primary.tintColor, full.panel.clock.textColor);
    XCTAssertEqualObjects(full.panel.primary.backgroundColor, UIColor.clearColor);
    [self.player stop];
    XCTAssertEqualObjects(mini.surfaceColor, neutral);
    XCTAssertEqualObjects(full.panel.surfaceColor, neutral);
}

/// Only real artwork in Dynamic mode lights the entire full player while the same presentation stays open.
- (void)testOnlyFullPlayerShowsEdgeToEdgeCloudsForDynamicArtwork {
    /// Both panels observe changes in the isolated playback suite.
    LWSettingsPreferences *settings = [[LWSettingsPreferences alloc] initWithDefaults:self.defaults];
    XCTAssertTrue([self.player requestIdentifier:self.first.channelId]);
    /// The compact player owns the only artwork binding, including the initial fallback symbol.
    LWPlayerPanel *mini = [[LWPlayerPanel alloc] initWithPlayer:self.player expand:^{ XCTFail(@"Unexpected presentation"); }];
    UIImage *placeholder = mini.art.image;
    XCTAssertTrue(placeholder.isSymbolImage);
    /// A hidden XR host keeps the screen bounds distinct from the area available to the controls.
    const CGRect portrait = CGRectMake(0, 0, 414, 896);
    const UIEdgeInsets safeInsets = UIEdgeInsetsMake(44, 0, 34, 0);
    self.meterHost = [[UIWindow alloc] initWithFrame:portrait];
    [self.meterHost addSubview:mini];
    mini.frame = CGRectMake(0, 0, CGRectGetWidth(portrait), mini.intrinsicContentSize.height);
    [mini layoutIfNeeded];
    /// Keep the controller and its original background alive through both cover deliveries.
    LWFullPlayerViewController *full = [[LWFullPlayerViewController alloc] initWithCompactPanel:mini favorites:nil];
    [self.meterHost addSubview:full.view];
    full.view.frame = portrait;
    full.additionalSafeAreaInsets = safeInsets;
    [full.view layoutIfNeeded];
    XCTAssertTrue(CGRectEqualToRect(full.view.bounds, portrait));
    XCTAssertFalse(CGRectEqualToRect(full.view.safeAreaLayoutGuide.layoutFrame, full.view.bounds));

    LWCoverClouds *clouds = [full valueForKey:@"clouds"];
    /// The scroll view contains the transport and must leave the background visible.
    UIScrollView *scroll = [full valueForKey:@"scroll"];
    XCTAssertEqual(scroll.superview, full.view);
    XCTAssertTrue([full.panel isDescendantOfView:scroll]);
    settings.playerColor = LWSettingsPlayerColorDynamic;
    XCTAssertNil(clouds.colors);

    /// Distinct bitmaps must change the colors even though the channel stays the same.
    NSArray *previous = nil;
    for (UIColor *sample in @[UIColor.redColor, UIColor.blueColor]) {
        mini.art.image = LWPlayerTestCover(sample);
        [full.view layoutIfNeeded];
        /// Check the visible background behind both the collapse button and the scrolling controls.
        XCTAssertEqual(full.view.subviews.firstObject, clouds);
        XCTAssertTrue(CGRectEqualToRect(clouds.frame, full.view.bounds));
        XCTAssertEqualObjects(scroll.backgroundColor, UIColor.clearColor);
        XCTAssertEqualObjects(mini.surfaceColor, full.panel.surfaceColor);
        XCTAssertEqual(clouds.colors.count, 1U);
        XCTAssertNotEqualObjects(clouds.colors, previous);
        previous = clouds.colors;
    }

    /// Each mode must clear active clouds even with a decoded cover still present.
    for (NSNumber *mode in @[@(LWSettingsPlayerColorNone), @(LWSettingsPlayerColorSystem)]) {
        settings.playerColor = mode.integerValue;
        XCTAssertNil(clouds.colors);
        settings.playerColor = LWSettingsPlayerColorDynamic;
        XCTAssertEqualObjects(clouds.colors, previous);
    }
    mini.art.image = placeholder;
    XCTAssertNil(clouds.colors);
}

/// Waiting for a drawable on the main thread froze the whole app on iOS 18 while the sound went on.
- (void)testMissingDrawablesNeverBlockTheMainThread {
    self.meterHost = [[UIWindow alloc] initWithFrame:CGRectMake(0, 0, 100, 100)];
    LWStarvedClouds *clouds = [[LWStarvedClouds alloc] initWithFrame:self.meterHost.bounds];
    LWStarvedLayer *layer = (LWStarvedLayer *)clouds.layer;
    layer.gate = dispatch_semaphore_create(0);
    XCTestExpectation *first = [self expectationWithDescription:@"First frame"], *second = [self expectationWithDescription:@"Latest frame"];
    __block NSUInteger count = 0;
    layer.requested = ^(BOOL main) {
        XCTAssertFalse(main);
        count++;
        [count == 1 ? first : second fulfill];
    };
    [self.meterHost addSubview:clouds];
    [clouds layoutIfNeeded];
    [clouds setValue:NSObject.new forKey:@"pipeline"];
    [clouds draw];
    [self waitForExpectations:@[first] timeout:2];
    /// Frames requested meanwhile collapse into one, which follows once the first is settled.
    for (NSUInteger index = 0; index < 5; index++) [clouds draw];
    XCTAssertEqual(count, 1U);
    dispatch_semaphore_signal(layer.gate);
    [self waitForExpectations:@[second] timeout:2];
    dispatch_semaphore_signal(layer.gate);
    XCTAssertEqual(count, 2U);
}

/// Details show the clouds before playback and follow the same setting as the player.
- (void)testDetailsShowCloudsForDynamicColor {
    LWSettingsPreferences *settings = [[LWSettingsPreferences alloc] initWithDefaults:self.defaults];
    LWPodcastDetailsViewController *details = LWPodcastDetailsViewController.new;
    [details setValue:settings forKey:@"preferences"];
    [details loadViewIfNeeded];
    LWCoverClouds *clouds = [details valueForKey:@"clouds"];
    LWPodcastCover *cover = [details valueForKey:@"cover"];
    cover.artwork.image = LWPlayerTestCover(UIColor.redColor);
    XCTAssertNil(clouds.colors);
    settings.playerColor = LWSettingsPlayerColorDynamic;
    XCTAssertEqual(clouds.colors.count, 1U);
    cover.artwork.image = [UIImage systemImageNamed:@"mic.fill"];
    XCTAssertNil(clouds.colors);
}

/// The buttons take the color the player has for this cover, even while another podcast plays.
- (void)testDetailButtonsFollowTheOpenedPodcast {
    LWSettingsPreferences *settings = [[LWSettingsPreferences alloc] initWithDefaults:self.defaults];
    settings.playerColor = LWSettingsPlayerColorDynamic;
    LWPlayerPanel *mini = [[LWPlayerPanel alloc] initWithPlayer:self.player expand:^{}];
    LWPodcastDetailsViewController *details = LWPodcastDetailsViewController.new;
    [details setValue:settings forKey:@"preferences"];
    [details loadViewIfNeeded];
    [[details valueForKey:@"actions"] addArrangedSubview:[details valueForKey:@"followButton"]];
    UIButton *button = [[details valueForKey:@"actions"] arrangedSubviews].firstObject;
    LWPodcastCover *cover = [details valueForKey:@"cover"];
    cover.artwork.image = LWPlayerTestCover(UIColor.redColor);
    UIColor *own = button.tintColor;
    [self.player requestIdentifier:self.first.channelId];
    mini.art.image = LWPlayerTestCover(UIColor.redColor);
    XCTAssertEqualObjects(mini.surfaceColor, own);
    mini.art.image = LWPlayerTestCover(UIColor.blueColor);
    XCTAssertNotEqualObjects(mini.surfaceColor, own);
    XCTAssertEqualObjects(button.tintColor, own);
    cover.artwork.image = LWPlayerTestCover(UIColor.blueColor);
    for (NSNumber *mode in @[@(LWSettingsPlayerColorSystem), @(LWSettingsPlayerColorNone), @(LWSettingsPlayerColorDynamic)]) {
        settings.playerColor = mode.integerValue;
        XCTAssertEqualObjects(button.tintColor, mini.surfaceColor);
        XCTAssertEqualObjects(button.configuration.baseForegroundColor, mini.foreground);
    }
    [self.player stop];
}

/// The larger of two vivid areas comes first. A thin line is too small to become a cloud.
- (void)testCloudsUseTheMainColorsOfTheCover {
    LWSettingsPreferences *settings = [[LWSettingsPreferences alloc] initWithDefaults:self.defaults];
    settings.playerColor = LWSettingsPlayerColorDynamic;
    [self.player requestIdentifier:self.first.channelId];
    LWPlayerPanel *mini = [[LWPlayerPanel alloc] initWithPlayer:self.player expand:^{}];
    UIGraphicsImageRendererFormat *format = UIGraphicsImageRendererFormat.preferredFormat;
    format.scale = 1;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(240, 240) format:format];
    mini.art.image = [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [UIColor.blueColor setFill];
        [context fillRect:CGRectMake(0, 0, 240, 160)];
        [UIColor.redColor setFill];
        [context fillRect:CGRectMake(0, 160, 240, 80)];
        [UIColor.greenColor setFill];
        [context fillRect:CGRectMake(0, 0, 20, 20)];
    }];
    LWFullPlayerViewController *full = [[LWFullPlayerViewController alloc] initWithCompactPanel:mini favorites:nil];
    [full loadViewIfNeeded];
    NSArray<UIColor *> *colors = [[full valueForKey:@"clouds"] colors];
    XCTAssertEqual(colors.count, 2U);
    CGFloat hue = 0;
    [colors.firstObject getHue:&hue saturation:NULL brightness:NULL alpha:NULL];
    XCTAssertEqualWithAccuracy(hue, 2.0 / 3, 0.01);
}

/// Each synthetic window supplies the full FFT input to both players.
static const NSUInteger LWAnalyzerBandCount = 64;
/// The mini player groups four or five adjacent input bands per column.
static const NSUInteger LWMiniGroupCount = 14;
/// Each full player column represents one input band or two adjacent bands.
static const NSUInteger LWFullGroupCount = 34;
/// The first display tick at `32 ms` must show the entire transient in either layout.
static const NSTimeInterval LWAnalyzerRise = 0.032;

/**
 Builds a complete FFT window with isolated readings at opposite ends of the spectrum.
 @param low Normalized transient in the lowest band.
 @param high Normalized reference level in the highest band.
 @returns A window with silence in every intervening band, including entire display groups.
 */
static NSArray<NSNumber *> *LWAnalyzerWindow(NSNumber *low, NSNumber *high) {
    NSMutableArray<NSNumber *> *samples = [NSMutableArray arrayWithObject:low];
    while (samples.count < LWAnalyzerBandCount - 1) [samples addObject:@0];
    [samples addObject:high];
    return samples;
}

/// Each style preserves the XR gaps and touch areas while showing a distinct peak in every column.
- (void)testAnalyzerColumnWidthsAndTouchAreas {
    /// The hit regions include all gaps and the vertical padding of the mini player.
    const CGSize miniTouch = CGSizeMake(66, 61);
    const CGSize fullTouch = CGSizeMake(314, 57);
    const CGFloat tolerance = 0.0001;
    /// One window exercises the actual subscription and grouping in both panels.
    NSArray<LWPlayerPanel *> *players = [self attachedPlayers];
    XCTAssertNotNil(self.player.latest.spectrumHandler);
    if (!self.player.latest.spectrumHandler) return;
    /// A rising ramp identifies each group by its loudest input even when group sizes vary in both players.
    NSMutableArray<NSNumber *> *ramp = [NSMutableArray arrayWithCapacity:LWAnalyzerBandCount];
    for (NSUInteger band = 1; band <= LWAnalyzerBandCount; band++) [ramp addObject:@((double)band / LWAnalyzerBandCount)];
    self.player.latest.spectrumHandler(ramp);
    for (LWPlayerPanel *panel in players) {
        [panel.spectrum updateWithSamples:nil atTime:panel.spectrum.lastSampleTime + LWAnalyzerRise];
    }
    for (NSNumber *style in @[@(LWSpectrumStyleFromTheFloor), @(LWSpectrumStyleFromTheMiddle)]) {
        self.player.spectrumStyle = style.integerValue;
        for (LWPlayerPanel *panel in players) {
            /// Each panel groups the same ramp independently inside its own touch area.
            LWPlayerSpectrum *meter = panel.spectrum;
            BOOL mini = panel == players.firstObject;
            CGSize touch = mini ? miniTouch : fullTouch;
            NSUInteger groups = mini ? LWMiniGroupCount : LWFullGroupCount;
            /// XR dimensions in points, independent of the drawing constants.
            CGFloat width = mini ? 2.140285714286 : 4.132794117647;
            CGFloat gap = mini ? 2.574 : 5.1025;
            CGFloat slot = touch.width / groups;
            XCTAssertTrue(CGSizeEqualToSize(meter.bounds.size, touch));
            XCTAssertEqual(meter.bands.count, groups);
            for (NSUInteger index = 0; index < meter.bands.count; index++) {
                /// The last input in each group is the only one with the expected peak.
                NSUInteger lastBand = (index + 1) * LWAnalyzerBandCount / groups;
                XCTAssertEqualWithAccuracy(meter.bands[index].doubleValue, (double)lastBand / LWAnalyzerBandCount, tolerance);
                /// Centering every column also checks both outside margins.
                CGRect column = [meter columnAtIndex:index];
                XCTAssertEqualWithAccuracy(CGRectGetWidth(column), width, tolerance);
                if (index > 0) {
                    CGRect previous = [meter columnAtIndex:index - 1];
                    XCTAssertEqualWithAccuracy(CGRectGetMinX(column) - CGRectGetMaxX(previous), gap, tolerance);
                }
                XCTAssertEqualWithAccuracy(CGRectGetMidX(column), index * slot + slot / 2, tolerance);
                XCTAssertEqualWithAccuracy(CGRectGetMidY(column), touch.height / 2, tolerance);
            }
            if (!meter.bands.count) continue;
            /// Half scale reaches `30%` of the column height on either side of the center.
            CGRect column = [meter columnAtIndex:0];
            /// Only the mini player distinguishes the height of the two styles.
            CGFloat miniHeight = style.integerValue == LWSpectrumStyleFromTheMiddle ? 34 : 26;
            XCTAssertEqualWithAccuracy(CGRectGetHeight(column), mini ? miniHeight : touch.height, tolerance);
            const CGFloat halfScale = 0.5;
            const CGFloat minimumHeight = 2;
            CGRect bar = [meter barRectForLevel:halfScale inColumn:column];
            if (style.integerValue == LWSpectrumStyleFromTheMiddle) {
                /// The symmetric edges also pin the center in the padded mini player.
                CGFloat excursion = CGRectGetHeight(column) * 0.3;
                XCTAssertEqualWithAccuracy(CGRectGetMinY(bar), CGRectGetMidY(column) - excursion, tolerance);
                XCTAssertEqualWithAccuracy(CGRectGetMaxY(bar), CGRectGetMidY(column) + excursion, tolerance);
            } else {
                XCTAssertEqualWithAccuracy(CGRectGetHeight(bar), CGRectGetHeight(column) * halfScale, tolerance);
                XCTAssertEqualWithAccuracy(CGRectGetMaxY(bar), CGRectGetMaxY(column), tolerance);
            }
            XCTAssertTrue(CGRectEqualToRect([meter barRectForLevel:1 inColumn:column], column));
            XCTAssertEqualWithAccuracy(CGRectGetHeight([meter barRectForLevel:0 inColumn:column]), minimumHeight, tolerance);
        }
    }
}

/// Equal distances from the center must have equal opacity across amplitudes and player layouts.
- (void)testCenteredAnalyzerShadingUsesFullColumnHeight {
    /// Four pixels per point keep each sample inside even the narrow mini player bars.
    const CGFloat scale = 4;
    /// Allow for pixel centers and rounding in the eight-bit alpha channel.
    const CGFloat tolerance = 4;
    CGFloat referenceTip = 0;
    NSArray<LWPlayerPanel *> *players = [self attachedPlayers];
    self.player.spectrumStyle = LWSpectrumStyleFromTheMiddle;
    for (LWPlayerPanel *panel in players) {
        /// Vary the tallest bar too, so scaling the gradient to the combined path also fails.
        LWPlayerSpectrum *meter = panel.spectrum;
        NSNumber *peak = panel == players.firstObject ? @1 : @0.75;
        [meter updateWithSamples:LWAnalyzerWindow(peak, @0.5) atTime:1];
        [meter updateWithSamples:nil atTime:1 + LWAnalyzerRise];
        XCTAssertGreaterThan(meter.bands.count, 1U);
        if (meter.bands.count < 2) continue;
        CGRect tall = [meter columnAtIndex:0];
        CGRect shortColumn = [meter columnAtIndex:meter.bands.count - 1];
        /// Render the actual paths into transparent RGBA pixels without a window snapshot.
        CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
        CGContextRef bitmap = CGBitmapContextCreate(NULL, (size_t)(meter.bounds.size.width * scale), (size_t)(meter.bounds.size.height * scale),
                                                   8, 0, space, kCGBitmapByteOrder32Big | (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
        CGColorSpaceRelease(space);
        XCTAssertTrue(bitmap != NULL);
        if (!bitmap) continue;
        CGContextScaleCTM(bitmap, scale, scale);
        CGContextClearRect(bitmap, meter.bounds);
        UIGraphicsPushContext(bitmap);
        [meter drawRect:meter.bounds];
        UIGraphicsPopContext();
        /// Sample the centerline of each bar away from antialiased corners.
        const uint8_t *pixels = CGBitmapContextGetData(bitmap);
        size_t stride = CGBitmapContextGetBytesPerRow(bitmap);
        CGFloat (^opacity)(CGRect, CGFloat) = ^CGFloat(CGRect column, CGFloat offset) {
            size_t row = (size_t)((CGRectGetMidY(column) + offset) * scale);
            size_t pixel = (size_t)(CGRectGetMidX(column) * scale);
            return pixels[row * stride + 4 * pixel + 3];
        };
        /// Equal steps stay inside the tall bar but the second step clears the short bar.
        CGFloat step = CGRectGetHeight(tall) / 5;
        CGFloat center = opacity(tall, 0);
        CGFloat inner = opacity(tall, step);
        CGFloat outer = opacity(tall, 2 * step);
        XCTAssertGreaterThan(center, inner);
        XCTAssertGreaterThan(inner, outer);
        XCTAssertGreaterThan(outer, 0);
        XCTAssertEqualWithAccuracy(center - inner, inner - outer, tolerance);
        XCTAssertEqualWithAccuracy(opacity(tall, -2 * step), outer, tolerance);
        XCTAssertEqualWithAccuracy(opacity(shortColumn, step), inner, tolerance);
        XCTAssertEqualWithAccuracy(opacity(shortColumn, -step), inner, tolerance);
        XCTAssertEqual(opacity(shortColumn, 2 * step), 0);
        if (referenceTip) XCTAssertEqualWithAccuracy(outer, referenceTip, tolerance);
        referenceTip = outer;
        CGContextRelease(bitmap);
    }
}

/// A short peak survives several windows in one turn. Quiet groups never borrow another group's peak.
- (void)testAnalyzerBurstPeaksAndTimedRelease {
    /// The strongest window is inside the burst. The two groups settle toward different levels.
    NSArray<NSNumber *> *burst = @[@0.6, @1, @0.36, @0.216];
    const NSTimeInterval start = 1;
    /// Both layouts reach the same peak time even with new audio during the rise.
    const NSTimeInterval peakTime = start + LWAnalyzerRise;
    /// After each `40 ms` interval the remaining distance shrinks by the same factor.
    const NSTimeInterval decay = 0.04;
    /// Even a full-scale floor mark has reached silence after this gap.
    const NSTimeInterval idleGap = 3;
    const CGFloat tolerance = 0.0001;
    /// The two panels receive different numbers of display ticks over the same elapsed time.
    NSArray<LWPlayerPanel *> *players = [self attachedPlayers];
    for (NSNumber *style in @[@(LWSpectrumStyleFromTheFloor), @(LWSpectrumStyleFromTheMiddle)]) {
        self.player.spectrumStyle = style.integerValue;
        for (LWPlayerPanel *panel in players) {
            /// Each run starts with an empty subscription and uses the same simulated clock.
            LWPlayerSpectrum *meter = panel.spectrum;
            panel.hidden = YES;
            panel.hidden = NO;
            XCTAssertFalse(meter.updateLink.enabled);
            for (NSNumber *level in burst) [meter updateWithSamples:LWAnalyzerWindow(level, @0.5) atTime:start];
            XCTAssertTrue(meter.updateLink.enabled);
            /// The first frame already moves, and quieter windows cannot postpone either peak.
            XCTAssertEqualWithAccuracy(meter.bands.firstObject.doubleValue, 0.25, tolerance);
            [meter updateWithSamples:LWAnalyzerWindow(burst.lastObject, @0) atTime:start + LWAnalyzerRise / 2];
            XCTAssertEqualWithAccuracy(meter.bands.firstObject.doubleValue, 0.625, tolerance);
            [meter updateWithSamples:LWAnalyzerWindow(burst.lastObject, @0) atTime:peakTime];
            [meter updateWithSamples:nil atTime:peakTime];
            XCTAssertEqualObjects(meter.bands.firstObject, @1);
            XCTAssertEqualObjects(meter.bands.lastObject, @0.5);
            /// Check both distances after one and two time constants, including a nonzero destination.
            if (panel == players.firstObject) [meter updateWithSamples:nil atTime:peakTime + decay / 2];
            [meter updateWithSamples:nil atTime:peakTime + decay];
            XCTAssertEqualWithAccuracy(meter.bands.firstObject.doubleValue, 0.504417, tolerance);
            XCTAssertEqualWithAccuracy(meter.bands.lastObject.doubleValue, 0.183940, tolerance);
            if (style.integerValue == LWSpectrumStyleFromTheFloor) {
                XCTAssertEqualWithAccuracy(meter.levels.peaks.firstObject.doubleValue, 0.98, tolerance);
            }
            /// A new transient can start during release. An older delivery cannot replace it.
            const NSTimeInterval next = peakTime + 2 * decay;
            [meter updateWithSamples:nil atTime:next];
            XCTAssertEqualWithAccuracy(meter.bands.firstObject.doubleValue, 0.322103, tolerance);
            XCTAssertEqualWithAccuracy(meter.bands.lastObject.doubleValue, 0.067668, tolerance);
            for (NSUInteger index = 1; index + 1 < meter.bands.count; index++) XCTAssertEqualObjects(meter.bands[index], @0);
            [meter updateWithSamples:LWAnalyzerWindow(@0.9, @0) atTime:next];
            [meter updateWithSamples:LWAnalyzerWindow(@0, @1) atTime:start];
            XCTAssertGreaterThan(meter.bands.firstObject.doubleValue, 0.322103);
            XCTAssertLessThan(meter.bands.firstObject.doubleValue, 0.9);
            /// Audio can arrive after the deadline and before a delayed display tick.
            [meter updateWithSamples:LWAnalyzerWindow(@0.2, @0) atTime:next + LWAnalyzerRise];
            [meter updateWithSamples:nil atTime:next + decay];
            XCTAssertEqualObjects(meter.bands.firstObject, @0.9);
            XCTAssertLessThan(meter.bands.lastObject.doubleValue, 0.067668);
            /// Only the mini player gets a frame at expiration. Both then decay toward silence for `40 ms`.
            const NSTimeInterval expiry = next + LWAnalyzerRise + 0.15;
            if (panel == players.firstObject) [meter updateWithSamples:nil atTime:expiry];
            [meter updateWithSamples:nil atTime:expiry + decay];
            XCTAssertEqualWithAccuracy(meter.bands.firstObject.doubleValue, 0.080973, tolerance);
            /// Once the bars settle, only a falling floor mark can still need frames.
            [meter updateWithSamples:nil atTime:expiry + 6 * decay];
            XCTAssertEqualObjects(meter.bands.firstObject, @0);
            XCTAssertEqual(meter.updateLink.enabled, style.integerValue == LWSpectrumStyleFromTheFloor);
            /// Without further input even the last sustained reading and its mark expire.
            [meter updateWithSamples:nil atTime:start + idleGap];
            for (NSNumber *level in meter.bands) XCTAssertEqualObjects(level, @0);
            XCTAssertFalse(meter.updateLink.enabled);
        }
    }
}

/// Backgrounding, pausing and detaching discard pending motion without touching audio output.
- (void)testAnalyzerResetsAcrossScenePauseAndDetach {
    /// Exercise a single watcher so a missing release is visible on the stream.
    NSArray<LWPlayerPanel *> *players = [self attachedPlayers];
    [players.firstObject removeFromSuperview];
    LWPlayerSpectrum *meter = players.lastObject.spectrum;
    void (^deliver)(NSArray<NSNumber *> *) = self.player.latest.spectrumHandler;
    XCTAssertNotNil(deliver);
    if (!deliver) return;
    deliver(@[@1]);
    UIUpdateLink *link = meter.updateLink;
    XCTAssertTrue(link.enabled);
    [meter sceneChanged:[NSNotification notificationWithName:UISceneDidEnterBackgroundNotification object:meter.window.windowScene]];
    [self.player publishPlayback];
    deliver(@[@1]);
    XCTAssertNil(self.player.latest.spectrumHandler);
    XCTAssertFalse(self.player.latest.closed);
    XCTAssertFalse(link.enabled);
    XCTAssertEqual(meter.bands.count, 0U);
    [meter sceneChanged:[NSNotification notificationWithName:UISceneDidActivateNotification object:meter.window.windowScene]];
    XCTAssertNotEqual(meter.updateLink, link);
    XCTAssertEqual(meter.levels.peaks.count, 0U);
    XCTAssertFalse(meter.updateLink.enabled);
    /// A pending peak from the backgrounded subscription must not reappear after activation.
    [meter updateWithSamples:@[@0] atTime:1];
    [meter updateWithSamples:nil atTime:1 + LWAnalyzerRise];
    XCTAssertEqualObjects(meter.bands, @[@0]);
    XCTAssertFalse(meter.updateLink.enabled);
    [meter updateWithSamples:@[@1] atTime:1 + LWAnalyzerRise];
    XCTAssertTrue(meter.updateLink.enabled);
    [self.player pause];
    XCTAssertNil(meter.updateLink);
    XCTAssertEqual(meter.bands.count, 0U);
    [self.player resumeLive];
    [self.player.latest startAudio];
    deliver(@[@1]);
    XCTAssertEqual(meter.bands.count, 0U);
    [meter updateWithSamples:@[@1] atTime:1];
    XCTAssertTrue(meter.updateLink.enabled);
    [players.lastObject removeFromSuperview];
    XCTAssertNil(meter.updateLink);
    XCTAssertEqual(meter.bands.count, 0U);
    XCTAssertNil(self.player.latest.spectrumHandler);
}

/// The detached host never becomes key or visible. It exercises attachment and hiding independently.
- (void)testAnalyzerSwitchReleasesBothWatchersAndPreservesStream {
    NSArray<LWPlayerPanel *> *players = [self attachedPlayers];
    LWPlayerPanel *mini = players.firstObject;
    LWPlayerPanel *full = players.lastObject;
    void (^deliver)(NSArray<NSNumber *> *) = self.player.latest.spectrumHandler;
    XCTAssertNotNil(deliver);
    if (!deliver) return;
    /// A narrow peak at the last input band must reach both displays.
    NSArray<NSNumber *> *samples = LWAnalyzerWindow(@0, @1);
    deliver(samples);
    XCTAssertEqual(mini.spectrum.bands.count, LWMiniGroupCount);
    XCTAssertEqual(full.spectrum.bands.count, LWFullGroupCount);
    /// Only the first frame arrives before the style switch.
    for (LWPlayerPanel *panel in players) {
        XCTAssertGreaterThan(panel.spectrum.bands.lastObject.doubleValue, 0);
        XCTAssertLessThan(panel.spectrum.bands.lastObject.doubleValue, 1);
    }
    XCTAssertEqual(self.player.spectrumStyle, LWSpectrumStyleFromTheFloor);
    [self activate:mini.spectrum target:mini.spectrum event:UIControlEventTouchUpInside];
    XCTAssertEqual(self.player.spectrumStyle, LWSpectrumStyleFromTheMiddle);
    XCTAssertEqualObjects(full.spectrum.accessibilityValue, mini.spectrum.accessibilityValue);
    for (LWPlayerPanel *panel in players) {
        [panel.spectrum updateWithSamples:nil atTime:panel.spectrum.lastSampleTime + LWAnalyzerRise];
        XCTAssertEqualObjects(panel.spectrum.bands.lastObject, @1);
    }
    /// Use the same property as the appearance switch with both subscriptions still active.
    LWSettingsPreferences *settings = [[LWSettingsPreferences alloc] initWithDefaults:self.defaults];
    settings.defaults.showsSpectrumAnalyzer = NO;
    XCTAssertNil(self.player.latest.spectrumHandler);
    deliver(samples);
    XCTAssertEqual(mini.spectrum.bands.count, 0U);
    XCTAssertEqual(full.spectrum.bands.count, 0U);
    XCTAssertTrue(mini.spectrum.hidden);
    XCTAssertTrue(full.spectrum.hidden);
    XCTAssertNil(mini.spectrum.updateLink);
    XCTAssertNil(full.spectrum.updateLink);
    XCTAssertFalse(self.player.latest.closed);
    XCTAssertLessThan(full.intrinsicContentSize.height, LWPlayerPanel.expandedHeight);
    settings.defaults.showsSpectrumAnalyzer = YES;
    XCTAssertNotNil(self.player.latest.spectrumHandler);
    XCTAssertEqual(self.player.spectrumStyle, LWSpectrumStyleFromTheMiddle);
    for (LWPlayerPanel *panel in players) {
        XCTAssertFalse(panel.spectrum.hidden);
        XCTAssertNotNil(panel.spectrum.updateLink);
    }
    /// Switching again with the mini player hidden must only restore demand for the full player.
    mini.hidden = YES;
    XCTAssertNotNil(self.player.latest.spectrumHandler);
    settings.defaults.showsSpectrumAnalyzer = NO;
    XCTAssertTrue(mini.spectrum.hidden);
    XCTAssertNil(self.player.latest.spectrumHandler);
    settings.defaults.showsSpectrumAnalyzer = YES;
    XCTAssertNil(mini.spectrum.updateLink);
    XCTAssertNotNil(self.player.latest.spectrumHandler);
    [full removeFromSuperview];
    XCTAssertNil(self.player.latest.spectrumHandler);
    mini.hidden = NO;
    XCTAssertNotNil(self.player.latest.spectrumHandler);
    LWOfflinePlayer *reopened = [[LWOfflinePlayer alloc] initWithCatalog:self.catalog defaults:self.defaults];
    XCTAssertEqual(reopened.spectrumStyle, LWSpectrumStyleFromTheMiddle);
}

/// An update keeps the analyzer off across podcasts. Turning it on brings back the style chosen before the update.
- (void)testStoredAnalyzerChoicesSurviveAnUpdateInBothPlayers {
    /// Use the keys on disk so an incompatible change to the storage format fails here.
    [self.defaults setBool:NO forKey:@"ShowsSpectrumAnalyzer"];
    [self.defaults setInteger:LWSpectrumStyleFromTheMiddle forKey:@"SpectrumStyle"];
    self.second.address = [NSURL URLWithString:kResolvedStream];
    NSArray<LWPlayerPanel *> *players = [self attachedPlayers];
    XCTAssertNil(self.player.latest.spectrumHandler);
    LWOfflineStream *previous = self.player.latest;
    [self.player requestIdentifier:self.second.channelId];
    [self.player.latest startAudio];
    XCTAssertNotEqual(self.player.latest, previous);
    XCTAssertNil(self.player.latest.spectrumHandler);
    for (LWPlayerPanel *panel in players) {
        XCTAssertTrue(panel.spectrum.hidden);
        XCTAssertNil(panel.spectrum.updateLink);
    }
    self.defaults.showsSpectrumAnalyzer = YES;
    XCTAssertNotNil(self.player.latest.spectrumHandler);
    for (LWPlayerPanel *panel in players) {
        XCTAssertFalse(panel.spectrum.hidden);
        XCTAssertNotNil(panel.spectrum.updateLink);
        XCTAssertEqualObjects([panel.spectrum valueForKey:@"style"], @(LWSpectrumStyleFromTheMiddle));
    }
}

/// Peak decay is independent of sample cadence. Resizing resets unrelated peak histories.
- (void)testGroupedPeaksAndDecay {
    NSArray *bands = [LWSpectrumLevels bands:@[@0.25, @1, @0.5, @0] groupedInto:2];
    XCTAssertEqualObjects(bands, (@[@1, @0.5]));
    LWSpectrumLevels *levels = LWSpectrumLevels.new;
    [levels updateWithBands:bands atTime:1];
    [levels updateWithBands:@[@0, @0] atTime:1.5];
    XCTAssertEqualObjects(levels.peaks, (@[@0.75, @0.25]));
    [levels updateWithBands:@[@0] atTime:2];
    XCTAssertEqualObjects(levels.peaks, @[@0]);
}
@end
