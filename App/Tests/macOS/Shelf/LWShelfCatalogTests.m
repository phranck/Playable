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
#import "LWBookEpisodes.h"
#import "LWApplicationDelegate.h"
#import "LWCatalogNotifications.h"
#import "LWCoverPalette.h"
@import LWBooks;
#import "LWBookSpineView.h"
#import "LWFeed.h"
#import "LWImageCache.h"
#import "LWLiveCard.h"
#import "LWPodcastID.h"
#import "LWPodcastLibrary.h"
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
#import "LWOPML.h"
#import "LWSettingsView.h"
#import "LWSubscriptionTransfer.h"
#import "LWTestServer.h"
#import "LWWebLoader.h"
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

/// The real catalog, except that its requests are counted instead of sent and never answered.
@interface LWShelfCountedCatalog : LWChannelManager
@property (nonatomic) NSUInteger requests;
@end
@implementation LWShelfCountedCatalog
- (void)fetchChannels:(PFQueryArrayResultBlock)completion { self.requests++; }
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

@implementation LWShelfTestListener (Import)
- (void)followChannels:(NSArray<LWChannel *> *)channels {
    self.followed = [self.followed ?: @[] arrayByAddingObjectsFromArray:[channels valueForKeyPath:@"leader.channelId"]];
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
@property (nonatomic, strong) LWEpisode *currentEpisode;
/// What was asked for an episode, in this order.
@property (nonatomic, readonly) NSMutableArray<NSString *> *calls;
@end
@implementation LWShelfTestPlayer
- (void)setupPlayerWithChannel:(LWChannel *)channel { self.requested = channel; }
- (instancetype)init {
    if ((self = [super init])) _calls = NSMutableArray.new;
    return self;
}
- (void)playEpisode:(LWEpisode *)episode { [self.calls addObject:[@"play " stringByAppendingString:episode.title]]; }
- (void)jumpTo:(NSTimeInterval)position { [self.calls addObject:[NSString stringWithFormat:@"jump %.0f", position]]; }
- (void)pause { [self.calls addObject:@"pause"]; }
@end

@interface LWShelfCatalogTests : XCTestCase
@property (nonatomic, strong) LWShelfTestCatalog *catalog;
@property (nonatomic, strong) LWShelfTestUsers *users;
@property (nonatomic, strong) LWShelfTestPlayer *player;
@property (nonatomic, strong) NSUserDefaults *defaults;
@property (nonatomic, strong) LWPodcastLibrary *library;
@property (nonatomic, strong) LWCoverPalette *palette;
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
    self.palette = [[LWCoverPalette alloc] initWithStoreURL:nil];
    self.player = LWShelfTestPlayer.new;
    self.player.status = LWPlayerStatusUndefined;
    NSURL *folder = [NSFileManager.defaultManager.temporaryDirectory URLByAppendingPathComponent:suite];
    self.library = [[LWPodcastLibrary alloc] initWithFolder:folder loader:[self newLoader]];
    LWPodcastLibrary *library = self.library;
    [self addTeardownBlock:^{
        [library close];
        LWTestServer.handler = nil;
        [NSFileManager.defaultManager removeItemAtURL:folder error:nil];
    }];
    [self waitUntil:^{ return library.isLoaded; }];
    self.source = [self newSource];
}

// MARK: - Helpers

- (LWShelfCatalog *)newSource {
    LWShelfCatalog *source = [[LWShelfCatalog alloc] initWithCatalog:self.catalog users:self.users player:(LWPlayer *)self.player library:self.library
                                                            palette:self.palette defaults:self.defaults];
    __weak typeof(self) me = self;
    source.didChange = ^{ me.changes++; };
    return source;
}

- (LWWebLoader *)newLoader {
    return [[LWWebLoader alloc] initWithConfiguration:LWTestServer.configuration isLocal:^BOOL(NSString *host) { return NO; }];
}

