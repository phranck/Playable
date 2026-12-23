#import <XCTest/XCTest.h>
#import "LWAudioSettingsPreferences.h"
#import "LWPushRegistration.h"
#import "LWUserManager.h"

/// The manager's designated setup allocates only local state.
@interface LWUserManager (PushFixture)
- (instancetype)initSingleton;
@end

/// Records tokens without an installation.
@interface LWTokenUsers : LWUserManager
/// Stored tokens in order, with `NSNull` for a removal.
@property (nonatomic, strong) NSMutableArray *tokens;
@end
@implementation LWTokenUsers
- (void)storeDeviceToken:(NSString *)token { [self.tokens addObject:token ?: NSNull.null]; }
@end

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
@property (nonatomic, strong) LWTokenUsers *users;
@property (nonatomic, strong) LWRecordingApplication *application;
@property (nonatomic, strong) LWPushRegistration *registration;
/// Permission reported by the system.
@property (nonatomic) UNAuthorizationStatus status;
@end

@implementation LWPushRegistrationTests

- (void)setUp {
    [super setUp];
    NSString *suite = NSUUID.UUID.UUIDString;
    NSUserDefaults *defaults = [[NSUserDefaults alloc] initWithSuiteName:suite];
    [self addTeardownBlock:^{ [defaults removePersistentDomainForName:suite]; }];
    self.defaults = defaults;
    self.users = [[LWTokenUsers alloc] initSingleton];
    self.users.tokens = NSMutableArray.new;
    self.application = LWRecordingApplication.new;
    __weak typeof(self) test = self;
    self.registration = [[LWPushRegistration alloc] initWithUsers:self.users defaults:defaults application:self.application
                                                    authorization:^(void (^completion)(UNAuthorizationStatus)) { completion(test.status); }];
}

/// Four bytes are enough to check the text form, including a leading zero.
- (NSData *)token {
    const unsigned char bytes[] = {0x0a, 0xff, 0x00, 0x1b};
    return [NSData dataWithBytes:bytes length:sizeof bytes];
}

- (void)testPermissionRegistersOnEveryUpdate {
    XCTAssertEqual(self.application.registrations, 0U);
    for (NSNumber *status in @[@(UNAuthorizationStatusAuthorized), @(UNAuthorizationStatusProvisional)]) {
        self.status = status.integerValue;
        [self.registration update];
    }
    XCTAssertEqual(self.application.registrations, 2U);
    XCTAssertEqual(self.application.removals, 0U);
    [self.registration receiveDeviceToken:self.token];
    XCTAssertEqualObjects(self.users.tokens, @[@"0aff001b"]);
}

- (void)testMissingPermissionRemovesTheToken {
    for (NSNumber *status in @[@(UNAuthorizationStatusDenied), @(UNAuthorizationStatusNotDetermined)]) {
        self.status = status.integerValue;
        [self.registration update];
    }
    XCTAssertEqual(self.application.registrations, 0U);
    XCTAssertEqual(self.application.removals, 2U);
    XCTAssertEqualObjects(self.users.tokens, (@[NSNull.null, NSNull.null]));
}

/// A token still on its way must not undo the removal.
- (void)testLateTokenAfterWithdrawnPermissionIsIgnored {
    self.status = UNAuthorizationStatusAuthorized;
    [self.registration update];
    self.status = UNAuthorizationStatusDenied;
    [self.registration update];
    [self.registration receiveDeviceToken:self.token];
    XCTAssertEqualObjects(self.users.tokens, @[NSNull.null]);
}

- (void)testChangedModeUpdatesTheRegistration {
    self.status = UNAuthorizationStatusAuthorized;
    LWAudioSettingsPreferences *preferences = [[LWAudioSettingsPreferences alloc] initWithDefaults:self.defaults preview:nil];
    [preferences setMode:LWAudioAnnouncementSilent forScope:LWAudioScopeFollowed];
    XCTAssertEqual(self.application.registrations, 1U);
}
@end
