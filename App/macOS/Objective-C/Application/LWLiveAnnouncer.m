//
//  Created by Frank Gregor on 21.09.26.
//  Copyright © 2026 LAYERED. All rights reserved.
//

@import UserNotifications;

#import "LWLiveAnnouncer.h"
#import "LWChannelManager.h"
#import "LWNotificationCoordinator.h"
#import "LWChannel.h"
#import "LWChannel+Convenience.h"
#import "LWNotificationSound.h"
#import "NSUserDefaults+Playable.h"
#import "PFUser+Playable.h"

// The same keys the backend names in its own push, so the two notifications read identically.
static NSString *const kLiveTitleKeyFormat   = @"channel_state_title_%@";
static NSString *const kLiveMessageKeyFormat = @"channel_state_message_%@";

// What the backend puts in its category, so a notification made here is handled the same way when it
// is clicked.
static NSString *const kChannelStateCategory = @"CHANNEL_STATE_UPDATED";

@interface LWLiveAnnouncer ()
@property (nonatomic, assign) BOOL listening;

/**
 The state each registration was last reported in.

 Two things report the same change, a silent push and a LiveQuery update, and this is what keeps them
 from saying it twice: the second one finds the state already recorded and stops.

 A channel that is already live when the app starts is never in here and never announced, because
 neither route reports a state that has not changed. What arrives is a change, and a change is what
 this is about.
 */
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSNumber *> *seenStates;
@end

@implementation LWLiveAnnouncer

+ (LWLiveAnnouncer *)sharedAnnouncer {
    static LWLiveAnnouncer *announcer = nil;
    static dispatch_once_t onceToken;

    dispatch_once(&onceToken, ^{
        announcer = [[LWLiveAnnouncer alloc] initPrivate];
    });

    return announcer;
}

- (instancetype)initPrivate {
    self = [super init];
    if (!self) return nil;

    _seenStates = NSMutableDictionary.new;

    return self;
}

- (void)dealloc {
    [self stopListening];
}

// MARK: - Listening

- (void)startListening {
    if (self.listening) return;

    self.listening = YES;

    [NSNotificationCenter.defaultCenter addObserver:self
                                           selector:@selector(handleChannelStateUpdated:)
                                               name:LWPushNotificationChannelStateUpdated
                                             object:nil];
}

- (void)stopListening {
    if (!self.listening) return;

    self.listening = NO;

    [NSNotificationCenter.defaultCenter removeObserver:self name:LWPushNotificationChannelStateUpdated object:nil];
}

// MARK: - Deciding

- (void)handleChannelStateUpdated:(NSNotification *)notification {
    let channelId = (NSString *)notification.userInfo[kUserInfoChannelIdKey];
    if (![channelId isKindOfClass:NSString.class]) {
        return;
    }

    let state = [self stateFromNotification:notification];

    if (state == LWChannelStateUndefined) {
        return;
    }

    if (![self shouldAnnounceChannelId:channelId inState:state]) {
        return;
    }

    // The decision is made. What is left is the name for the text, and that may take a fetch where
    // the list has not been loaded yet, which is why it comes after rather than before.
    @weakify(self);
    [LWChannelManager.sharedManager loadChannelWithId:channelId completion:^(LWChannel *channel) {
        @strongify(self);
        if (!channel) {
            return;
        }

        [self announceChannel:channel inState:state];
    }];
}

/**
 The state this notification is about, which is not the state the channel is in.

 The channel is not given the new state until the list has been fetched again, and both routes post
 before that, so reading the channel here answers where it stood before the thing being reported.
 Both carry the state with them instead, under one key.
 */
- (LWChannelState)stateFromNotification:(NSNotification *)notification {
    let stateString = (NSString *)notification.userInfo[kUserInfoChannelStateKey];
    if (![stateString isKindOfClass:NSString.class]) {
        return LWChannelStateUndefined;
    }

    return [LWChannel channelStateForStateString:stateString];
}

/// Everything that can be decided without asking the network.
- (BOOL)shouldAnnounceChannelId:(NSString *)channelId inState:(LWChannelState)state {
    let previouslySeen = self.seenStates[channelId];
    self.seenStates[channelId] = @(state);

    // Already said, or said by the other route a moment ago.
    if (previouslySeen && previouslySeen.integerValue == state) {
        return NO;
    }

    if (![self isGoingLiveState:state]) {
        return NO;
    }

    // Another registration of the same podcast has already reported this broadcast.
    let podcast = [LWChannelManager.sharedManager podcastWithId:channelId];
    for (LWChannel *member in podcast.members) {
        if ([member.channelId isEqualToString:channelId]) {
            continue;
        }

        let seen = self.seenStates[member.channelId];
        let memberState = (seen ? (LWChannelState)seen.integerValue : member.state);
        if (memberState == state || memberState == LWChannelStateLive) {
            return NO;
        }
    }

    // The backend announces the registration that is stored, and saying it again here would show it twice.
    // It sends nothing for the other registrations of the same podcast.
    let registration = [podcast memberWithId:channelId];
    if (registration && [PFUser.currentUser isSubscribedToChannel:registration]) {
        return NO;
    }

    return YES;
}

