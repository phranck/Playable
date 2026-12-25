#import <XCTest/XCTest.h>
#import "LWBroadcastSubscriptions.h"
#import "LWPushRegistration.h"
#import "PFUser+Playable.h"

/// The subscriptions of one iCloud account, which several devices share. Changes wait while `held` is set.
@interface LWDeliveryCloud : NSObject <LWBroadcastStoring>
@property (nonatomic, strong) NSMutableSet<NSString *> *identifiers;
/// Every identifier ever saved, repeated ones included.
@property (nonatomic, strong) NSMutableArray<NSString *> *saved;
@property (nonatomic, copy) dispatch_block_t waiting;
@property (nonatomic) BOOL held;
@end
@implementation LWDeliveryCloud
- (instancetype)init {
    self = [super init];
    _identifiers = NSMutableSet.new;
    _saved = NSMutableArray.new;
    return self;
}
- (void)findBroadcast:(NSPredicate *)predicate completion:(void (^)(BOOL, NSError *))completion { completion(NO, nil); }
- (void)createRecord:(CKRecord *)record deleteRecords:(NSArray<NSString *> *)names completion:(void (^)(NSError *))completion { completion(nil); }
- (void)loadSubscriptions:(void (^)(NSSet<NSString *> *, NSError *))completion { completion([self.identifiers copy], nil); }
- (void)saveSubscriptions:(NSArray<CKSubscription *> *)subscriptions deleteSubscriptions:(NSArray<NSString *> *)identifiers
               completion:(void (^)(NSError *))completion {
    dispatch_block_t change = ^{
        for (NSString *identifier in identifiers) [self.identifiers removeObject:identifier];
        for (CKSubscription *subscription in subscriptions) {
            [self.identifiers addObject:subscription.subscriptionID];
            [self.saved addObject:subscription.subscriptionID];
        }
        completion(nil);
    };
    if (self.held) self.waiting = change;
    else change();
}
@end

/// One device with its own defaults, permission and selection. It also stands in for the application and the listener.
@interface LWDeliveryDevice : NSObject <LWRemoteNotificationRegistering>
@property (nonatomic, copy) NSSet<NSString *> *channelIDs;
@property (nonatomic, strong) id currentUser;
@property (nonatomic) UNAuthorizationStatus status;
@property (nonatomic) UNNotificationSetting badge;
/// Latest call to the system, `nil` before the first one.
@property (nonatomic, strong) NSNumber *registered;
@property (nonatomic, strong) NSUserDefaults *defaults;
@property (nonatomic, strong) LWBroadcastSubscriptions *subscriptions;
@property (nonatomic, strong) LWPushRegistration *registration;
@end
@implementation LWDeliveryDevice
- (void)registerForRemoteNotifications { self.registered = @YES; }
- (void)unregisterForRemoteNotifications { self.registered = @NO; }
/// No podcast has a second registration.
- (id)podcastWithId:(NSString *)identifier { return nil; }

/**
 Starts the app on this device, wired as both apps do it.
 @param cloud Shared iCloud account.
 */
- (void)launchWithCloud:(LWDeliveryCloud *)cloud {
    __weak typeof(self) device = self;
    self.registered = nil;
    self.subscriptions = [[LWBroadcastSubscriptions alloc] initWithCatalog:(id)self userManager:(id)self favorites:(id)self
                                                                     store:cloud server:@"staging" defaults:self.defaults];
    self.registration = [[LWPushRegistration alloc] initWithDefaults:self.defaults application:self
                                                       authorization:^(void (^completion)(UNAuthorizationStatus, UNNotificationSetting)) {
        completion(device.status, device.badge);
    }];
    self.registration.didCheck = ^(BOOL wanted, BOOL counting) { [device.subscriptions updateWanted:wanted counting:counting]; };
    self.subscriptions.didDecide = ^(BOOL needed) { [device.registration registerIfNeeded:needed]; };
    [self.registration update];
}

- (void)follow:(NSArray<NSString *> *)identifiers {
    self.channelIDs = [NSSet setWithArray:identifiers];
    [NSNotificationCenter.defaultCenter postNotificationName:LWPodcastFavoritesDidChangeNotification object:self];
}

- (void)allow:(UNAuthorizationStatus)status {
    self.status = status;
    [self.registration update];
}
@end

/// Two devices with one iCloud account must not silence each other.
@interface LWPushDeliveryTests : XCTestCase
@property (nonatomic, strong) LWDeliveryCloud *cloud;
@property (nonatomic, strong) LWDeliveryDevice *first;
@property (nonatomic, strong) LWDeliveryDevice *second;
@end

@implementation LWPushDeliveryTests

- (void)setUp {
    [super setUp];
    self.cloud = LWDeliveryCloud.new;
    self.first = [self device];
    self.second = [self device];
}

