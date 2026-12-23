#import <XCTest/XCTest.h>
#import "LWBroadcastReporter.h"
#import "LWBroadcastSubscriptions.h"
#import "LWCatalogNotifications.h"
#import "LWChannelManager.h"
#import "LWPodcastCard.h"
#import "PFUser+Playable.h"
#import "LWUserManager.h"
#import "Playable-Swift.h"

/// Keeps records and subscriptions in memory and answers at once.
@interface LWBroadcastFixtureStore : NSObject <LWBroadcastStoring>
@property (nonatomic, strong) NSMutableArray<CKRecord *> *records;
/// Names of the records removed with the latest report.
@property (nonatomic, copy) NSArray<NSString *> *removed;
/// Latest search for an earlier report.
@property (nonatomic, strong) NSPredicate *search;
@property (nonatomic, strong) NSMutableDictionary<NSString *, CKSubscription *> *subscriptions;
/// Answer to the search for an earlier report.
@property (nonatomic) BOOL found;
/// Result of the next changes, `nil` for success.
@property (nonatomic, strong) NSError *failure;
@end
@implementation LWBroadcastFixtureStore
- (instancetype)init {
    self = [super init];
    _records = NSMutableArray.new;
    _subscriptions = NSMutableDictionary.new;
    return self;
}
- (void)findBroadcast:(NSPredicate *)predicate completion:(void (^)(BOOL, NSError *))completion {
    self.search = predicate;
    completion(self.found, nil);
}
- (void)createRecord:(CKRecord *)record deleteRecords:(NSArray<NSString *> *)names completion:(void (^)(NSError *))completion {
    [self.records addObject:record];
    self.removed = names;
    completion(self.failure);
}
- (void)loadSubscriptions:(void (^)(NSSet<NSString *> *, NSError *))completion {
    completion([NSSet setWithArray:self.subscriptions.allKeys], nil);
}
- (void)saveSubscriptions:(NSArray<CKSubscription *> *)subscriptions deleteSubscriptions:(NSArray<NSString *> *)identifiers
               completion:(void (^)(NSError *))completion {
    if (!self.failure) {
        [self.subscriptions removeObjectsForKeys:identifiers];
        for (CKSubscription *subscription in subscriptions) self.subscriptions[subscription.subscriptionID] = subscription;
    }
    completion(self.failure);
}
@end

/// Knows one podcast and no server.
@interface LWBroadcastFixtureCatalog : NSObject
@property (nonatomic, strong) LWChannel *channel;
@end
@implementation LWBroadcastFixtureCatalog
- (void)loadChannelWithId:(NSString *)identifier completion:(LWChannelHandler)completion { completion([self podcastWithId:identifier]); }
- (LWChannel *)podcastWithId:(NSString *)identifier { return [identifier isEqual:self.channel.channelId] ? self.channel : nil; }
@end

/// Selection and listener without storage.
@interface LWBroadcastFixtureFavorites : NSObject
@property (nonatomic, copy) NSSet<NSString *> *channelIDs;
@property (nonatomic, strong) id currentUser;
@end
@implementation LWBroadcastFixtureFavorites
@end

@interface LWBroadcastTests : XCTestCase
@property (nonatomic, strong) LWBroadcastFixtureStore *store;
@property (nonatomic, strong) LWBroadcastFixtureCatalog *catalog;
@property (nonatomic, strong) LWBroadcastFixtureFavorites *favorites;
@property (nonatomic, strong) NSUserDefaults *defaults;
@end

@implementation LWBroadcastTests

- (void)setUp {
    [super setUp];
    PFObject *object = [[PFObject alloc] initWithClassName:kLWChannelClassName];
    object.objectId = @"show";
    object[LWChannelFieldName] = @"Freak Show";
    self.catalog = LWBroadcastFixtureCatalog.new;
    self.catalog.channel = [LWChannel channelWithObject:object];
    self.store = LWBroadcastFixtureStore.new;
    self.favorites = LWBroadcastFixtureFavorites.new;
    self.favorites.currentUser = NSObject.new;
    NSString *suite = NSUUID.UUID.UUIDString;
    NSUserDefaults *defaults = [[NSUserDefaults alloc] initWithSuiteName:suite];
    [self addTeardownBlock:^{ [defaults removePersistentDomainForName:suite]; }];
    self.defaults = defaults;
}

