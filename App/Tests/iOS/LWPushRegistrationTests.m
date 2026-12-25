#import <XCTest/XCTest.h>
#import "LWAudioSettingsPreferences.h"
#import "LWPushRegistration.h"

/// Records what would reach Apple's push service.
@interface LWRecordingApplication : NSObject <LWRemoteNotificationRegistering>
@property (nonatomic) NSUInteger registrations;
@property (nonatomic) NSUInteger removals;
@end
@implementation LWRecordingApplication
- (void)registerForRemoteNotifications { self.registrations++; }
- (void)unregisterForRemoteNotifications { self.removals++; }
@end

@interface LWPushRegistrationTests : XCTestCase
@property (nonatomic, strong) NSUserDefaults *defaults;
@property (nonatomic, strong) LWRecordingApplication *application;
@property (nonatomic, strong) LWPushRegistration *registration;
/// Permission reported by the system.
@property (nonatomic) UNAuthorizationStatus status;
/// Setting for the number on the icon reported by the system.
@property (nonatomic) UNNotificationSetting badge;
@end

@implementation LWPushRegistrationTests

- (void)setUp {
    [super setUp];
    NSString *suite = NSUUID.UUID.UUIDString;
    NSUserDefaults *defaults = [[NSUserDefaults alloc] initWithSuiteName:suite];
    [self addTeardownBlock:^{ [defaults removePersistentDomainForName:suite]; }];
    self.defaults = defaults;
    self.application = LWRecordingApplication.new;
    __weak typeof(self) test = self;
    self.registration = [[LWPushRegistration alloc] initWithDefaults:defaults application:self.application
                                                       authorization:^(void (^completion)(UNAuthorizationStatus, UNNotificationSetting)) { completion(test.status, test.badge); }];
}

- (void)testOnlyAPermissionAllowsAnnouncements {
    NSMutableArray<NSNumber *> *checks = NSMutableArray.new;
    self.registration.didCheck = ^(BOOL wanted, BOOL counting) { [checks addObject:@(wanted)]; };
    for (NSNumber *status in @[@(UNAuthorizationStatusAuthorized), @(UNAuthorizationStatusProvisional),
                               @(UNAuthorizationStatusDenied), @(UNAuthorizationStatusNotDetermined)]) {
        self.status = status.integerValue;
        [self.registration update];
    }
    XCTAssertEqualObjects(checks, (@[@YES, @YES, @NO, @NO]));
    /// A check alone changes nothing, because the followed podcasts count as well.
    XCTAssertEqual(self.application.registrations + self.application.removals, 0U);
}

/// A repeated registration is the only retry after a failed one.
- (void)testEveryDecisionReachesTheSystem {
    for (NSNumber *needed in @[@YES, @YES, @NO]) [self.registration registerIfNeeded:needed.boolValue];
    XCTAssertEqual(self.application.registrations, 2U);
    XCTAssertEqual(self.application.removals, 1U);
}

/// Announcements stay when the listener switches off only the number.
- (void)testNumberHasItsOwnSetting {
    __block NSArray *checked;
    self.registration.didCheck = ^(BOOL wanted, BOOL counting) { checked = @[@(wanted), @(counting)]; };
    self.status = UNAuthorizationStatusAuthorized;
    self.badge = UNNotificationSettingEnabled;
    [self.registration update];
    XCTAssertEqualObjects(checked, (@[@YES, @YES]));
    self.badge = UNNotificationSettingDisabled;
    [self.registration update];
    XCTAssertEqualObjects(checked, (@[@YES, @NO]));
    self.status = UNAuthorizationStatusDenied;
    self.badge = UNNotificationSettingEnabled;
    [self.registration update];
    XCTAssertEqualObjects(checked, (@[@NO, @NO]));
}

/// Asking is allowed only when it cannot show a question, and a listener who switched the number off is left alone.
- (void)testEarlierPermissionIsExtendedOnce {
    __block NSUInteger requests = 0;
    __weak typeof(self) test = self;
    self.registration.extendPermission = ^(dispatch_block_t completion) {
        requests++;
        test.badge = UNNotificationSettingEnabled;
        completion();
    };
    for (NSNumber *status in @[@(UNAuthorizationStatusNotDetermined), @(UNAuthorizationStatusDenied)]) {
        self.status = status.integerValue;
        [self.registration update];
    }
    self.status = UNAuthorizationStatusAuthorized;
    self.badge = UNNotificationSettingDisabled;
    [self.registration update];
    XCTAssertEqual(requests, 0U);
    __block BOOL counts = NO;
    self.registration.didCheck = ^(BOOL wanted, BOOL counting) { counts = counting; };
    self.badge = UNNotificationSettingNotSupported;
    [self.registration update];
    XCTAssertTrue(counts);
    self.badge = UNNotificationSettingNotSupported;
    [self.registration update];
    XCTAssertEqual(requests, 1U);
}

- (void)testChangedModeIsCheckedAgain {
    __block NSUInteger checks = 0;
    self.registration.didCheck = ^(BOOL wanted, BOOL counting) { checks += wanted; };
    self.status = UNAuthorizationStatusAuthorized;
    LWAudioSettingsPreferences *preferences = [[LWAudioSettingsPreferences alloc] initWithDefaults:self.defaults preview:nil];
    [preferences setMode:LWAudioAnnouncementSilent forScope:LWAudioScopeFollowed];
    XCTAssertEqual(checks, 1U);
}
@end
