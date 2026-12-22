#import "LWLiveAnnouncementPolicy.h"
#import "LWCatalogNotifications.h"
#import "LWPodcastPresentation.h"

@interface LWLiveAnnouncementPolicy ()
@property (nonatomic, strong) LWAudioSettingsPreferences *preferences;
/// `nil` until the subscriptions are known. An empty set means that nothing is followed.
@property (nonatomic, copy, nullable) NSSet<NSString *> *followed;
/// States already announced in each running broadcast.
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSMutableSet<NSNumber *> *> *announced;
/// Podcasts that reached live in the running broadcast. A late preshow report is out of date for them.
@property (nonatomic, strong) NSMutableSet<NSString *> *live;
/// Latest local report of each podcast that arrived before the subscriptions.
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSNumber *> *held;
@end

@implementation LWLiveAnnouncementPolicy

- (instancetype)initWithPreferences:(LWAudioSettingsPreferences *)preferences {
    self = [super init];
    if (!self) return nil;
    _preferences = preferences;
    _announced = NSMutableDictionary.new;
    _live = NSMutableSet.new;
    _held = NSMutableDictionary.new;
    return self;
}

- (LWAudioAnnouncement)announcementForState:(LWChannelState)state identifier:(NSString *)identifier source:(LWAnnouncementSource)source {
    if (state == LWChannelStateOffline || state == LWChannelStateOnline) {
        [self.announced removeObjectForKey:identifier];
        [self.held removeObjectForKey:identifier];
        [self.live removeObject:identifier];
        return LWAudioAnnouncementNone;
    }
    if (state == LWChannelStateLive) [self.live addObject:identifier];
    else if (state != LWChannelStatePreshow || [self.live containsObject:identifier]) return LWAudioAnnouncementNone;
    if ([self.announced[identifier] containsObject:@(state)]) return LWAudioAnnouncementNone;
    if (source == LWAnnouncementSourceLocal) {
        if (!self.followed) {
            self.held[identifier] = @(state);
            return LWAudioAnnouncementNone;
        }
        /// The system displays a follower's push in the background, where nothing here could withdraw a second one.
        if ([self.followed containsObject:identifier]) return LWAudioAnnouncementNone;
    }
    LWAudioAnnouncement mode = [self.preferences modeForScope:source == LWAnnouncementSourcePush ? LWAudioScopeFollowed : LWAudioScopeOther];
    if (mode == LWAudioAnnouncementNone) return mode;
    if (!self.announced[identifier]) self.announced[identifier] = NSMutableSet.new;
    [self.announced[identifier] addObject:@(state)];
    return mode;
}

- (void)forgetBroadcasts {
    [self.announced removeAllObjects];
    [self.held removeAllObjects];
    [self.live removeAllObjects];
}

- (void)adoptState:(LWChannelState)state identifier:(NSString *)identifier {
    switch (state) {
        case LWChannelStatePreshow:
            self.announced[identifier] = [NSMutableSet setWithObject:@(state)];
            break;
        case LWChannelStateLive:
        case LWChannelStateBreak:
        case LWChannelStatePostShow:
            self.announced[identifier] = [NSMutableSet setWithObjects:@(LWChannelStatePreshow), @(LWChannelStateLive), nil];
            [self.live addObject:identifier];
            break;
        default:
            /// Neither phase has been reached.
            break;
    }
}

- (void)setFollowedIdentifiers:(NSSet<NSString *> *)identifiers handler:(LWAnnouncementHandler)handler {
    self.followed = identifiers;
    if (!identifiers) return;
    /// The handler may report another state, so it never sees a collection being enumerated.
    NSDictionary<NSString *, NSNumber *> *held = self.held.copy;
    [self.held removeAllObjects];
    [held enumerateKeysAndObjectsUsingBlock:^(NSString *identifier, NSNumber *state, BOOL *stop) {
        LWAudioAnnouncement mode = [self announcementForState:state.integerValue identifier:identifier source:LWAnnouncementSourceLocal];
        if (mode != LWAudioAnnouncementNone) handler(identifier, state.integerValue, mode);
    }];
}

+ (UNNotificationContent *)contentForChannel:(LWChannel *)channel state:(LWChannelState)state mode:(LWAudioAnnouncement)mode {
    BOOL live = state == LWChannelStateLive;
    UNMutableNotificationContent *content = UNMutableNotificationContent.new;
    content.title = live ? NSLocalizedStringFromTable(@"New Live Stream", @"Links", @"Title of an announcement")
                         : NSLocalizedStringFromTable(@"New Preshow", @"Links", @"Title of an announcement");
    NSString *format = live ? NSLocalizedStringFromTable(@"'%@' has started live stream.", @"Links", @"Text of an announcement")
                            : NSLocalizedStringFromTable(@"'%@' has started preshow.", @"Links", @"Text of an announcement");
    content.body = [NSString stringWithFormat:format, channel.podcastTitle];
    /// The same shape as the backend's payload, so both are opened the same way.
    content.userInfo = @{kRemoteNotificationPayloadKey: @{kUserInfoChannelIdKey: channel.channelId}};
    /// The app bundles no tones, so the chosen one cannot be named here.
    if (mode == LWAudioAnnouncementWithSound) content.sound = UNNotificationSound.defaultSound;
    return content;
}
@end
