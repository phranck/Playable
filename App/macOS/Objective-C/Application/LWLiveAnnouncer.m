//
//  Created by Frank Gregor on 21.09.26.
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWLiveAnnouncer.h"
#import "LWBroadcastCloud.h"
#import "LWChannel.h"
#import "LWChannel+Convenience.h"
#import "LWChannel+PodcastText.h"
#import "LWLiveAnnouncementPolicy.h"
#import "LWLocalAnnouncer.h"
#import "LWNotificationSound.h"
#import "PFUser+Playable.h"
#import "PlayableMac-Swift.h"

// The same keys the pushes name, so all notifications read identically.
static NSString *const kLiveTitleKeyFormat   = @"channel_state_title_%@";
static NSString *const kLiveMessageKeyFormat = @"channel_state_message_%@";

// What the backend puts in its category, so a notification made here is handled the same way when it
// is clicked.
static NSString *const kChannelStateCategory = @"CHANNEL_STATE_UPDATED";

// Every push from iCloud carries its details under this key.
static NSString *const kCloudKitKey = @"ck";

@interface LWLiveAnnouncer ()
@property (nonatomic, strong) LWAudioSettingsPreferences *preferences;
@property (nonatomic, strong) LWPodcastFavorites *favorites;
@property (nonatomic, strong) id<LWNotificationRequesting> center;
@property (nonatomic, strong) LWLocalAnnouncer *announcer;
@end

@implementation LWLiveAnnouncer

- (instancetype)initWithCatalog:(LWChannelManager *)catalog
                    userManager:(LWUserManager *)users
                      favorites:(LWPodcastFavorites *)favorites
                       defaults:(NSUserDefaults *)defaults
                         center:(id<LWNotificationRequesting>)center
                         record:(LWStartRecord)record {
    self = [super init];
    if (!self) return nil;

    _preferences = [[LWAudioSettingsPreferences alloc] initWithDefaults:defaults preview:nil];
    _favorites = favorites;
    _center = center;
    _playTone = ^(LWAudioScope scope) { [LWLiveAnnouncer playChosenToneForScope:scope]; };

    let policy = [[LWLiveAnnouncementPolicy alloc] initWithPreferences:_preferences];
    policy.recordFollowedStart = ^BOOL(NSArray<NSString *> *registrations, LWChannelState state) {
        return record(registrations, [LWChannel stateStringForChannelState:state]);
    };

    _announcer = [[LWLocalAnnouncer alloc] initWithCatalog:catalog userManager:users favorites:favorites policy:policy center:center];

    @weakify(self);
    _announcer.deliver = ^(LWChannel *podcast, NSString *identifier, LWChannelState state, LWAudioAnnouncement mode) {
        @strongify(self);
        [self announcePodcast:podcast registration:identifier inState:state mode:mode];
    };

    return self;
}

// MARK: - Announcing

/**
 Shows the notification and plays its tone.

 @param podcast      Named as the grid shows it.
 @param registration The registration that went live, which is what a click on the notification plays.
 @param state        Preshow or live.
 @param mode         With the tone or without.
 */
- (void)announcePodcast:(LWChannel *)podcast registration:(NSString *)registration inState:(LWChannelState)state mode:(LWAudioAnnouncement)mode {
    let stateName = [LWChannel stateStringForChannelState:state];
    let content = UNMutableNotificationContent.new;
    // -localizedUserNotificationStringForKey: resolves at the moment the notification is shown, which is
    // what the keys in a push do as well.
    content.title = [NSString localizedUserNotificationStringForKey:[NSString stringWithFormat:kLiveTitleKeyFormat, stateName] arguments:nil];
    content.body = [NSString localizedUserNotificationStringForKey:[NSString stringWithFormat:kLiveMessageKeyFormat, stateName]
                                                         arguments:@[ podcast.podcastTitle ]];
    content.categoryIdentifier = kChannelStateCategory;

    // Shaped like the backend's own payload, nested key and all, because clicking a notification
    // reaches for the channel under that key and a flatter one is one it cannot find.
    content.userInfo = @{ kRemoteNotificationPayloadKey: @{ kUserInfoChannelIdKey: registration } };

    // Nothing is asked for, and the chosen tone is played beside the notification instead.
    content.sound = nil;

    // The same value iCloud uses for its push, so a push that follows replaces this entry in the
    // notification center rather than joining it.
    let identifier = [@[ podcast.leader.channelId, stateName ] componentsJoinedByString:@"."];
    let request = [UNNotificationRequest requestWithIdentifier:identifier content:content trigger:nil];

    [self.center addNotificationRequest:request withCompletionHandler:^(NSError *error) {
        if (error) {
            LWLogError(@"could not announce '%@': %@", identifier, error.localizedDescription);
        }
    }];

    if (mode == LWAudioAnnouncementWithSound) {
        self.playTone([podcast isFollowedInChannelIds:self.favorites.channelIDs] ? LWAudioScopeFollowed : LWAudioScopeOther);
    }
}

// Only where the system would sound a notification of its own. Playable's notification sound switched
// off in System Settings is a request for silence, and swapping one sound for another is not a way
// round it.
+ (void)playChosenToneForScope:(LWAudioScope)scope {
    [UNUserNotificationCenter.currentNotificationCenter getNotificationSettingsWithCompletionHandler:^(UNNotificationSettings *settings) {
        if (settings.soundSetting != UNNotificationSettingEnabled) {
            return;
        }

        dispatch_async(dispatch_get_main_queue(), ^{
            let macScope = (scope == LWAudioScopeFollowed ? LWLiveAnnouncementScopeFollowed : LWLiveAnnouncementScopeOther);
            [[LWNotificationSound selectedSoundForScope:macScope] play];
        });
    }];
}

// MARK: - Pushes

- (LWAudioAnnouncement)announcementForPush:(UNNotificationContent *)content {
    // The extension marks what it found in the history, and what the server does not confirm.
    if (content.interruptionLevel == UNNotificationInterruptionLevelPassive) {
        return LWAudioAnnouncementNone;
    }

    let payload = (NSDictionary<NSString *, id> *)content.userInfo[kRemoteNotificationPayloadKey];

    // The history already knows this start, because the extension has just added it.
    if (content.userInfo[LWSharedAnnouncementHistory.checkedKey]) {
        return [self.preferences modeForScope:LWAudioScopeFollowed];
    }

    var identifier = (NSString *)payload[kUserInfoChannelIdKey];
    var state = (NSString *)payload[kUserInfoChannelStateKey];
    if (!payload && content.userInfo[kCloudKitKey]) {
        // The extension did not run. The report still names the registration, and the title its state.
        let push = [CKNotification notificationFromRemoteNotificationDictionary:content.userInfo];
        let report = ([push isKindOfClass:CKQueryNotification.class] ? (CKQueryNotification *)push : nil);
        identifier = report.recordFields[LWBroadcastChannelKey];
        state = [report.titleLocalizationKey componentsSeparatedByString:@"_"].lastObject;
    }

    if (![identifier isKindOfClass:NSString.class] || ![state isKindOfClass:NSString.class]) {
        return [self.preferences modeForScope:LWAudioScopeFollowed];
    }

    return [self.announcer announcementForPushedState:state identifier:identifier];
}

@end
