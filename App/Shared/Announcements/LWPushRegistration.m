#import "LWPushRegistration.h"
#import "LWAudioSettingsPreferences.h"

@interface LWPushRegistration ()
@property (nonatomic, strong) LWAudioSettingsPreferences *preferences;
@property (nonatomic, strong) id<LWRemoteNotificationRegistering> application;
@property (nonatomic, copy) LWPushAuthorization authorization;
/// The missing setting was requested in this launch.
@property (nonatomic) BOOL extended;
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

- (void)registerIfNeeded:(BOOL)needed {
    if (needed) [self.application registerForRemoteNotifications];
    else [self.application unregisterForRemoteNotifications];
}

- (void)update {
    self.authorization(^(UNAuthorizationStatus status, UNNotificationSetting badge) {
        if (NSThread.isMainThread) [self applyStatus:status badge:badge];
        else dispatch_async(dispatch_get_main_queue(), ^{ [self applyStatus:status badge:badge]; });
    });
}

/**
 Combines the permission with the mode, which is read only now because it can change during the request.
 @param status Current permission.
 @param badge Setting for the number on the app icon.
 */
- (void)applyStatus:(UNAuthorizationStatus)status badge:(UNNotificationSetting)badge {
    BOOL permitted = status == UNAuthorizationStatusAuthorized || status == UNAuthorizationStatusProvisional;
    BOOL wanted = permitted && [self.preferences modeForScope:LWAudioScopeFollowed] != LWAudioAnnouncementNone;
    BOOL counting = permitted && badge == UNNotificationSettingEnabled;
    if (self.didCheck) self.didCheck(wanted, counting);
    if (status != UNAuthorizationStatusAuthorized || badge != UNNotificationSettingNotSupported || self.extended || !self.extendPermission) return;
    self.extended = YES;
    self.extendPermission(^{ [self update]; });
}
@end
