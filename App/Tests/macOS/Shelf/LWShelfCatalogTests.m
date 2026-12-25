//
//  LWShelfCatalogTests.m
//  The catalog, the listener and the player as the shelf sees them.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <XCTest/XCTest.h>
#import "LWPrivateInterfaces.h"
#import "LWAccountPage.h"
#import "LWAirPlaySpeakerSearch.h"
#import "LWApplicationDelegate.h"
#import "LWCatalogNotifications.h"
#import "LWLiveCard.h"
#import "LWPlayer.h"
#import "LWPodcastCard.h"
#import "LWShareLink.h"
#import "LWShelfCatalog.h"
#import "LWShelfMenu.h"
#import "LWShelfHotspot.h"
#import "LWShelfPages.h"
#import "LWShelfPlayerFixture.h"
#import "LWShelfPlayerView.h"
#import "LWShelfSearch.h"
#import "LWShelfSound.h"
#import "LWSettingsView.h"
#import "LWShelfView.h"
#import "LWShelfWindow.h"
#import "LWUserManager.h"
#import "PFUser+Playable.h"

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
        LWChannelFieldWebsiteUrl: @"https://example.com/talk", LWChannelFieldChatUrl: @"https://example.com/chat",
        LWChannelFieldTwitterUsername: @"eveningtalk"
    }];
    object.objectId = identifier;
    return [LWChannel channelWithObject:object];
}

- (void)settle { [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.02]]; }

/// Publishes one podcast with a single registration, as a finished load does.
- (void)publish:(NSString *)identifier state:(NSString *)state {
    LWChannel *channel = [self registration:identifier state:state];
    self.catalog.live = channel.isLive ? @[channel] : @[];
    self.catalog.offline = channel.isLive ? @[] : @[channel];
    [NSNotificationCenter.defaultCenter postNotificationName:LWCatalogDidFinishLoadingNotification object:self.catalog];
    [self settle];
}

/// Reports a change before the new list is loaded, as the live connection does.
- (void)report:(NSString *)state of:(NSString *)identifier at:(NSString *)date {
    NSMutableDictionary *info = [NSMutableDictionary dictionaryWithDictionary:@{kUserInfoChannelIdKey: identifier, kUserInfoChannelStateKey: state}];
    info[kUserInfoChangeDateKey] = date;
    [NSNotificationCenter.defaultCenter postNotificationName:LWPushNotificationChannelStateUpdated object:self.catalog userInfo:info];
}

// MARK: - Podcasts

- (void)testWithoutAServerNothingClaimsToBeLive {
    [self publish:@"a" state:@"live"];
    [self.source connectionDidChange:NO];
    [self settle];
    XCTAssertEqual(self.source.podcasts.firstObject.broadcast, LWShelfBroadcastNone);

    self.player.currentChannel = self.catalog.live.firstObject;
    self.player.status = LWPlayerStatusPlaying;
    [NSNotificationCenter.defaultCenter postNotificationName:LWPlaybackDidChangeNotification object:self.player];
    [self settle];
    XCTAssertEqual(self.source.podcasts.firstObject.broadcast, LWShelfBroadcastLive, @"It is heard");

    self.player.status = LWPlayerStatusPaused;
    [self failWithCode:NSURLErrorCannotConnectToHost];
    XCTAssertEqual(self.source.podcasts.firstObject.broadcast, LWShelfBroadcastNone);
    self.catalog.failure = nil;
    [self.source connectionDidChange:YES];
    [self settle];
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
    XCTAssertEqualObjects(podcast.chat.absoluteString, @"https://example.com/chat");
    XCTAssertEqualObjects(podcast.twitter.absoluteString, @"https://twitter.com/eveningtalk");
    XCTAssertTrue(podcast.isSubscribed);
    XCTAssertEqual(podcast.broadcast, LWShelfBroadcastNone);
    XCTAssertEqual(self.changes, 1);
}

- (void)testTheMenuLeadsToEveryPageAPodcastHas {
    [self publish:@"a" state:@"offline"];
    NSArray<NSString *> *pages = @[@"Website", @"Chat", @"Twitter"];
    NSArray<NSString *> *(^offered)(LWShelfPodcast *) = ^(LWShelfPodcast *podcast) {
        NSMenu *menu = [LWShelfMenu menuForPodcast:podcast source:self.source];
        return [[menu.itemArray valueForKey:@"title"] filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"SELF IN %@", pages]];
    };
    XCTAssertEqualObjects(offered(self.source.podcasts.firstObject), pages);
    XCTAssertEqualObjects(offered([[LWShelfPodcast alloc] initWithIdentifier:@"b" name:@"Without pages"]), @[]);
}

/// The server sends null for a creator nobody filled in, and the search reads every creator.
- (void)testAPodcastWithoutACreatorCanBeSearched {
    LWChannel *channel = [self registration:@"a" state:@"offline"];
    channel.parseObject[LWChannelFieldCreator] = NSNull.null;
    self.catalog.offline = @[channel];
    [NSNotificationCenter.defaultCenter postNotificationName:LWCatalogDidFinishLoadingNotification object:self.catalog];
    [self settle];
    XCTAssertEqualObjects(self.source.podcasts.firstObject.creator, @"");
    LWShelfSearch *search = [[LWShelfSearch alloc] initWithPodcasts:self.source.podcasts];
    XCTAssertEqualObjects([[search podcastsMatching:@"even"] valueForKey:@"identifier"], @[@"a"]);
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
    [self settle];
    XCTAssertEqual(self.changes, 1);
}