/**
 Posts a state report as the catalog does.
 @param state New state.
 @param date Time of the change, or `nil` for a state found while loading.
 */
- (void)reportState:(NSString *)state date:(NSString *)date {
    NSMutableDictionary *info = [@{kUserInfoChannelIdKey: @"show", kUserInfoChannelStateKey: state} mutableCopy];
    info[kUserInfoChangeDateKey] = date;
    [NSNotificationCenter.defaultCenter postNotificationName:LWPushNotificationChannelStateUpdated object:nil userInfo:info];
}

/**
 Posts the end of a broadcast as the catalog does.
 @param date Time of the change, or `nil` for a state found while loading.
 */
- (void)reportEndAt:(NSString *)date {
    NSMutableDictionary *info = [@{kUserInfoChannelIdKey: @"show", kUserInfoChannelStateKey: @"offline",
                                   kUserInfoBroadcastEndedKey: @YES} mutableCopy];
    info[kUserInfoChangeDateKey] = date;
    [NSNotificationCenter.defaultCenter postNotificationName:LWPushNotificationChannelStateUpdated object:nil userInfo:info];
}

- (LWBroadcastReporter *)reporter {
    return [[LWBroadcastReporter alloc] initWithCatalog:(id)self.catalog store:self.store server:@"staging" defaults:self.defaults];
}

- (void)testOnlyTheObservedStartIsReported {
    __block NSUInteger reports = 0;
    LWBroadcastReporter *reporter = self.reporter;
    reporter.didReport = ^(NSString *identifier, LWChannelState state) { reports++; };
    [self reportState:@"live" date:nil];
    [self reportState:@"offline" date:@"2026-12-23T01:42:16.054Z"];
    XCTAssertEqual(self.store.records.count, 0U);
    [self reportState:@"live" date:@"2026-12-23T01:42:16.054Z"];
    XCTAssertEqual(reports, 1U);
    CKRecord *record = self.store.records.firstObject;
    XCTAssertEqualObjects(record.recordID.recordName, @"staging.show.live.2026-12-23T01:42:16.054Z");
    XCTAssertEqualObjects(record[LWBroadcastPodcastKey], @"show");
    self.store.found = YES;
    [self reportState:@"live" date:@"2026-12-23T01:42:40.000Z"];
    XCTAssertEqual(self.store.records.count, 1U);
}

/// Every icon that counts broadcasts needs the end, but nobody announces it.
- (void)testObservedEndIsReportedOnce {
    __block NSUInteger announcements = 0;
    LWBroadcastReporter *reporter = self.reporter;
    reporter.didReport = ^(NSString *identifier, LWChannelState state) { announcements++; };
    [self reportEndAt:nil];
    XCTAssertEqual(self.store.records.count, 0U);
    [self reportEndAt:@"2026-12-23T01:42:16.054Z"];
    CKRecord *record = self.store.records.firstObject;
    XCTAssertEqualObjects(record.recordID.recordName, @"staging.show.offline.2026-12-23T01:42:16.054Z");
    XCTAssertEqualObjects([NSSet setWithArray:record.allKeys],
                          ([NSSet setWithArray:@[LWBroadcastServerKey, LWBroadcastPodcastKey, LWBroadcastChannelKey,
                                                 LWBroadcastStateKey, LWBroadcastDateKey, LWBroadcastCollapseKey]]));
    self.store.found = YES;
    [self reportEndAt:@"2026-12-23T01:42:40.000Z"];
    XCTAssertEqual(self.store.records.count, 1U);
    XCTAssertEqual(announcements, 0U);
}

