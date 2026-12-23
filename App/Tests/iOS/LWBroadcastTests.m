#import <XCTest/XCTest.h>
#import "LWBroadcastReporter.h"
#import "LWBroadcastSubscriptions.h"
#import "LWCatalogNotifications.h"
#import "LWChannelManager.h"
#import "PFUser+Podlive.h"
#import "LWUserManager.h"

/// Keeps records and subscriptions in memory and answers at once.
@interface LWBroadcastFixtureStore : NSObject <LWBroadcastStoring>
@property (nonatomic, strong) NSMutableArray<CKRecord *> *records;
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
- (void)findBroadcast:(NSPredicate *)predicate completion:(void (^)(BOOL, NSError *))completion { completion(self.found, nil); }
- (void)createRecord:(CKRecord *)record completion:(void (^)(NSError *))completion {
    [self.records addObject:record];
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

- (LWBroadcastReporter *)reporter {
    return [[LWBroadcastReporter alloc] initWithCatalog:(id)self.catalog store:self.store server:@"staging"];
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
    XCTAssertEqualObjects(record[LWBroadcastNameKey], @"Freak Show");
    self.store.found = YES;
    [self reportState:@"live" date:@"2026-12-23T01:42:40.000Z"];
    XCTAssertEqual(self.store.records.count, 1U);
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

- (void)testSubscriptionsFollowTheSelection {
    self.store.subscriptions[@"other-device"] = (id)NSNull.null;
    LWBroadcastSubscriptions *subscriptions = [[LWBroadcastSubscriptions alloc] initWithCatalog:(id)self.catalog
        userManager:(id)self.favorites favorites:(id)self.favorites store:self.store server:@"staging" defaults:self.defaults];
    subscriptions.wanted = YES;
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
    subscriptions.wanted = YES;
    XCTAssertEqual(self.store.subscriptions.count, 3U);
    XCTAssertNotEqualObjects([NSSet setWithArray:self.store.subscriptions.allKeys], first);
    subscriptions.wanted = NO;
    XCTAssertEqualObjects(self.store.subscriptions.allKeys, @[@"other-device"]);
}
@end
