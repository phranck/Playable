//
//  LWShelfCatalogTests.m
//  The catalog, the listener and the player as the shelf sees them.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <XCTest/XCTest.h>
#import "LWPrivateInterfaces.h"
#import "LWAccountPage.h"
#import "LWApplicationDelegate.h"
#import "LWCatalogNotifications.h"
#import "LWLiveCard.h"
#import "LWPlayer.h"
#import "LWPodcastCard.h"
#import "LWShareLink.h"
#import "LWShelfCatalog.h"
#import "LWShelfHotspot.h"
#import "LWShelfPages.h"
#import "LWShelfPlayerFixture.h"
#import "LWShelfPlayerView.h"
#import "LWSettingsView.h"
#import "LWShelfView.h"
#import "LWShelfWindow.h"
#import "LWUserManager.h"
#import "PFUser+Playable.h"
#import "XCTestCase+Playable.h"

@interface LWChannelManager (ShelfFixture)
- (instancetype)initSingleton;
@end
@interface LWUserManager (ShelfFixture)
- (instancetype)initSingleton;
@end
@interface LWApplicationDelegate (ShelfFixture)
- (NSWindow *)newMainWindow;
@end

/// Publishes podcasts without a server.
@interface LWShelfTestCatalog : LWChannelManager
@property (nonatomic, copy) NSArray<LWChannel *> *live;
@property (nonatomic, copy) NSArray<LWChannel *> *offline;
@property (nonatomic, strong) NSError *failure;
@property (nonatomic) NSUInteger refreshes;
@end
@implementation LWShelfTestCatalog
- (NSArray<LWChannel *> *)liveChannels { return self.live; }
- (NSError *)lastError { return self.failure; }
- (void)refreshWithCompletion:(LWCatalogResultHandler)completion { self.refreshes++; }
- (NSDictionary *)channelsMatchingSearchTerm:(NSString *)term favoriteIDs:(NSSet *)favoriteIDs {
    return @{@(LWChannelSectionLive): self.live ?: @[], @(LWChannelSectionOffline): self.offline ?: @[]};
}
- (LWChannel *)podcastWithId:(NSString *)channelId {
    for (LWChannel *podcast in [(self.live ?: @[]) arrayByAddingObjectsFromArray:self.offline ?: @[]]) {
        if ([podcast memberWithId:channelId]) return podcast;
    }
    return nil;
}
@end

/// A registration whose cover lies in a file.
@interface LWShelfTestChannel : LWChannel
@property (nonatomic, copy) NSURL *thumbnail;
@end
@implementation LWShelfTestChannel
- (NSURL *)coverartThumbnail200URL { return self.thumbnail; }
@end

/// A listener that is never saved.
@interface LWShelfTestListener : PFUser
@property (nonatomic, copy) NSArray<NSString *> *followed;
@end
@implementation LWShelfTestListener
@synthesize followed;
- (NSArray<NSString *> *)channelIds { return self.followed; }
- (void)toggleSubscriptionForChannel:(LWChannel *)channel {
    self.followed = [self isSubscribedToChannel:channel] ? @[] : @[channel.leader.channelId];
    // The real one tells every grid item left over from other tests, and those would ask the server.
    [NSNotificationCenter.defaultCenter postNotificationName:LWUserUpdatedNotification object:nil];
}
@end

/// Supplies the listener without reading a stored session.
@interface LWShelfTestUsers : LWUserManager
@property (nonatomic, strong) LWShelfTestListener *listener;
@end
@implementation LWShelfTestUsers
- (PFUser *)currentUser { return self.listener; }
@end

/// Stands in for the player, which is a singleton. Notes what it should play and stays silent.
@interface LWShelfTestPlayer : NSObject
@property (nonatomic, strong) LWChannel *currentChannel;
@property (nonatomic) LWPlayerStatus status;
@property (nonatomic, strong) LWChannel *requested;
@end
@implementation LWShelfTestPlayer
- (void)setupPlayerWithChannel:(LWChannel *)channel { self.requested = channel; }
@end

