#import "LWNotificationResponder.h"
#import "LWCatalogNotifications.h"
#import "LWLinkRouter.h"
#import "LWLocalAnnouncer.h"

@interface LWNotificationResponder ()
/// Request identifier and delivery date of the latest selection. A later broadcast reuses only the identifier.
@property (nonatomic, copy, nullable) NSArray *opened;
/// Content selected before a window could open it.
@property (nonatomic, copy, nullable) NSDictionary *waiting;
@end

@implementation LWNotificationResponder

+ (instancetype)sharedResponder {
    static LWNotificationResponder *responder;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ responder = [self new]; });
    return responder;
}

- (void)setLinks:(LWLinkRouter *)links {
    _links = links;
    NSDictionary *userInfo = self.waiting;
    if (!links || !userInfo) return;
    self.waiting = nil;
    [links openNotificationUserInfo:userInfo];
}

- (void)openResponse:(UNNotificationResponse *)response {
    if (![response.actionIdentifier isEqualToString:UNNotificationDefaultActionIdentifier]) return;
    UNNotification *notification = response.notification;
    NSArray *selection = @[notification.request.identifier, notification.date];
    if ([self.opened isEqual:selection]) return;
    self.opened = selection;
    NSDictionary *userInfo = notification.request.content.userInfo;
    LWLinkRouter *links = self.links;
    if (links) [links openNotificationUserInfo:userInfo];
    else self.waiting = userInfo;
}

/**
 Reads a broadcast push. An announcement made by the app itself names no state, because it is already decided.
 @param userInfo Payload of the notification.
 @returns How to announce it, or `nil` if it is no broadcast push or nobody can decide.
 */
- (NSNumber *)announcementForUserInfo:(NSDictionary *)userInfo {
    LWLocalAnnouncer *announcer = self.announcer;
    NSDictionary *payload = userInfo[kRemoteNotificationPayloadKey];
    if (!announcer || ![payload isKindOfClass:NSDictionary.class]) return nil;
    NSString *identifier = payload[kUserInfoChannelIdKey];
    NSString *state = payload[kUserInfoChannelStateKey];
    if (![identifier isKindOfClass:NSString.class] || ![state isKindOfClass:NSString.class]) return nil;
    return @([announcer announcementForPushedState:state identifier:identifier]);
}

/**
 Shows a notification over the open app as it would appear elsewhere, but no phase of a broadcast twice.
 @param center Center that received the notification.
 @param notification Local announcement or push.
 @param completionHandler Receives a banner and list entry, with sound only where the mode or the content has one.
 A phase that was already announced receives nothing.
 */
- (void)userNotificationCenter:(UNUserNotificationCenter *)center willPresentNotification:(UNNotification *)notification
         withCompletionHandler:(void (^)(UNNotificationPresentationOptions))completionHandler {
    UNNotificationPresentationOptions options = UNNotificationPresentationOptionBanner | UNNotificationPresentationOptionList;
    NSNumber *announcement = [self announcementForUserInfo:notification.request.content.userInfo];
    BOOL audible = announcement ? announcement.integerValue == LWAudioAnnouncementWithSound
                                : notification.request.content.sound != nil;
    if ([announcement isEqual:@(LWAudioAnnouncementNone)]) options = UNNotificationPresentationOptionNone;
    else if (audible) options |= UNNotificationPresentationOptionSound;
    completionHandler(options);
}

/**
 Opens a selection. At a cold launch the connecting scene can receive the same response.
 @param center Center that delivered the notification.
 @param response Selection or dismissal.
 @param completionHandler Called once the request was handed over. Loading continues without the system waiting.
 */
- (void)userNotificationCenter:(UNUserNotificationCenter *)center didReceiveNotificationResponse:(UNNotificationResponse *)response
         withCompletionHandler:(void (^)(void))completionHandler {
    [self openResponse:response];
    completionHandler();
}
@end
