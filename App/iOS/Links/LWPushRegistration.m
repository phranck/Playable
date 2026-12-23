#import "LWPushRegistration.h"
#import "LWAudioSettingsPreferences.h"

@interface LWPushRegistration ()
@property (nonatomic, strong) LWAudioSettingsPreferences *preferences;
@property (nonatomic, strong) id<LWRemoteNotificationRegistering> application;
@property (nonatomic, copy) LWPushAuthorization authorization;
@end

@implementation LWPushRegistration

- (instancetype)initWithDefaults:(NSUserDefaults *)defaults
                     application:(id<LWRemoteNotificationRegistering>)application
                   authorization:(LWPushAuthorization)authorization {
    self = [super init];
    if (!self) return nil;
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
    BOOL wanted = permitted && [self.preferences modeForScope:LWAudioScopeFollowed] != LWAudioAnnouncementNone;
    if (self.didCheck) self.didCheck(wanted);
    if (wanted) [self.application registerForRemoteNotifications];
    else [self.application unregisterForRemoteNotifications];
}
@end
