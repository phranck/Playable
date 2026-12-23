#import "LWLiveAnnouncementPolicy.h"
#import "LWCatalogNotifications.h"
#import "LWChannel+PodcastText.h"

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
    NSArray<NSString *> *podcast = (self.registrations ? self.registrations(identifier) : nil) ?: @[identifier];
    if (state == LWChannelStateLive) [self.live addObject:identifier];
    else if (state != LWChannelStatePreshow || [self.live intersectsSet:[NSSet setWithArray:podcast]]) return LWAudioAnnouncementNone;
    for (NSString *member in podcast) {
        if (![self.announced[member] containsObject:@(state)]) continue;
        /// The other registration can end first. This one must not repeat the announcement then.
        [self rememberState:state identifier:identifier];
        return LWAudioAnnouncementNone;
    }
    BOOL followed = source == LWAnnouncementSourcePush;
    if (source == LWAnnouncementSourceLocal) {
        if (!self.followed) {
            self.held[identifier] = @(state);
            return LWAudioAnnouncementNone;
        }
        /// The system displays a follower's push in the background, where nothing here could withdraw a second one.
        if (!self.recordFollowedStart && [self.followed containsObject:identifier]) return LWAudioAnnouncementNone;
        /// The backend knows single registrations only and sends nothing for this one.
        followed = [self.followed intersectsSet:[NSSet setWithArray:podcast]];
    }
    LWAudioAnnouncement mode = [self.preferences modeForScope:followed ? LWAudioScopeFollowed : LWAudioScopeOther];
    if (mode == LWAudioAnnouncementNone) return mode;
    [self rememberState:state identifier:identifier];
    BOOL local = source == LWAnnouncementSourceLocal;
    if (local && followed && self.recordFollowedStart && self.recordFollowedStart(podcast, state)) return LWAudioAnnouncementNone;
    return mode;
}

/**
 Keeps an announced phase until this registration goes off air.
 @param state Preshow or live.
 @param identifier Registration that reported it.
 */
- (void)rememberState:(LWChannelState)state identifier:(NSString *)identifier {
    if (!self.announced[identifier]) self.announced[identifier] = NSMutableSet.new;
    [self.announced[identifier] addObject:@(state)];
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
    /// The backend names the same keys in its pushes, for which iOS searches the default table.
    NSBundle *bundle = [NSBundle bundleForClass:self];
    content.title = live ? NSLocalizedStringFromTableInBundle(@"channel_state_title_live", nil, bundle, @"Title of an announcement")
                         : NSLocalizedStringFromTableInBundle(@"channel_state_title_preshow", nil, bundle, @"Title of an announcement");
    NSString *format = live ? NSLocalizedStringFromTableInBundle(@"channel_state_message_live", nil, bundle, @"Text of an announcement")
                            : NSLocalizedStringFromTableInBundle(@"channel_state_message_preshow", nil, bundle, @"Text of an announcement");
    content.body = [NSString stringWithFormat:format, channel.podcastTitle];
    /// The same shape as the backend's payload, so both are opened the same way.
    content.userInfo = @{kRemoteNotificationPayloadKey: @{kUserInfoChannelIdKey: channel.channelId}};
    /// The app bundles no tones, so the chosen one cannot be named here.
    if (mode == LWAudioAnnouncementWithSound) content.sound = UNNotificationSound.defaultSound;
    return content;
}
@end