- (void)waitUntil:(BOOL (^)(void))condition {
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow:10];
    while (!condition() && end.timeIntervalSinceNow > 0) [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
    XCTAssertTrue(condition());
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

/// Whatever stands in the catalog would be handed to the system, which opens files and other apps as well.
- (void)testOnlyPagesOfTheWebAreOffered {
    for (NSString *address in @[@"file:///Applications/Calculator.app", @"facetime://example.com", @"irc://example.com/room", @"https:", @"/etc/hosts"]) {
        LWChannel *channel = [self registration:@"a" state:@"offline"];
        channel.parseObject[LWChannelFieldWebsiteUrl] = address;
        channel.parseObject[LWChannelFieldChatUrl] = address;
        self.catalog.offline = @[channel];
        [NSNotificationCenter.defaultCenter postNotificationName:LWCatalogDidFinishLoadingNotification object:self.catalog];
        [self runQueuedWork];
        LWShelfPodcast *podcast = self.source.podcasts.firstObject;
        XCTAssertNil(podcast.website, @"%@", address);
        XCTAssertNil(podcast.chat, @"%@", address);
        NSArray<NSString *> *titles = [[LWShelfMenu menuForPodcast:podcast source:self.source].itemArray valueForKey:@"title"];
        XCTAssertFalse([titles containsObject:NSLocalizedString(@"Website", nil)], @"%@", address);
        XCTAssertFalse([titles containsObject:NSLocalizedString(@"Chat", nil)], @"%@", address);
    }
    LWShelfPodcast *podcast = [[LWShelfPodcast alloc] initWithIdentifier:@"b" name:@"B"];
    podcast.website = [NSURL URLWithString:@"HTTP://example.com"];
    podcast.twitter = [NSURL URLWithString:@"file:///etc/hosts"];
    XCTAssertNotNil(podcast.website);
    XCTAssertNil(podcast.twitter);
}

/// The server sends null for a creator nobody filled in, and the search reads every creator.
- (void)testAPodcastWithoutACreatorCanBeSearched {
    LWChannel *channel = [self registration:@"a" state:@"offline"];
    channel.parseObject[LWChannelFieldCreator] = NSNull.null;
    self.catalog.offline = @[channel];
    [NSNotificationCenter.defaultCenter postNotificationName:LWCatalogDidFinishLoadingNotification object:self.catalog];
    [self runQueuedWork];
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
    [self runQueuedWork];
    XCTAssertEqual(self.changes, 1);
}

- (void)testALivePodcastTellsHowManyListen {
    [self publish:@"a" state:@"live"];
    self.catalog.live.firstObject.listenerCount = 23;
    self.changes = 0;
    // A push carries no sender, and the live connection names the catalog.
    [NSNotificationCenter.defaultCenter postNotificationName:LWPushNotificationChannelListenerCountUpdated object:nil];
    [self runQueuedWork];
    XCTAssertEqual(self.changes, 1);
    XCTAssertEqual(self.source.podcasts.firstObject.listeners, 23);

    [self.source connectionDidChange:NO];
    [self runQueuedWork];
    XCTAssertEqual(self.source.podcasts.firstObject.listeners, 0, @"Without a server nobody knows");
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

- (void)testARecoveredSessionLoadsAgain {
    [NSNotificationCenter.defaultCenter postNotificationName:LWUserSessionRecoveredNotification object:nil];
    XCTAssertEqual(self.catalog.refreshes, 1);
}

/// The shelf and the icon in the menu bar both ask for the list then, and share one request.
- (void)testARecoveredSessionSendsOneRequestForEverybody {
    LWShelfCountedCatalog *catalog = [[LWShelfCountedCatalog alloc] initSingleton];
    id icon = [NSNotificationCenter.defaultCenter addObserverForName:LWUserSessionRecoveredNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
        [catalog updateWithCompletion:^{}];
    }];
    LWShelfCatalog *source = [[LWShelfCatalog alloc] initWithCatalog:catalog users:self.users player:(LWPlayer *)self.player library:self.library
                                                            palette:self.palette defaults:self.defaults];
    XCTAssertNotNil(source);
    [NSNotificationCenter.defaultCenter postNotificationName:LWUserSessionRecoveredNotification object:nil];
    [self runQueuedWork];
    [NSNotificationCenter.defaultCenter removeObserver:icon];
    XCTAssertEqual(catalog.requests, 1);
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
    [LWShelfPages fillShelf:shelf source:self.source defaults:self.defaults after:nil];
    LWShelfWindow *window = [[LWShelfWindow alloc] initWithShelf:shelf autosaveName:NSUUID.UUID.UUIDString];
    LWShelfPlayer *hearing = [[LWShelfPlayer alloc] initWithPlayer:transport clock:^{ return CACurrentMediaTime(); }];
    LWAirPlaySpeakerSearch *search = [[LWAirPlaySpeakerSearch alloc] initWithPatience:1 browserFactory:^{ return LWQuietBrowser.new; }];
    LWShelfSound *sound = [[LWShelfSound alloc] initWithPlayer:transport search:search defaults:self.defaults];
    XCTAssertNotNil([[LWShelfPlayerView alloc] initWithShelf:shelf player:hearing sound:sound defaults:self.defaults]);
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

// MARK: - Podcasts without a live registration

/// Follows a podcast by its feed, as an import does.
- (void)follow:(NSString *)address name:(NSString *)name head:(NSString *)head {
    LWTestServer.handler = ^(NSURLRequest *request) {
        NSString *feed = [NSString stringWithFormat:@"<rss xmlns:podcast='https://podcastindex.org/namespace/1.0'><channel><title>%@</title><description>Ein &lt;b&gt;ruhiger&lt;/b&gt; Abend</description>%@"
                          "<item><guid>1</guid><title>Eins</title><pubDate>Fri, 18 Dec 2026 10:00:00 +0000</pubDate><enclosure url='https://cdn.example.com/1.mp3'/></item></channel></rss>", name, head];
        return [LWTestAnswer answerWithStatus:200 headers:nil body:feed];
    };
    __block BOOL isDone = NO;
    LWFeedReference *reference = [[LWFeedReference alloc] initWithAddress:[NSURL URLWithString:address] name:nil];
    [self.library subscribeToFeeds:@[reference] progress:nil completion:^(LWSubscribeResult *result) { isDone = YES; }];
    [self waitUntil:^{ return isDone; }];
    [self runQueuedWork];
}

- (LWShelfPodcast *)podcastNamed:(NSString *)name {
    for (LWShelfPodcast *podcast in self.source.podcasts) if ([podcast.name isEqualToString:name]) return podcast;
    return nil;
}

- (void)testAPodcastFollowedByItsFeedStandsNextToTheLiveOnes {
    [self publish:@"a" state:@"offline"];
    [self follow:@"https://example.org/feed" name:@"Nachtlicht" head:@"<link>https://example.org/</link><language>de</language>"];
    XCTAssertEqual(self.source.podcasts.count, 2U);
    LWShelfPodcast *podcast = [self podcastNamed:@"Nachtlicht"];
    XCTAssertEqualObjects(podcast.identifier, LWPodcastID(nil, @"https://example.org/feed"));
    XCTAssertEqualObjects(podcast.bookID, podcast.identifier);
    XCTAssertEqualObjects(podcast.text, @"Ein ruhiger Abend");
    XCTAssertEqualObjects(podcast.website.absoluteString, @"https://example.org/");
    XCTAssertEqualObjects(podcast.language, @"de");
    XCTAssertTrue(podcast.isSubscribed);
    XCTAssertEqual(podcast.broadcast, LWShelfBroadcastNone);
    XCTAssertNotNil(podcast.lastActivity);
    XCTAssertEqualObjects([self.source shareLinkOfPodcast:podcast.identifier].absoluteString, @"https://example.org/");
    [self.source toggleListening:podcast.identifier];
    XCTAssertNil(self.player.requested);
}

- (void)testAPodcastWithAFeedDeliversItsEpisodesAndPlaysThem {
    [self publish:@"a" state:@"offline"];
    XCTAssertFalse(self.source.podcasts.firstObject.hasEpisodes, @"Its feed was never read");
    [self follow:@"https://example.org/feed" name:@"Nachtlicht" head:@""];
    LWShelfPodcast *podcast = [self podcastNamed:@"Nachtlicht"];
    XCTAssertTrue(podcast.hasEpisodes);
    XCTAssertNotNil(podcast.latestEpisode);
    XCTAssertNil(podcast.staleSince);

    __block NSArray<LWEpisode *> *episodes = nil;
    [self.source loadEpisodesOfPodcast:podcast.identifier completion:^(NSArray<LWEpisode *> *found) { episodes = found; }];
    [self waitUntil:^BOOL { return episodes != nil; }];
    XCTAssertEqual(episodes.count, 1U);
    LWEpisode *episode = episodes.firstObject;

    [self.source toggleEpisode:episode];
    XCTAssertEqual(self.source.listeningEpisode, 0);
    self.player.currentEpisode = episode;
    self.player.status = LWPlayerStatusWaiting;
    XCTAssertEqual(self.source.listeningEpisode, episode.number);
    XCTAssertNil(self.source.listeningID, @"No broadcast plays");
    [self.source toggleEpisode:episode];
    [self.source playEpisode:episode from:42];
    NSString *play = [@"play " stringByAppendingString:episode.title];
    XCTAssertEqualObjects(self.player.calls, (@[play, @"pause", play, @"jump 42"]));

    [self expectationForNotification:LWShelfSourceDidNoteListeningNotification object:self.source handler:^BOOL(NSNotification *note) {
        return [note.userInfo[LWShelfSourceEpisodeKey] number] == episode.number;
    }];
    [self.library notePosition:20 length:0 ofEpisode:episode];
    [self waitForExpectationsWithTimeout:5 handler:nil];
}

/// The list, the sheet, Today and the player each hold an episode of their own. All of them have to begin at the one stored place.
- (void)testAnEpisodeGoesOnAtItsStoredPlaceWhereverItIsStarted {
    [self follow:@"https://example.org/feed" name:@"Nachtlicht" head:@""];
    let player = LWQuietPlayer.new;
    player.library = self.library;
    let source = [[LWShelfCatalog alloc] initWithCatalog:self.catalog users:self.users player:player library:self.library
                                                       palette:self.palette defaults:self.defaults];
    [self runQueuedWork];
    LWShelfPodcast *podcast = nil;
    for (LWShelfPodcast *known in source.podcasts) if ([known.name isEqualToString:@"Nachtlicht"]) podcast = known;
    let book = [[LWBookEpisodes alloc] initWithPodcast:podcast source:source];
    [self waitUntil:^BOOL { return book.page.episodes.count == 1; }];
    let number = book.page.episodes.firstObject.number;
    book.open = number;
    [self waitUntil:^BOOL { return book.sheet.episode != nil; }];
    __block LWEpisode *today = nil;
    [source loadNewEpisodes:^(NSArray<LWEpisode *> *episodes) { today = episodes.firstObject; }];
    [self waitUntil:^BOOL { return today != nil; }];
    XCTAssertNotEqual(book.sheet.episode, book.page.episodes.firstObject);

    LWEpisode *(^stored)(void) = ^LWEpisode *{
        [self.library finishStoring];
        __block LWEpisode *found = nil;
        [self.library loadEpisode:number completion:^(LWEpisode *episode) { found = episode; }];
        [self waitUntil:^BOOL { return found != nil; }];
        return found;
    };
    __block NSTimeInterval place = 0;
    // Each way starts it, listens on for a while and then plays something else.
    NSArray<dispatch_block_t> *ways = @[
        ^{ XCTAssertTrue([book.page playChosen]); },
        ^{ book.sheet.listen(book.sheet.episode); },
        ^{ [source toggleEpisode:today]; },
        ^{ [player playEpisode:book.page.episodes.firstObject]; },
        ^{ book.sheet.listen(book.sheet.episode); }
    ];
    for (NSUInteger i = 0; i < ways.count; i++) {
        ways[i]();
        XCTAssertEqual(player.position, place, @"way %lu", i);
        [player.lastEpisodeStream arrive];
        XCTAssertEqual(stored().position, place, @"way %lu overwrites nothing", i);
        place += 150;
        player.lastEpisodeStream.place = place;
        [player playEpisode:LWQuietEpisode(999)];
        XCTAssertEqual(stored().position, place, @"way %lu", i);
        XCTAssertEqual(book.sheet.episode.position, place, @"way %lu", i);
        XCTAssertEqual(book.sheet.episode.duration, 1000);
    }

    book.sheet.playFrom(book.sheet.episode, 400);
    XCTAssertEqual(player.position, 400);
    [player.lastEpisodeStream finish];
    XCTAssertTrue(stored().isHeard);
    XCTAssertTrue(book.sheet.episode.isHeard);
    XCTAssertEqual(book.sheet.episode.position, 0);
    [player stop];
}

- (void)testAPodcastThatIsLiveAsWellIsThereOnlyOnce {
    [self follow:@"https://example.org/feed" name:@"Evening Talk" head:@"<link>https://example.com/talk</link>"];
    NSString *feedOnly = self.source.podcasts.firstObject.identifier;
    [self.source togglePin:feedOnly];
    [self runQueuedWork];
    XCTAssertEqual([self.source digitOfPodcast:feedOnly], 4U);

    [self publish:@"a" state:@"live"];
    XCTAssertEqual(self.source.podcasts.count, 1U);
    LWShelfPodcast *podcast = self.source.podcasts.firstObject;
    XCTAssertEqualObjects(podcast.identifier, @"a");
    XCTAssertEqualObjects(podcast.bookID, feedOnly, @"It keeps its book");
    XCTAssertTrue(podcast.isSubscribed);
    XCTAssertTrue(podcast.isPinned);
    XCTAssertEqual([self.source digitOfPodcast:@"a"], 4U);
    XCTAssertEqualObjects([self.source podcastAtDigit:4], @"a");
    XCTAssertEqualObjects([self.source podcastOfRegistration:feedOnly], @"a");

    [self.source togglePin:@"a"];
    [self.source toggleSubscription:@"a"];
    [self waitUntil:^BOOL { return !self.source.podcasts.firstObject.isSubscribed; }];
    XCTAssertFalse(self.source.podcasts.firstObject.isPinned);
    XCTAssertEqual(self.users.listener.followed.count, 0U, @"The account never knew it");
}

- (void)testAPodcastWithoutALiveRegistrationCanBeLeftAndFollowedAgain {
    [self follow:@"https://example.org/feed" name:@"Nachtlicht" head:@""];
    NSString *identifier = self.source.podcasts.firstObject.identifier;
    [self.source togglePin:identifier];
    [self.source toggleSubscription:identifier];
    [self waitUntil:^BOOL { return !self.source.podcasts.firstObject.isSubscribed; }];
    XCTAssertEqual(self.source.podcasts.count, 1U, @"It can be followed again");
    XCTAssertFalse(self.source.podcasts.firstObject.isPinned);
    XCTAssertTrue([self.source.toggledIDs containsObject:identifier]);
    XCTAssertEqual([self newSource].podcasts.count, 0U);

    [self.source toggleSubscription:identifier];
    [self runQueuedWork];
    XCTAssertTrue(self.source.podcasts.firstObject.isSubscribed, @"Nobody waits for the server");
    [self waitUntil:^BOOL { return self.library.podcasts.firstObject.isSubscribed; }];
    [self runQueuedWork];
    XCTAssertEqual(self.source.podcasts.count, 1U);
    XCTAssertTrue(self.source.podcasts.firstObject.isSubscribed);
}

- (void)testTheFeedOfALivePodcastDecidesItsBookAndIsReadOnceItIsFollowed {
    LWChannel *channel = [self registration:@"a" state:@"offline"];
    channel.parseObject[LWChannelFieldRssFeedUrl] = @"http://example.org/feed/";
    self.catalog.live = @[];
    self.catalog.offline = @[channel];
    [NSNotificationCenter.defaultCenter postNotificationName:LWCatalogDidFinishLoadingNotification object:self.catalog];
    [self runQueuedWork];
    XCTAssertEqualObjects(self.source.podcasts.firstObject.bookID, LWPodcastID(nil, @"https://example.org/feed"));
    XCTAssertEqual(self.library.podcasts.count, 0U);

    [self.source toggleSubscription:@"a"];
    [self waitUntil:^BOOL { return [self.library podcastWithID:@"a"] != nil; }];
    [self runQueuedWork];
    XCTAssertEqual(self.source.podcasts.count, 1U);
    [self.source toggleSubscription:@"a"];
    [self waitUntil:^BOOL { return self.library.podcasts.count == 0; }];
}

/// Publishes a podcast whose feed the catalog knows.
- (void)publish:(NSString *)identifier withFeed:(NSString *)address {
    LWChannel *channel = [self registration:identifier state:@"offline"];
    channel.parseObject[LWChannelFieldRssFeedUrl] = address;
    self.catalog.live = @[];
    self.catalog.offline = @[channel];
    [NSNotificationCenter.defaultCenter postNotificationName:LWCatalogDidFinishLoadingNotification object:self.catalog];
    [self runQueuedWork];
}

- (void)testABookStaysWhetherItsPodcastIsFollowedOrNot {
    NSString *named = @"917393e3-1b1e-5cef-ace4-edaa54e1f810";
    LWTestServer.handler = ^(NSURLRequest *request) {
        return [LWTestAnswer answerWithStatus:200 headers:nil body:[NSString stringWithFormat:@"<rss xmlns:podcast='https://podcastindex.org/namespace/1.0'><channel><title>T</title><podcast:guid>%@</podcast:guid></channel></rss>", named]];
    };
    [self publish:@"a" withFeed:@"https://example.org/feed"];
    XCTAssertEqualObjects(self.source.podcasts.firstObject.bookID, LWPodcastID(nil, @"https://example.org/feed"));
    [self.source toggleSubscription:@"a"];
    [self runQueuedWork];
    [self.library refresh];
    [self waitUntil:^BOOL { return [self.source.podcasts.firstObject.bookID isEqualToString:named]; }];

    [self.source toggleSubscription:@"a"];
    [self waitUntil:^BOOL { return self.library.podcasts.count == 0; }];
    [self runQueuedWork];
    XCTAssertFalse(self.source.podcasts.firstObject.isSubscribed);
    XCTAssertEqualObjects(self.source.podcasts.firstObject.bookID, named);
    XCTAssertEqualObjects([self newSource].podcasts.firstObject.bookID, named);
}

- (void)testABookStaysThroughTheAccountAndAFeedAtAnotherAddress {
    [self publish:@"a" withFeed:@"https://example.org/feed"];
    [self follow:@"https://other.example/feed" name:@"Evening Talk" head:@"<link>https://example.com/talk</link><podcast:guid>guid-other</podcast:guid>"];
    [self waitUntil:^BOOL { return [self.library podcastWithID:@"a"] != nil; }];
    [self runQueuedWork];
    XCTAssertEqual(self.source.podcasts.count, 1U);
    XCTAssertEqualObjects(self.source.podcasts.firstObject.bookID, @"guid-other");

    // The account follows it too, then the feed is left.
    self.users.listener.followed = @[@"a"];
    [self publish:@"a" withFeed:@"https://example.org/feed"];
    for (NSUInteger i = 0; i < 30; i++) [self runQueuedWork];
    XCTAssertEqualObjects(self.source.podcasts.firstObject.bookID, @"guid-other");
    [self.library unsubscribe:@"guid-other"];
    [self waitUntil:^BOOL { return ![self.library podcastWithID:@"guid-other"].isSubscribed; }];
    for (NSUInteger i = 0; i < 30; i++) [self runQueuedWork];
    XCTAssertEqualObjects(self.source.podcasts.firstObject.bookID, @"guid-other");
    XCTAssertEqual(self.library.podcasts.count, 1U);
}

- (void)testABookNeverChangesWithAnotherFeedOfItsPodcast {
    [self publish:@"a" withFeed:@"https://example.org/feed"];
    [self follow:@"https://example.org/feed" name:@"Evening Talk" head:@"<link>https://example.com/talk</link><podcast:guid>guid-own</podcast:guid>"];
    [self waitUntil:^BOOL { return [self.source.podcasts.firstObject.bookID isEqualToString:@"guid-own"]; }];
    [self follow:@"https://other.example/feed" name:@"Evening Talk" head:@"<link>https://example.com/talk</link><podcast:guid>guid-other</podcast:guid>"];
    for (NSUInteger i = 0; i < 30; i++) [self runQueuedWork];
    XCTAssertEqual(self.source.podcasts.count, 1U);
    XCTAssertEqualObjects(self.source.podcasts.firstObject.bookID, @"guid-own");
    [self.library unsubscribe:@"guid-own"];
    [self waitUntil:^BOOL { return ![self.library podcastWithID:@"guid-own"].isSubscribed; }];
    for (NSUInteger i = 0; i < 30; i++) [self runQueuedWork];
    XCTAssertEqualObjects(self.source.podcasts.firstObject.bookID, @"guid-own");
}

/// A live podcast is asked for by its channel, but whether its book is light follows from its feed.
- (void)testALivePodcastIsAsLightAsTheBookOfItsFeed {
    XCTAssertFalse(book_prefers_light("a"));
    NSString *feed;
    for (NSUInteger i = 0; !feed; i++) {
        NSString *address = [NSString stringWithFormat:@"https://example.org/%lu", i];
        if (book_prefers_light(LWPodcastID(nil, address).UTF8String)) feed = address;
    }
    [self publish:@"a" withFeed:feed];
    NSString *book = self.source.podcasts.firstObject.bookID;
    XCTAssertEqualObjects(book, LWPodcastID(nil, feed));

    uint32_t ground = [self.palette colorsForPodcast:@"a" name:@"Evening Talk" cover:NULL].ground;
    XCTAssertEqual(ground, LWCoverColorsFromName(book, @"Evening Talk").ground);
    XCTAssertNotEqual(ground, LWCoverColorsFromName(@"a", @"Evening Talk").ground);
}

- (void)testAnotherPodcastOfTheSameNameIsABookOfItsOwn {
    [self publish:@"a" withFeed:@"https://example.org/feed"];
    [self follow:@"https://other.example/feed" name:@"Evening Talk" head:@"<link>https://other.example</link>"];
    XCTAssertEqual(self.source.podcasts.count, 2U);
}

- (void)testLeavingABookLeavesEveryFeedBehindIt {
    [self publish:@"a" state:@"offline"];
    [self follow:@"https://example.org/one" name:@"Evening Talk" head:@"<link>https://example.com/talk</link>"];
    [self follow:@"https://example.org/two" name:@"Evening Talk" head:@"<link>https://example.com/talk</link>"];
    XCTAssertEqual(self.source.podcasts.count, 1U);
    [self.source toggleSubscription:@"a"];
    [self waitUntil:^BOOL { return ![[self.library.podcasts valueForKey:@"isSubscribed"] containsObject:@YES]; }];
    [self runQueuedWork];
    XCTAssertFalse(self.source.podcasts.firstObject.isSubscribed);
}

- (void)testABookChangesWithItsPermanentID {
    LWShelfPodcast *podcast = [[LWShelfPodcast alloc] initWithIdentifier:@"a" name:@"Evening Talk"];
    XCTAssertEqualObjects(podcast.bookID, @"a");
    LWBookSpineView *spine = [[LWBookSpineView alloc] initWithPodcast:podcast];
    XCTAssertEqualObjects(spine.book.identifier, @"a");
    podcast = [[LWShelfPodcast alloc] initWithIdentifier:@"a" name:@"Evening Talk"];
    podcast.bookID = @"917393e3-1b1e-5cef-ace4-edaa54e1f810";
    spine.podcast = podcast;
    XCTAssertEqualObjects(spine.book.identifier, podcast.bookID);
}

- (void)testTheCoverOfAFeedIsLoadedWithTheRulesForForeignAddresses {
    [self follow:@"https://example.org/feed" name:@"Nachtlicht" head:@"<image><url>https://example.org/cover.png</url></image>"];
    LWImageCache.sharedInstance.feedCoverLoader = [self newLoader];
    [self addTeardownBlock:^{ LWImageCache.sharedInstance.feedCoverLoader = nil; }];
    NSBitmapImageRep *picture = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:16 pixelsHigh:16 bitsPerSample:8 samplesPerPixel:4
                                                                          hasAlpha:YES isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
    NSData *data = [picture representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
    LWTestServer.handler = ^(NSURLRequest *request) {
        LWTestAnswer *answer = [LWTestAnswer answerWithStatus:200 headers:nil body:nil];
        answer.body = data;
        return answer;
    };
    LWShelfPodcast *podcast = self.source.podcasts.firstObject;
    XCTAssertNotNil(podcast.coverKey);
    XCTAssertNil([self.source knownCoverOfPodcast:podcast.identifier drawnAt:40]);
    __block id cover = nil;
    [self.source loadCoverOfPodcast:podcast.identifier drawnAt:40 completion:^(id answer) { cover = answer; }];
    XCTAssertNil(cover);
    [self waitUntil:^BOOL { return cover != nil; }];
    XCTAssertNotNil([self.source knownCoverOfPodcast:podcast.identifier drawnAt:40]);
    XCTAssertEqualObjects(LWTestServer.requests.firstObject.URL.absoluteString, @"https://example.org/cover.png");
}

// MARK: - Import and export

- (NSURL *)fileWith:(NSString *)outlines {
    NSURL *file = [NSFileManager.defaultManager.temporaryDirectory URLByAppendingPathComponent:[NSUUID.UUID.UUIDString stringByAppendingPathExtension:@"opml"]];
    [[NSString stringWithFormat:@"<opml version='2.0'><body>%@</body></opml>", outlines] writeToURL:file atomically:YES encoding:NSUTF8StringEncoding error:nil];
    [self addTeardownBlock:^{ [NSFileManager.defaultManager removeItemAtURL:file error:nil]; }];
    return file;
}

/// Answers every feed with a podcast that is named after its path. What is called `none` is no podcast.
- (void)serveFeeds {
    LWTestServer.handler = ^(NSURLRequest *request) {
        NSString *name = request.URL.lastPathComponent;
        BOOL isNone = [name isEqualToString:@"none"];
        return [LWTestAnswer answerWithStatus:200 headers:nil body:isNone ? @"<html/>" : [NSString stringWithFormat:@"<rss><channel><title>%@</title></channel></rss>", name]];
    };
}

- (LWSubscriptionTransfer *)newTransfer { return [[LWSubscriptionTransfer alloc] initWithLibrary:self.library catalog:self.catalog users:self.users]; }

- (void)testAnImportNeverFollowsAnotherPodcastOfTheSameNameOrWebsite {
    [self publish:@"a" withFeed:@"https://example.org/live"];
    [self serveFeeds];
    LWSubscriptionTransfer *transfer = [self newTransfer];
    [transfer importFile:[self fileWith:@"<outline text='Evening Talk' xmlUrl='https://other.example/eins' htmlUrl='https://example.com/talk'/><outline text='Evening Talk' type='link' url='https://example.com/talk'/>"]];
    [self waitUntil:^BOOL { return !transfer.isImporting; }];
    XCTAssertEqual(self.users.listener.followed.count, 0U);
    XCTAssertEqualObjects(self.library.podcasts.firstObject.feed.absoluteString, @"https://other.example/eins");
    XCTAssertEqualObjects(transfer.result.refused, @[@"Evening Talk"]);

    self.users.listener.followed = @[@"a"];
    XCTAssertEqual(LWOPMLEntries(transfer.exportedFile, NULL).count, 2U, @"Both are followed, so both are written");
}

- (void)testAnExportWaitsForEverySubscription {
    [self follow:@"https://example.org/feed" name:@"Nachtlicht" head:@""];
    self.users.listener.followed = @[@"a"];
    LWSubscriptionTransfer *transfer = [self newTransfer];
    XCTAssertFalse(transfer.isReady, @"Nobody knows yet what the account follows");
    XCTAssertNil(transfer.exportedFile);
    [self publish:@"a" withFeed:@"https://example.org/live"];
    XCTAssertTrue(transfer.isReady);
    XCTAssertEqual(LWOPMLEntries(transfer.exportedFile, NULL).count, 2U);

    self.catalog.offline = self.catalog.live = nil;
    self.users.listener = nil;
    XCTAssertTrue(transfer.isReady, @"Without an account there is nothing to wait for");
    LWPodcastLibrary *closed = [[LWPodcastLibrary alloc] initWithFolder:[NSURL fileURLWithPath:@"/dev/null"] loader:[self newLoader]];
    transfer = [[LWSubscriptionTransfer alloc] initWithLibrary:closed catalog:self.catalog users:self.users];
    [self runQueuedWork];
    XCTAssertFalse(transfer.isReady);
    [closed close];
}

- (void)testAnImportFollowsLivePodcastsThroughTheAccountAndAllOthersByTheirFeeds {
    [self publish:@"a" withFeed:@"http://example.org/talk/"];
    [self serveFeeds];
    LWSubscriptionTransfer *transfer = [self newTransfer];
    XCTAssertNil(transfer.exportedFile);
    NSURL *file = [self fileWith:@"<outline text='Evening Talk' xmlUrl='https://example.org/talk'/><outline text='Eins' xmlUrl='https://example.org/eins'/>"
                                  "<outline text='Falsch' xmlUrl='https://example.org/none'/><outline text='Lokal' xmlUrl='http://localhost/feed'/>"
                                  "<outline text='Verschollen' type='link'/>"];
    [transfer importFile:file];
    XCTAssertTrue(transfer.isImporting);
    [self waitUntil:^BOOL { return !transfer.isImporting; }];
    XCTAssertNil(transfer.result.error);
    XCTAssertEqual(transfer.result.added, 2U);
    XCTAssertEqual(transfer.total, 5U);
    XCTAssertEqual(transfer.done, 5U);
    NSSet *refused = [NSSet setWithObjects:@"Falsch", @"Lokal", @"Verschollen", nil];
    XCTAssertEqualObjects([NSSet setWithArray:transfer.result.refused], refused);
    XCTAssertEqualObjects(self.users.listener.followed, @[@"a"]);

    [transfer importFile:file];
    [self waitUntil:^BOOL { return !transfer.isImporting; }];
    XCTAssertEqual(transfer.result.added, 0U);
    XCTAssertEqual(transfer.result.known, 2U);

    NSArray<LWOPMLEntry *> *entries = LWOPMLEntries(transfer.exportedFile, NULL);
    XCTAssertEqualObjects([entries valueForKey:@"name"], (@[@"eins", @"Evening Talk"]));
}

- (void)testAnImportCanBeCalledOff {
    [self serveFeeds];
    NSMutableString *outlines = NSMutableString.new;
    for (NSUInteger i = 0; i < 300; i++) [outlines appendFormat:@"<outline text='%lu' xmlUrl='https://example.org/%lu'/>", (unsigned long)i, (unsigned long)i];
    LWSubscriptionTransfer *transfer = [self newTransfer];
    __block NSUInteger steps = 0;
    id token = [NSNotificationCenter.defaultCenter addObserverForName:LWSubscriptionTransferDidChangeNotification object:transfer queue:nil usingBlock:^(NSNotification *note) {
        steps++;
        if (transfer.done >= 20) [transfer cancel];
    }];
    [transfer importFile:[self fileWith:outlines]];
    [self waitUntil:^BOOL { return !transfer.isImporting; }];
    [NSNotificationCenter.defaultCenter removeObserver:token];
    XCTAssertTrue(transfer.result.isCancelled);
    XCTAssertGreaterThan(steps, 3U);
    XCTAssertGreaterThanOrEqual(transfer.result.added, 20U);
    XCTAssertLessThan(transfer.result.added, 300U);
    [transfer forgetResult];
    XCTAssertNil(transfer.result);
}

- (void)testAFileThatIsNoListIsSaidSo {
    LWSubscriptionTransfer *transfer = [self newTransfer];
    [transfer importFile:[self fileWith:@"<kaputt"]];
    [self waitUntil:^BOOL { return !transfer.isImporting; }];
    XCTAssertEqual(transfer.result.error.code, LWFeedErrorNoPodcast);
    [transfer importFile:[NSURL fileURLWithPath:@"/nowhere.opml"]];
    [self waitUntil:^BOOL { return !transfer.isImporting; }];
    XCTAssertEqualObjects(transfer.result.error.domain, NSCocoaErrorDomain);
}

@end