@interface LWShelfCatalogTests : XCTestCase
@property (nonatomic, strong) LWShelfTestCatalog *catalog;
@property (nonatomic, strong) LWShelfTestUsers *users;
@property (nonatomic, strong) LWShelfTestPlayer *player;
@property (nonatomic, strong) NSUserDefaults *defaults;
@property (nonatomic, strong) LWShelfCatalog *source;
@property (nonatomic) NSUInteger changes;
@end

@implementation LWShelfCatalogTests

- (void)setUp {
    [super setUp];
    NSString *suite = NSUUID.UUID.UUIDString;
    NSUserDefaults *defaults = [[NSUserDefaults alloc] initWithSuiteName:suite];
    [self addTeardownBlock:^{ [defaults removePersistentDomainForName:suite]; }];
    self.defaults = defaults;
    self.catalog = [[LWShelfTestCatalog alloc] initSingleton];
    self.users = [[LWShelfTestUsers alloc] initSingleton];
    self.users.listener = [[LWShelfTestListener alloc] initWithClassName:PFUser.parseClassName];
    self.player = LWShelfTestPlayer.new;
    self.player.status = LWPlayerStatusUndefined;
    self.source = [self newSource];
}

// MARK: - Helpers

- (LWShelfCatalog *)newSource {
    LWShelfCatalog *source = [[LWShelfCatalog alloc] initWithCatalog:self.catalog users:self.users player:(LWPlayer *)self.player defaults:self.defaults];
    __weak typeof(self) me = self;
    source.didChange = ^{ me.changes++; };
    return source;
}

- (LWChannel *)registration:(NSString *)identifier state:(NSString *)state {
    PFObject *object = [PFObject objectWithClassName:kLWChannelClassName dictionary:@{
        LWChannelFieldName: @"Evening Talk", LWChannelFieldState: state, LWChannelFieldIsEnabled: @YES,
        LWChannelFieldDescription: @"About the evening", LWChannelFieldCreator: @"Nina Berg", LWChannelFieldFollowerCount: @12,
        LWChannelFieldWebsiteUrl: @"https://example.com/talk"
    }];
    object.objectId = identifier;
    return [LWChannel channelWithObject:object];
}

/// Publishes one podcast with a single registration, as a finished load does.
- (void)publish:(NSString *)identifier state:(NSString *)state {
    LWChannel *channel = [self registration:identifier state:state];
    self.catalog.live = channel.isLive ? @[channel] : @[];
    self.catalog.offline = channel.isLive ? @[] : @[channel];
    [NSNotificationCenter.defaultCenter postNotificationName:LWCatalogDidFinishLoadingNotification object:self.catalog];
    [self runQueuedWork];
}

/// Reports a change before the new list is loaded, as the live connection does.
- (void)report:(NSString *)state of:(NSString *)identifier at:(NSString *)date {
    NSMutableDictionary *info = [NSMutableDictionary dictionaryWithDictionary:@{kUserInfoChannelIdKey: identifier, kUserInfoChannelStateKey: state}];
    info[kUserInfoChangeDateKey] = date;
    [NSNotificationCenter.defaultCenter postNotificationName:LWPushNotificationChannelStateUpdated object:self.catalog userInfo:info];
}

/// The first step alone takes longer than the shortest wait, as on a busy Mac.
- (void)testQueuedWorkRunsToItsEndOnASlowMac {
    __block BOOL hasEnded = NO;
    dispatch_async(dispatch_get_main_queue(), ^{
        [NSThread sleepForTimeInterval:0.03];
        dispatch_async(dispatch_get_main_queue(), ^{ hasEnded = YES; });
    });
    [self runQueuedWork];
    XCTAssertTrue(hasEnded);
}

// MARK: - Podcasts

