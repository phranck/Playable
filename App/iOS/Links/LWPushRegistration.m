#import "LWPushRegistration.h"
#import "LWAudioSettingsPreferences.h"
#import "LWUserManager.h"

@interface LWPushRegistration ()
@property (nonatomic, strong) LWUserManager *users;
@property (nonatomic, strong) LWAudioSettingsPreferences *preferences;
@property (nonatomic, strong) id<LWRemoteNotificationRegistering> application;
@property (nonatomic, copy) LWPushAuthorization authorization;
/// Result of the latest check. A token can arrive long after its request.
@property (nonatomic) BOOL wanted;
@end

@implementation LWPushRegistration

- (instancetype)initWithUsers:(LWUserManager *)users defaults:(NSUserDefaults *)defaults
                  application:(id<LWRemoteNotificationRegistering>)application
                authorization:(LWPushAuthorization)authorization {
    self = [super init];
    if (!self) return nil;
    _users = users;
    _preferences = [[LWAudioSettingsPreferences alloc] initWithDefaults:defaults preview:nil];
    _application = application;
    _authorization = [authorization copy];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(update)
                                               name:LWAudioAnnouncementModeDidChangeNotification object:defaults];
    return self;
}

- (void)update {
    self.authorization(^(UNAuthorizationStatus status) {
        if (NSThread.isMainThread) [self applyStatus:status];
        else dispatch_async(dispatch_get_main_queue(), ^{ [self applyStatus:status]; });
    });
}

/**
 Combines the permission with the mode, which is read only now because it can change during the request.
 @param status Current permission.
 */
- (void)applyStatus:(UNAuthorizationStatus)status {
    BOOL permitted = status == UNAuthorizationStatusAuthorized || status == UNAuthorizationStatusProvisional;
    self.wanted = permitted && [self.preferences modeForScope:LWAudioScopeFollowed] != LWAudioAnnouncementNone;
    if (self.didCheck) self.didCheck(self.wanted);
    if (self.wanted) {
        [self.application registerForRemoteNotifications];
        return;
    }
    [self.application unregisterForRemoteNotifications];
    [self.users storeDeviceToken:nil];
}

- (void)receiveDeviceToken:(NSData *)token {
    if (!self.wanted || !token.length) return;
    NSMutableString *text = [NSMutableString stringWithCapacity:token.length * 2];
    const unsigned char *bytes = token.bytes;
    for (NSUInteger index = 0; index < token.length; index++) [text appendFormat:@"%02x", bytes[index]];
    [self.users storeDeviceToken:text];
}
@end