- (void)testANewNumberOfFollowersIsTold {
    [self publish:@"a" state:@"offline"];
    self.changes = 0;
    [NSNotificationCenter.defaultCenter postNotificationName:LWChannelFollowerCountUpdatedNotification object:self.catalog.offline.firstObject];
    [self settle];
    XCTAssertEqual(self.changes, 1);
}

// MARK: - What is missing

/// Ends a load that failed, as Parse reports it.
- (void)failWithCode:(NSInteger)code {
    NSError *cause = [NSError errorWithDomain:NSURLErrorDomain code:code userInfo:nil];
    self.catalog.failure = [NSError errorWithDomain:PFParseErrorDomain code:kPFErrorConnectionFailed userInfo:@{NSUnderlyingErrorKey: cause}];
    [NSNotificationCenter.defaultCenter postNotificationName:LWCatalogDidFinishLoadingNotification object:self.catalog];
    [self settle];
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
    [self settle];
    XCTAssertEqual(self.changes + self.catalog.refreshes, 0, @"Nothing was missing");

    [self.source connectionDidChange:NO];
    [self settle];
    XCTAssertEqual(self.source.supply, LWShelfSupplyOffline);
    XCTAssertEqual(self.changes, 1);
    [self.source connectionDidChange:YES];
    [self settle];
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
    for (NSUInteger i = 0; i < 20; i++) [self settle];
    XCTAssertEqual(covers, 0);

    NSBitmapImageRep *picture = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:16 pixelsHigh:16 bitsPerSample:8 samplesPerPixel:4
                                                                          hasAlpha:YES isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
    [[picture representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToURL:file atomically:YES];
    ask();
    ask();
    for (NSUInteger i = 0; i < 150 && covers < 2; i++) [self settle];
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
    [self settle];
    XCTAssertTrue(self.source.podcasts.firstObject.isPinned);
    XCTAssertTrue([self newSource].podcasts.firstObject.isPinned);
    [self.source togglePin:@"a"];
    [self settle];
    XCTAssertFalse(self.source.podcasts.firstObject.isPinned);
    [self.source togglePin:@"unknown"];
    XCTAssertFalse([self newSource].podcasts.firstObject.isPinned);
}

- (void)testAPinnedPodcastHasADigitThatItKeeps {
    [self publish:@"a" state:@"offline"];
    XCTAssertEqual([self.source digitOfPodcast:@"a"], 0U);
    [self.source togglePin:@"a"];
    [self settle];
    XCTAssertEqual([self.source digitOfPodcast:@"a"], 4U);
    XCTAssertEqualObjects([self.source podcastAtDigit:4], @"a");
    XCTAssertNil([self.source podcastAtDigit:5]);

    NSUInteger before = self.changes;
    [self.source giveDigit:7 toPodcast:@"a"];
    [self settle];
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
    [self settle];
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
    [self settle];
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
    [LWShelfPages fillShelf:shelf source:self.source defaults:self.defaults after:nil];
    LWShelfWindow *window = [[LWShelfWindow alloc] initWithShelf:shelf autosaveName:NSUUID.UUID.UUIDString];
    LWShelfPlayer *hearing = [[LWShelfPlayer alloc] initWithPlayer:transport clock:^{ return CACurrentMediaTime(); }];
    LWAirPlaySpeakerSearch *search = [[LWAirPlaySpeakerSearch alloc] initWithPatience:1 browserFactory:^{ return LWQuietBrowser.new; }];
    LWShelfSound *sound = [[LWShelfSound alloc] initWithPlayer:transport search:search defaults:self.defaults];
    XCTAssertNotNil([[LWShelfPlayerView alloc] initWithShelf:shelf player:hearing sound:sound defaults:self.defaults]);
    [self.source watchConnection];
    [self publish:@"a" state:@"live"];
    self.catalog.live.firstObject.parseObject[LWChannelFieldStreamUrl] = @"https://example.invalid/live.mp3";
    if (shelf.state.openPage != LWShelfPageToday) [shelf togglePage:LWShelfPageToday];
    [self settle];
    XCTAssertNil([self viewOfClass:LWShelfPlayerView.class in:shelf]);

    LWLiveCard *card = [self viewOfClass:LWLiveCard.class in:shelf];
    [card.hotspot accessibilityPerformPress];
    [self settle];
    XCTAssertEqual(transport.streams.count, 1U);
    LWShelfPlayerView *player = [self viewOfClass:LWShelfPlayerView.class in:shelf];
    XCTAssertEqual(NSWidth(player.frame), 104);
    XCTAssertTrue(card.isListening);

    [transport.lastStream arrive];
    [card.hotspot accessibilityPerformPress];
    [self settle];
    XCTAssertEqual(transport.status, LWPlayerStatusPaused);
    XCTAssertFalse(card.isListening);
    XCTAssertEqual(NSWidth(player.frame), 104, @"A pause keeps the player");
    [player togglePlayerSound:nil];
    [self settle];
    XCTAssertTrue(card.isListening, @"The card follows the player");
    [window close];
}

- (void)testAPodcastIsSharedWithItsLink {
    [self publish:@"a" state:@"offline"];
    XCTAssertEqualObjects([self.source shareLinkOfPodcast:@"a"], [LWShareLink urlForChannel:self.catalog.offline.firstObject]);
    XCTAssertNil([self.source shareLinkOfPodcast:@"unknown"]);
}

@end