- (void)testWithoutAServerNothingClaimsToBeLive {
    [self publish:@"a" state:@"live"];
    [self.source connectionDidChange:NO];
    [self runQueuedWork];
    XCTAssertEqual(self.source.podcasts.firstObject.broadcast, LWShelfBroadcastNone);

    self.player.currentChannel = self.catalog.live.firstObject;
    self.player.status = LWPlayerStatusPlaying;
    [NSNotificationCenter.defaultCenter postNotificationName:LWPlaybackDidChangeNotification object:self.player];
    [self runQueuedWork];
    XCTAssertEqual(self.source.podcasts.firstObject.broadcast, LWShelfBroadcastLive, @"It is heard");

    self.player.status = LWPlayerStatusPaused;
    [self failWithCode:NSURLErrorCannotConnectToHost];
    XCTAssertEqual(self.source.podcasts.firstObject.broadcast, LWShelfBroadcastNone);
    self.catalog.failure = nil;
    [self.source connectionDidChange:YES];
    [self runQueuedWork];
    XCTAssertEqual(self.source.podcasts.firstObject.broadcast, LWShelfBroadcastLive);
}

- (void)testARefusedSubscriptionIsNamed {
    [self publish:@"a" state:@"offline"];
    let texts = [NSMutableArray<NSString *> new];
    self.source.didRefuse = ^(NSString *text) { [texts addObject:text]; };
    LWChannel *channel = self.catalog.offline.firstObject;
    [NSNotificationCenter.defaultCenter postNotificationName:LWChannelSubscriptionRefusedNotification object:channel];
    self.users.listener.followed = @[@"a"];
    [NSNotificationCenter.defaultCenter postNotificationName:LWChannelSubscriptionRefusedNotification object:channel];
    XCTAssertEqualObjects(texts, (@[[NSString stringWithFormat:NSLocalizedString(@"“%@” could not be subscribed to.", nil), @"Evening Talk"],
                                    [NSString stringWithFormat:NSLocalizedString(@"“%@” could not be unsubscribed from.", nil), @"Evening Talk"]]));
}

- (void)testAPodcastBringsItsTextsAndItsSubscription {
    self.users.listener.followed = @[@"a"];
    [self publish:@"a" state:@"offline"];
    LWShelfPodcast *podcast = self.source.podcasts.firstObject;
    XCTAssertEqualObjects(podcast.identifier, @"a");
    XCTAssertEqualObjects(podcast.name, @"Evening Talk");
    XCTAssertEqualObjects(podcast.text, @"About the evening");
    XCTAssertEqualObjects(podcast.creator, @"Nina Berg");
    XCTAssertEqual(podcast.followers, 12);
    XCTAssertEqualObjects(podcast.website.absoluteString, @"https://example.com/talk");
    XCTAssertTrue(podcast.isSubscribed);
    XCTAssertEqual(podcast.broadcast, LWShelfBroadcastNone);
    XCTAssertEqual(self.changes, 1);
}

- (void)testEveryStateOfABroadcastIsKnown {
    NSDictionary<NSString *, NSNumber *> *expected = @{
        @"preshow": @(LWShelfBroadcastSoon), @"live": @(LWShelfBroadcastLive), @"break": @(LWShelfBroadcastBreak),
        @"postshow": @(LWShelfBroadcastEnding), @"offline": @(LWShelfBroadcastNone), @"online": @(LWShelfBroadcastNone), @"test": @(LWShelfBroadcastNone)
    };
    [expected enumerateKeysAndObjectsUsingBlock:^(NSString *state, NSNumber *broadcast, BOOL *stop) {
        [self publish:@"a" state:state];
        XCTAssertEqual(self.source.podcasts.firstObject.broadcast, broadcast.integerValue, @"%@", state);
    }];
}