/// The podcast still counts while another of its registrations is on air.
- (void)testEndWaitsForTheLastRegistration {
    PFObject *other = [[PFObject alloc] initWithClassName:kLWChannelClassName];
    other.objectId = @"other";
    other[LWChannelFieldState] = @"live";
    LWChannel *member = self.catalog.channel;
    self.catalog.channel = [[LWPodcastCard alloc] initWithMembers:@[member, [LWChannel channelWithObject:other]] identifier:@"show"];
    LWBroadcastReporter *reporter = self.reporter;
    [self reportEndAt:@"2026-12-23T01:42:16.054Z"];
    XCTAssertEqual(self.store.records.count, 0U);
    other[LWChannelFieldState] = @"offline";
    [self reportEndAt:@"2026-12-23T01:43:16.054Z"];
    XCTAssertEqual(self.store.records.count, 1U);
    XCTAssertNotNil(reporter);
}

/// Another app was faster, so its report also reaches this device.
- (void)testTakenIdentifierIsNoOwnReport {
    __block NSUInteger reports = 0;
    LWBroadcastReporter *reporter = self.reporter;
    reporter.didReport = ^(NSString *identifier, LWChannelState state) { reports++; };
    self.store.failure = [NSError errorWithDomain:CKErrorDomain code:CKErrorServerRecordChanged userInfo:nil];
    [self reportState:@"live" date:@"2026-12-23T01:42:16.054Z"];
    XCTAssertEqual(self.store.records.count, 1U);
    XCTAssertEqual(reports, 0U);
}

- (void)testLaterReportRemovesOwnOldOnes {
    LWBroadcastReporter *reporter = self.reporter;
    [self reportState:@"live" date:@"2026-12-21T01:00:00.000Z"];
    [self reportState:@"live" date:@"2026-12-21T20:00:00.000Z"];
    XCTAssertEqualObjects(self.store.removed, @[]);
    [self reportState:@"live" date:@"2026-12-22T10:00:00.000Z"];
    XCTAssertEqualObjects(self.store.removed, @[@"staging.show.live.2026-12-21T01:00:00.000Z"]);
    [self reportState:@"live" date:@"2026-12-22T12:00:00.000Z"];
    XCTAssertEqualObjects(self.store.removed, @[]);
    XCTAssertNotNil(reporter);
}

/// Otherwise one false report could hold back every later one.
- (void)testReportDatedInTheFutureHoldsNothingBack {
    LWBroadcastReporter *reporter = self.reporter;
    [self reportState:@"live" date:@"2026-12-23T01:42:16.054Z"];
    CKRecord *report = self.store.records.firstObject;
    NSDate *date = report[LWBroadcastDateKey];
    XCTAssertTrue([self.store.search evaluateWithObject:report]);
    report[LWBroadcastDateKey] = [date dateByAddingTimeInterval:3600];
    XCTAssertFalse([self.store.search evaluateWithObject:report]);
    XCTAssertNotNil(reporter);
}

/// The extension shows names from this copy only, so it has to follow the selection.
- (void)testExtensionKnowsTheFollowedPodcasts {
    LWFollowedPodcastsMirror *mirror = [[LWFollowedPodcastsMirror alloc] initWithCatalog:(id)self.catalog
                                                                               favorites:(id)self.favorites shared:self.defaults];
    void (^select)(NSSet *) = ^(NSSet *identifiers) {
        self.favorites.channelIDs = identifiers;
        [NSNotificationCenter.defaultCenter postNotificationName:LWPodcastFavoritesDidChangeNotification object:self.favorites];
    };
    select([NSSet setWithObjects:@"show", @"unknown", nil]);
    XCTAssertEqualObjects([self.defaults dictionaryForKey:@"FollowedPodcasts"], @{@"show": @{@"name": @"Freak Show"}});
    select(NSSet.set);
    XCTAssertEqualObjects([self.defaults dictionaryForKey:@"FollowedPodcasts"], @{});
    XCTAssertNotNil(mirror);
}