/// A device that may announce, shows no number and has not been launched.
- (LWDeliveryDevice *)device {
    NSString *suite = NSUUID.UUID.UUIDString;
    LWDeliveryDevice *device = LWDeliveryDevice.new;
    device.defaults = [[NSUserDefaults alloc] initWithSuiteName:suite];
    NSUserDefaults *defaults = device.defaults;
    [self addTeardownBlock:^{ [defaults removePersistentDomainForName:suite]; }];
    device.currentUser = NSObject.new;
    device.channelIDs = NSSet.set;
    device.status = UNAuthorizationStatusAuthorized;
    device.badge = UNNotificationSettingNotSupported;
    return device;
}

/// Launches both devices with the same favorite and returns the subscriptions they share.
- (NSSet<NSString *> *)launchBoth {
    for (LWDeliveryDevice *device in @[self.first, self.second]) {
        [device launchWithCloud:self.cloud];
        [device follow:@[@"show"]];
        XCTAssertEqualObjects(device.registered, @YES);
    }
    XCTAssertEqual(self.cloud.identifiers.count, 2U);
    return [self.cloud.identifiers copy];
}

- (void)testSwitchingOffOneDeviceKeepsTheSubscriptions {
    NSSet *shared = [self launchBoth];
    [self.first allow:UNAuthorizationStatusDenied];
    XCTAssertEqualObjects(self.first.registered, @NO);
    XCTAssertEqualObjects(self.second.registered, @YES);
    XCTAssertEqualObjects(self.cloud.identifiers, shared);
}

- (void)testSigningOutWithoutGuestFavoritesKeepsTheSubscriptions {
    NSSet *shared = [self launchBoth];
    self.first.currentUser = NSObject.new;
    [self.first follow:@[]];
    XCTAssertEqualObjects(self.first.registered, @NO);
    XCTAssertEqualObjects(self.cloud.identifiers, shared);
}

/// This device still gets every push of the account, so what it no longer announces has to go.
- (void)testADeviceThatStillCountsDeletesThem {
    self.first.badge = UNNotificationSettingEnabled;
    [self.first launchWithCloud:self.cloud];
    [self.first follow:@[@"show"]];
    XCTAssertEqual(self.cloud.identifiers.count, 3U);
    [self.first follow:@[]];
    XCTAssertEqualObjects(self.first.registered, @YES);
    XCTAssertEqual(self.cloud.identifiers.count, 1U);
    XCTAssertTrue([LWBroadcastSubscriptions isCountSubscription:self.cloud.identifiers.anyObject]);
}

- (void)testChangedFavoritesReplaceTheSubscriptions {
    [self.first launchWithCloud:self.cloud];
    [self.first follow:@[@"show"]];
    NSSet *old = [self.cloud.identifiers copy];
    [self.first follow:@[@"show", @"other"]];
    XCTAssertEqual(self.cloud.identifiers.count, 2U);
    XCTAssertFalse([self.cloud.identifiers intersectsSet:old]);
}

- (void)testSwitchingOnAgainRegistersAndCreatesNothingTwice {
    NSSet *shared = [self launchBoth];
    [self.first allow:UNAuthorizationStatusDenied];
    [self.first allow:UNAuthorizationStatusAuthorized];
    XCTAssertEqualObjects(self.first.registered, @YES);
    XCTAssertEqualObjects(self.cloud.identifiers, shared);
    XCTAssertEqual(self.cloud.saved.count, 2U);
}

/// The identifiers survive the time without pushes and a new launch. Nothing of the old selection may be announced.
- (void)testOldSubscriptionsGoBeforeTheDeviceRegistersAgain {
    [self.first launchWithCloud:self.cloud];
    [self.first follow:@[@"show"]];
    NSSet *old = [self.cloud.identifiers copy];
    [self.first follow:@[]];
    [self.first launchWithCloud:self.cloud];
    self.cloud.held = YES;
    [self.first follow:@[@"other"]];
    XCTAssertNil(self.first.registered);
    self.cloud.waiting();
    XCTAssertEqualObjects(self.first.registered, @YES);
    XCTAssertEqual(self.cloud.identifiers.count, 2U);
    XCTAssertFalse([self.cloud.identifiers intersectsSet:old]);
}

/// Switched off while iCloud was still answering.
- (void)testALateAnswerDoesNotRegisterAgain {
    [self.first launchWithCloud:self.cloud];
    [self.first follow:@[@"show"]];
    self.cloud.held = YES;
    [self.first follow:@[@"other"]];
    [self.first allow:UNAuthorizationStatusDenied];
    self.cloud.waiting();
    XCTAssertEqualObjects(self.first.registered, @NO);
}

/// An unknown selection is no empty one, so the launch must not end an earlier registration.
- (void)testAnUnknownSelectionDecidesNothing {
    [self.first launchWithCloud:self.cloud];
    XCTAssertNil(self.first.registered);
    self.first.badge = UNNotificationSettingEnabled;
    [self.first.registration update];
    XCTAssertEqualObjects(self.first.registered, @YES);
    XCTAssertEqual(self.cloud.identifiers.count, 0U);
}

@end