- (void)testSeveralRegistrationsAreOneBook {
    self.users.listener.followed = @[@"second"];
    NSArray *members = @[[self registration:@"first" state:@"offline"], [self registration:@"second" state:@"live"]];
    self.catalog.live = @[[[LWPodcastCard alloc] initWithMembers:members identifier:@"first"]];
    LWShelfCatalog *source = [self newSource];
    XCTAssertEqual(source.podcasts.count, 1);
    XCTAssertEqualObjects(source.podcasts.firstObject.identifier, @"first");
    XCTAssertTrue(source.podcasts.firstObject.isSubscribed);
    XCTAssertEqual(source.podcasts.firstObject.broadcast, LWShelfBroadcastLive);
}

- (void)testSeveralChangesAreToldOnce {
    for (NSUInteger i = 0; i < 3; i++) {
        [NSNotificationCenter.defaultCenter postNotificationName:LWCatalogDidRegroupNotification object:self.catalog];
    }
    [self runQueuedWork];
    XCTAssertEqual(self.changes, 1);
}

- (void)testANewNumberOfFollowersIsTold {
    [self publish:@"a" state:@"offline"];
    self.changes = 0;
    [NSNotificationCenter.defaultCenter postNotificationName:LWChannelFollowerCountUpdatedNotification object:self.catalog.offline.firstObject];
    [self runQueuedWork];
    XCTAssertEqual(self.changes, 1);
}

// MARK: - What is missing

/// Ends a load that failed, as Parse reports it.
- (void)failWithCode:(NSInteger)code {
    NSError *cause = [NSError errorWithDomain:NSURLErrorDomain code:code userInfo:nil];
    self.catalog.failure = [NSError errorWithDomain:PFParseErrorDomain code:kPFErrorConnectionFailed userInfo:@{NSUnderlyingErrorKey: cause}];
    [NSNotificationCenter.defaultCenter postNotificationName:LWCatalogDidFinishLoadingNotification object:self.catalog];
    [self runQueuedWork];
}

- (void)testTheFirstLoadIsUnderWayUntilItAnswers {
    XCTAssertEqual(self.source.supply, LWShelfSupplyLoading);
    [self publish:@"a" state:@"offline"];
    XCTAssertEqual(self.source.supply, LWShelfSupplyReady);
}

- (void)testAFailureSaysWhetherThisMacOrTheServerIsToBlame {
    [self failWithCode:NSURLErrorNotConnectedToInternet];
    XCTAssertEqual(self.source.supply, LWShelfSupplyOffline);
    [self failWithCode:NSURLErrorCannotConnectToHost];
    XCTAssertEqual(self.source.supply, LWShelfSupplyUnreachable);
    self.catalog.failure = nil;
    [self publish:@"a" state:@"offline"];
    XCTAssertEqual(self.source.supply, LWShelfSupplyReady);
}

- (void)testAFailedLoadIsTriedAgainByItself {
    [self failWithCode:NSURLErrorCannotConnectToHost];
    NSTimer *retry = [self.source valueForKey:@"retry"];
    XCTAssertEqualWithAccuracy(retry.fireDate.timeIntervalSinceNow, 60, 2);
    [retry fire];
    XCTAssertEqual(self.catalog.refreshes, 1);

    self.catalog.failure = nil;
    [self publish:@"a" state:@"offline"];
    XCTAssertNil([self.source valueForKey:@"retry"]);
}

- (void)testALostConnectionIsToldAndItsReturnLoadsAgain {
    [self publish:@"a" state:@"offline"];
    self.changes = 0;
    [self.source connectionDidChange:YES];
    [self runQueuedWork];
    XCTAssertEqual(self.changes + self.catalog.refreshes, 0, @"Nothing was missing");

    [self.source connectionDidChange:NO];
    [self runQueuedWork];
    XCTAssertEqual(self.source.supply, LWShelfSupplyOffline);
    XCTAssertEqual(self.changes, 1);
    [self.source connectionDidChange:YES];
    [self runQueuedWork];
    XCTAssertEqual(self.source.supply, LWShelfSupplyReady);
    XCTAssertEqual(self.catalog.refreshes, 1);
}