- (void)testSubscriptionsFollowTheSelection {
    self.store.subscriptions[@"other-device"] = (id)NSNull.null;
    LWBroadcastSubscriptions *subscriptions = [[LWBroadcastSubscriptions alloc] initWithCatalog:(id)self.catalog
        userManager:(id)self.favorites favorites:(id)self.favorites store:self.store server:@"staging" defaults:self.defaults];
    [subscriptions updateWanted:YES counting:NO];
    XCTAssertEqual(self.store.subscriptions.count, 1U);
    void (^select)(NSSet *) = ^(NSSet *identifiers) {
        self.favorites.channelIDs = identifiers;
        [NSNotificationCenter.defaultCenter postNotificationName:LWPodcastFavoritesDidChangeNotification object:self.favorites];
    };
    select([NSSet setWithObject:@"show"]);
    NSSet *first = [NSSet setWithArray:self.store.subscriptions.allKeys];
    XCTAssertEqual(first.count, 3U);
    /// A failed change leaves the old subscriptions, and the next one still removes them.
    self.store.failure = [NSError errorWithDomain:CKErrorDomain code:CKErrorNetworkFailure userInfo:nil];
    select([NSSet setWithObjects:@"show", @"second", nil]);
    XCTAssertEqualObjects([NSSet setWithArray:self.store.subscriptions.allKeys], first);
    self.store.failure = nil;
    [subscriptions updateWanted:YES counting:NO];
    XCTAssertEqual(self.store.subscriptions.count, 3U);
    XCTAssertNotEqualObjects([NSSet setWithArray:self.store.subscriptions.allKeys], first);
    [subscriptions updateWanted:NO counting:NO];
    XCTAssertEqualObjects(self.store.subscriptions.allKeys, @[@"other-device"]);
}

/// The icon counts every podcast, also for a listener who follows none, and nothing of it may be seen or heard.
- (void)testSilentSubscriptionExistsOnlyForTheIcon {
    LWBroadcastSubscriptions *subscriptions = [[LWBroadcastSubscriptions alloc] initWithCatalog:(id)self.catalog
        userManager:(id)self.favorites favorites:(id)self.favorites store:self.store server:@"staging" defaults:self.defaults];
    [subscriptions updateWanted:NO counting:YES];
    CKQuerySubscription *silent = (CKQuerySubscription *)self.store.subscriptions.allValues.firstObject;
    XCTAssertTrue([LWBroadcastSubscriptions isCountSubscription:silent.subscriptionID]);
    XCTAssertEqual(silent.querySubscriptionOptions, CKQuerySubscriptionOptionsFiresOnRecordCreation);
    CKNotificationInfo *info = silent.notificationInfo;
    XCTAssertTrue(info.shouldSendContentAvailable);
    XCTAssertFalse(info.shouldBadge || info.shouldSendMutableContent);
    for (NSString *key in @[@"alertBody", @"alertLocalizationKey", @"title", @"titleLocalizationKey", @"subtitle", @"soundName"]) {
        XCTAssertNil([info valueForKey:key], @"%@", key);
    }
    /// Every state of every podcast, but only on this server.
    XCTAssertEqualObjects(silent.predicate.predicateFormat, @"server == \"staging\"");
    self.favorites.channelIDs = [NSSet setWithObject:@"show"];
    [NSNotificationCenter.defaultCenter postNotificationName:LWPodcastFavoritesDidChangeNotification object:self.favorites];
    [subscriptions updateWanted:YES counting:YES];
    XCTAssertEqual(self.store.subscriptions.count, 3U);
    [subscriptions updateWanted:YES counting:NO];
    XCTAssertEqual(self.store.subscriptions.count, 2U);
    for (NSString *identifier in self.store.subscriptions) XCTAssertFalse([LWBroadcastSubscriptions isCountSubscription:identifier]);
    [subscriptions updateWanted:NO counting:NO];
    XCTAssertEqual(self.store.subscriptions.count, 0U);
}
@end