- (BOOL)isGoingLiveState:(LWChannelState)state {
    return (state == LWChannelStateLive || state == LWChannelStatePreshow);
}

// MARK: - Announcing

/**
 Shows the notification and plays its sound, as far as the settings ask for either.

 @param registration The registration that went live, which is what a click on the notification plays.
 @param state        Preshow or live.
 */
- (void)announceChannel:(LWChannel *)registration inState:(LWChannelState)state {
    // Named as the grid shows it, and followed where any of its registrations is.
    let channel = [LWChannelManager.sharedManager podcastWithId:registration.channelId] ?: registration;
    let scope = ([PFUser.currentUser isSubscribedToChannel:channel] ? LWLiveAnnouncementScopeFollowed : LWLiveAnnouncementScopeOther);
    let defaults = NSUserDefaults.standardUserDefaults;
    let announcement = (scope == LWLiveAnnouncementScopeFollowed ? defaults.followedLiveAnnouncement : defaults.otherLiveAnnouncement);
    if (announcement == LWLiveAnnouncementNone) {
        return;
    }

    let content = UNMutableNotificationContent.new;
    content.title = [self titleForState:state];
    content.body = [self messageForChannel:channel inState:state];
    content.categoryIdentifier = kChannelStateCategory;

    // Shaped like the backend's own payload, nested key and all, because clicking a notification
    // reaches for the channel under that key and a flatter one is one it cannot find.
    content.userInfo = @{ kRemoteNotificationPayloadKey: @{ kUserInfoChannelIdKey: registration.channelId } };

    // Nothing is asked for, and the chosen sound is played beside the notification instead, because
    // which sound a notification names is what macOS decides for itself. Issue #16 holds those
    // measurements.
    content.sound = nil;

    // The channel and its state, so the same podcast going live twice replaces its own notification
    // rather than stacking up.
    let identifier = [NSString stringWithFormat:@"live-%@-%ld", channel.channelId, (long)state];
    let request = [UNNotificationRequest requestWithIdentifier:identifier content:content trigger:nil];

    [UNUserNotificationCenter.currentNotificationCenter addNotificationRequest:request withCompletionHandler:^(NSError *error) {
        if (error) {
            LWLogError(@"could not announce '%@': %@", channel.name, error.localizedDescription);
        }
    }];

    if (announcement == LWLiveAnnouncementWithSound) {
        [self playSoundForScope:scope];
    }
}

// Only where the system would sound a notification of its own. Playable's notification sound switched
// off in System Settings is a request for silence, and swapping one sound for another is not a way
// round it.
- (void)playSoundForScope:(LWLiveAnnouncementScope)scope {
    [UNUserNotificationCenter.currentNotificationCenter getNotificationSettingsWithCompletionHandler:^(UNNotificationSettings *settings) {
        if (settings.soundSetting != UNNotificationSettingEnabled) {
            return;
        }

        dispatch_async(dispatch_get_main_queue(), ^{
            [[LWNotificationSound selectedSoundForScope:scope] play];
        });
    }];
}

// MARK: - The words

- (NSString *)titleForState:(LWChannelState)state {
    return [self localizedStringForKeyFormat:kLiveTitleKeyFormat state:state arguments:@[]];
}

- (NSString *)messageForChannel:(LWChannel *)channel inState:(LWChannelState)state {
    return [self localizedStringForKeyFormat:kLiveMessageKeyFormat state:state arguments:@[ channel.name ?: @"" ]];
}

// -localizedUserNotificationStringForKey: resolves at the moment the notification is shown, in
// whatever language the system is in then, which is what the backend's title-loc-key does as well.
- (NSString *)localizedStringForKeyFormat:(NSString *)keyFormat state:(LWChannelState)state arguments:(NSArray *)arguments {
    let key = [NSString stringWithFormat:keyFormat, [LWChannel stateStringForChannelState:state]];

    return [NSString localizedUserNotificationStringForKey:key arguments:arguments];
}


@end