// MARK: - Covers

- (void)testAFailedCoverCanBeAskedForAgainAndANewAddressIsNoticed {
    PFObject *object = [PFObject objectWithClassName:kLWChannelClassName dictionary:@{LWChannelFieldName: @"Evening Talk", LWChannelFieldState: @"offline"}];
    object.objectId = NSUUID.UUID.UUIDString;
    LWShelfTestChannel *channel = [LWShelfTestChannel channelWithObject:object];
    NSURL *file = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:[object.objectId stringByAppendingString:@".png"]]];
    [self addTeardownBlock:^{ [NSFileManager.defaultManager removeItemAtURL:file error:nil]; }];
    channel.thumbnail = file;
    self.catalog.offline = @[channel];
    LWShelfCatalog *source = [self newSource];

    __block NSUInteger covers = 0;
    void (^ask)(void) = ^{ [source loadCoverOfPodcast:object.objectId completion:^(id cover) { covers++; }]; };
    ask();
    for (NSUInteger i = 0; i < 20; i++) [self runQueuedWork];
    XCTAssertEqual(covers, 0);

    NSBitmapImageRep *picture = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:16 pixelsHigh:16 bitsPerSample:8 samplesPerPixel:4
                                                                          hasAlpha:YES isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
    [[picture representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToURL:file atomically:YES];
    ask();
    ask();
    for (NSUInteger i = 0; i < 150 && covers < 2; i++) [self runQueuedWork];
    XCTAssertEqual(covers, 2);

    NSString *before = source.podcasts.firstObject.coverKey;
    XCTAssertNotNil(before);
    XCTAssertEqualObjects([self newSource].podcasts.firstObject.coverKey, before);
    channel.thumbnail = [NSURL fileURLWithPath:@"/another.png"];
    XCTAssertNotEqualObjects([self newSource].podcasts.firstObject.coverKey, before);
}

// MARK: - Since when

- (void)testAStartSeenByTheAppCountsUntilTheEnd {
    [self publish:@"a" state:@"preshow"];
    [self report:@"live" of:@"a" at:@"2026-12-20T20:00:00.000Z"];
    [self publish:@"a" state:@"live"];
    NSDate *start = [LWChannel dateForFieldValue:@"2026-12-20T20:00:00.000Z"];
    XCTAssertNotNil(start);
    XCTAssertEqualObjects(self.source.podcasts.firstObject.liveSince, start);

    [self report:@"break" of:@"a" at:@"2026-12-20T20:30:00.000Z"];
    [self publish:@"a" state:@"break"];
    [self report:@"live" of:@"a" at:@"2026-12-20T20:35:00.000Z"];
    [self publish:@"a" state:@"live"];
    XCTAssertEqualObjects(self.source.podcasts.firstObject.liveSince, start, @"A break does not start the broadcast anew");

    [self report:@"offline" of:@"a" at:@"2026-12-20T21:00:00.000Z"];
    [self publish:@"a" state:@"offline"];
    XCTAssertNil(self.source.podcasts.firstObject.liveSince);
    [self publish:@"a" state:@"live"];
    XCTAssertNil(self.source.podcasts.firstObject.liveSince, @"Nobody saw this start");
}

- (void)testABroadcastFoundRunningHasNoStart {
    [self publish:@"a" state:@"break"];
    [self report:@"live" of:@"a" at:@"2026-12-20T20:00:00.000Z"];
    [self publish:@"a" state:@"live"];
    XCTAssertNil(self.source.podcasts.firstObject.liveSince);
}

// MARK: - Requests

- (void)testAPinStaysOnThisMac {
    [self publish:@"a" state:@"offline"];
    [self.source togglePin:@"a"];
    [self runQueuedWork];
    XCTAssertTrue(self.source.podcasts.firstObject.isPinned);
    XCTAssertTrue([self newSource].podcasts.firstObject.isPinned);
    [self.source togglePin:@"a"];
    [self runQueuedWork];
    XCTAssertFalse(self.source.podcasts.firstObject.isPinned);
    [self.source togglePin:@"unknown"];
    XCTAssertFalse([self newSource].podcasts.firstObject.isPinned);
}

- (void)testAPinnedPodcastHasADigitThatItKeeps {
    [self publish:@"a" state:@"offline"];
    XCTAssertEqual([self.source digitOfPodcast:@"a"], 0U);
    [self.source togglePin:@"a"];
    [self runQueuedWork];
    XCTAssertEqual([self.source digitOfPodcast:@"a"], 4U);
    XCTAssertEqualObjects([self.source podcastAtDigit:4], @"a");
    XCTAssertNil([self.source podcastAtDigit:5]);

    NSUInteger before = self.changes;
    [self.source giveDigit:7 toPodcast:@"a"];
    [self runQueuedWork];
    XCTAssertGreaterThan(self.changes, before);
    XCTAssertEqual([self newSource].podcasts.count, 1U);
    XCTAssertEqual([[self newSource] digitOfPodcast:@"a"], 7U, @"It survives a new start");

    self.catalog.offline = @[];
    XCTAssertNil([self.source podcastAtDigit:7], @"Nothing opens whilst the catalog does not know it");
    XCTAssertEqual([self.source digitOfPodcast:@"a"], 0U);
}

- (void)testPodcastsPinnedBeforeThereWereDigitsGetOne {
    [self publish:@"a" state:@"offline"];
    [self.defaults setObject:@[@"gone", @"a"] forKey:@"LWShelfPins"];
    XCTAssertEqual([[self newSource] digitOfPodcast:@"a"], 5U);
}

- (void)testFollowingGoesToTheListener {
    [self publish:@"a" state:@"offline"];
    [self.source toggleSubscription:@"a"];
    [self runQueuedWork];
    XCTAssertTrue(self.source.podcasts.firstObject.isSubscribed);
}

- (void)testListeningGoesToThePlayer {
    [self publish:@"a" state:@"live"];
    XCTAssertNil(self.source.listeningID);
    [self.source toggleListening:@"a"];
    XCTAssertEqualObjects(self.player.requested.channelId, @"a");

    self.player.currentChannel = self.player.requested;
    self.changes = 0;
    for (NSNumber *status in @[@(LWPlayerStatusWaiting), @(LWPlayerStatusPlaying)]) {
        self.player.status = status.integerValue;
        XCTAssertEqualObjects(self.source.listeningID, @"a");
    }
    [NSNotificationCenter.defaultCenter postNotificationName:LWPlaybackDidChangeNotification object:self.player];
    [self runQueuedWork];
    XCTAssertEqual(self.changes, 1);
    self.player.status = LWPlayerStatusPaused;
    XCTAssertNil(self.source.listeningID);
}

/// The first visible view of a class below another one.
- (__kindof NSView *)viewOfClass:(Class)type in:(NSView *)root {
    for (NSView *view in root.subviews) {
        if (view.isHidden) continue;
        NSView *found = [view isKindOfClass:type] ? view : [self viewOfClass:type in:view];
        if (found) return found;
    }
    return nil;
}

- (void)testACardOfTodayPlaysThroughThePlayerOfTheShelf {
    LWQuietPlayer *transport = LWQuietPlayer.new;
    self.player = (LWShelfTestPlayer *)transport;
    self.source = [self newSource];
    LWShelfView *shelf = [[LWShelfView alloc] initWithSource:self.source];
    shelf.prefersNoMotion = YES;
    [LWShelfPages fillShelf:shelf source:self.source];
    LWShelfWindow *window = [[LWShelfWindow alloc] initWithShelf:shelf autosaveName:NSUUID.UUID.UUIDString];
    NSMenu *menu = NSApp.mainMenu;
    NSApp.mainMenu = [[NSMenu alloc] initWithTitle:@"MainMenu"];
    [LWShelfPlayerView addToWindow:window player:transport defaults:self.defaults];
    NSApp.mainMenu = menu;
    [self.source watchConnection];
    [self publish:@"a" state:@"live"];
    self.catalog.live.firstObject.parseObject[LWChannelFieldStreamUrl] = @"https://example.invalid/live.mp3";
    if (shelf.state.openPage != LWShelfPageToday) [shelf togglePage:LWShelfPageToday];
    [self runQueuedWork];
    XCTAssertNil([self viewOfClass:LWShelfPlayerView.class in:shelf]);

    LWLiveCard *card = [self viewOfClass:LWLiveCard.class in:shelf];
    [card.hotspot accessibilityPerformPress];
    [self runQueuedWork];
    XCTAssertEqual(transport.streams.count, 1U);
    LWShelfPlayerView *player = [self viewOfClass:LWShelfPlayerView.class in:shelf];
    XCTAssertEqual(NSWidth(player.frame), 104);
    XCTAssertTrue(card.isListening);

    [transport.lastStream arrive];
    [card.hotspot accessibilityPerformPress];
    [self runQueuedWork];
    XCTAssertEqual(transport.status, LWPlayerStatusPaused);
    XCTAssertFalse(card.isListening);
    XCTAssertEqual(NSWidth(player.frame), 104, @"A pause keeps the player");
    [player togglePlayerSound:nil];
    [self runQueuedWork];
    XCTAssertTrue(card.isListening, @"The card follows the player");
    [window close];
}

- (void)testAPodcastIsSharedWithItsLink {
    [self publish:@"a" state:@"offline"];
    XCTAssertEqualObjects([self.source shareLinkOfPodcast:@"a"], [LWShareLink urlForChannel:self.catalog.offline.firstObject]);
    XCTAssertNil([self.source shareLinkOfPodcast:@"unknown"]);
}

// MARK: - Window

- (BOOL)view:(NSView *)root contains:(Class)type {
    for (NSView *view in root.subviews) if ([view isKindOfClass:type] || [self view:view contains:type]) return YES;
    return NO;
}

- (void)testTheLaunchArgumentOpensTheShelf {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    NSDictionary *arguments = [defaults volatileDomainForName:NSArgumentDomain];
    NSMutableDictionary *changed = [NSMutableDictionary dictionaryWithDictionary:arguments];
    changed[@"LWShelfInterface"] = @"YES";
    [defaults setVolatileDomain:changed forName:NSArgumentDomain];
    [self addTeardownBlock:^{ [defaults setVolatileDomain:arguments forName:NSArgumentDomain]; }];

    NSWindow *window = [LWApplicationDelegate.new newMainWindow];
    XCTAssertTrue([window isKindOfClass:LWShelfWindow.class]);
    XCTAssertTrue([window.contentView isKindOfClass:LWShelfView.class]);
    XCTAssertFalse(window.isVisible);

    LWShelfView *shelf = (LWShelfView *)window.contentView;
    [shelf togglePage:LWShelfPageSettings];
    XCTAssertTrue([self view:shelf contains:LWSettingsView.class]);
}

- (void)testSigningInOpensTheAccount {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    NSDictionary *arguments = [defaults volatileDomainForName:NSArgumentDomain];
    NSMutableDictionary *changed = [NSMutableDictionary dictionaryWithDictionary:arguments];
    changed[@"LWShelfInterface"] = @"YES";
    [defaults setVolatileDomain:changed forName:NSArgumentDomain];
    [self addTeardownBlock:^{ [defaults setVolatileDomain:arguments forName:NSArgumentDomain]; }];

    LWShelfView *shelf = (LWShelfView *)[LWApplicationDelegate.new newMainWindow].contentView;
    shelf.willSignIn();
    [shelf togglePage:LWShelfPageSettings];
    XCTAssertTrue([self view:shelf contains:LWAccountPage.class]);
}

@end
