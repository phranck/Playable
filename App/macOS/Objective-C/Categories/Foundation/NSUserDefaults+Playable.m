//
//  Created by Frank Gregor on 25.11.15.
//  Copyright © 2015 LAYERED. All rights reserved.
//

#import "NSUserDefaults+Playable.h"
#import "LWAudioSettingsPreferences.h"

NSString *const LWPrefChannelFilterCriteria               = @"ChannelFilterCriteria";
static NSString *const kNotificationSoundKey               = @"NotificationSound";
static NSString *const kOtherNotificationSoundKey          = @"OtherNotificationSound";
static NSString *const kFollowedLiveAnnouncementKey        = @"FollowedLiveAnnouncement";
static NSString *const kOtherLiveAnnouncementKey           = @"OtherLiveAnnouncement";
static NSString *const kDesaturationKey                    = @"DesaturateWhenWindowIsInactive";
static NSString *const kApplicationPresenceKey             = @"ApplicationPresence";

// The key macOS itself reads a preferred language from. Written into the app's own defaults it applies
// to this application alone, which is what the setting offers.
static NSString *const kAppleLanguagesKey                  = @"AppleLanguages";
static NSString *const kMainWindowWasOpenKey               = @"MainWindowWasOpen";
static NSString *const kPlayerTintModeKey                  = @"PlayerTintMode";

static NSString *const kTintsPlayerDecorationsKey           = @"TintsPlayerDecorations";
static NSString *const kRememberAirPlaySpeakerVolumeKey      = @"RememberAirPlaySpeakerVolume";

@implementation NSUserDefaults (Playable)

- (LWChannelFilterCriteria)channelFilterCriteria {
    if (![self objectForKey:LWPrefChannelFilterCriteria]) {
        self.channelFilterCriteria = LWChannelFilterCriteriaAvailable;
    }
    return [self integerForKey:LWPrefChannelFilterCriteria];
}

- (void)setChannelFilterCriteria:(LWChannelFilterCriteria)channelFilterCriteria {
    [self setInteger:channelFilterCriteria forKey:LWPrefChannelFilterCriteria];
    [self synchronize];
}

// A list rather than one code, because that is the shape macOS reads. Following the system means having
// no entry at all rather than an entry naming the system's language, which would freeze whatever it
// happens to be today.
- (NSString *)preferredLanguage {
    NSArray *languages = [self objectForKey:kAppleLanguagesKey];
    if (![languages isKindOfClass:NSArray.class]) {
        return nil;
    }

    NSString *first = languages.firstObject;

    return ([first isKindOfClass:NSString.class] ? first : nil);
}

- (void)setPreferredLanguage:(NSString *)preferredLanguage {
    if (preferredLanguage.length == 0) {
        [self removeObjectForKey:kAppleLanguagesKey];
    }
    else {
        [self setObject:@[ preferredLanguage ] forKey:kAppleLanguagesKey];
    }

    [self synchronize];
}

// An installation that has never quit yet opens the window, so the absent entry has to read as YES
// rather than as the NO that -boolForKey: would give.
- (BOOL)mainWindowWasOpen {
    if (![self objectForKey:kMainWindowWasOpenKey]) {
        return YES;
    }

    return [self boolForKey:kMainWindowWasOpenKey];
}

- (void)setMainWindowWasOpen:(BOOL)mainWindowWasOpen {
    [self setBool:mainWindowWasOpen forKey:kMainWindowWasOpenKey];
    [self synchronize];
}

// An installation that has said nothing is in both places, which is what Podlive has always done, so
// the absent entry reads as that rather than as the Dock alone that -integerForKey: would give.
- (LWApplicationPresence)applicationPresence {
    if (![self objectForKey:kApplicationPresenceKey]) {
        return LWApplicationPresenceBoth;
    }

    return [self integerForKey:kApplicationPresenceKey];
}

- (void)setApplicationPresence:(LWApplicationPresence)applicationPresence {
    if (applicationPresence == self.applicationPresence) {
        return;
    }

    [self setInteger:applicationPresence forKey:kApplicationPresenceKey];
    [self synchronize];

    [NSNotificationCenter.defaultCenter postNotificationName:LWDidChangeApplicationPresenceNotification object:nil];
}

// The covers keep their colour whilst the window is in the background, because that is what a list of
// artwork is for and a greyed-out window says nothing a title bar does not already say.
- (BOOL)desaturatesWhenWindowIsInactive {
    return [self boolForKey:kDesaturationKey];
}

- (void)setDesaturatesWhenWindowIsInactive:(BOOL)desaturates {
    if (desaturates == self.desaturatesWhenWindowIsInactive) {
        return;
    }

    [self setBool:desaturates forKey:kDesaturationKey];
    [self synchronize];

    [NSNotificationCenter.defaultCenter postNotificationName:LWDidChangeDesaturationSettingNotification object:nil];
}

// The player carries no tint of its own until somebody asks for one, which is what -integerForKey:
// answers for an absent entry anyway. Written out rather than left to that, because the two agreeing is
// a coincidence of how the cases are numbered and not something to rely on.
- (LWPlayerTintMode)playerTintMode {
    if (![self objectForKey:kPlayerTintModeKey]) {
        return LWPlayerTintModeDynamic;
    }

    return [self integerForKey:kPlayerTintModeKey];
}

- (void)setPlayerTintMode:(LWPlayerTintMode)playerTintMode {
    if (playerTintMode == self.playerTintMode) {
        return;
    }

    [self setInteger:playerTintMode forKey:kPlayerTintModeKey];
    [self synchronize];

    [NSNotificationCenter.defaultCenter postNotificationName:LWDidChangePlayerTintSettingNotification object:nil];
}

- (BOOL)tintsPlayerDecorations {
    return [self boolForKey:kTintsPlayerDecorationsKey];
}

- (void)setTintsPlayerDecorations:(BOOL)tintsPlayerDecorations {
    if (tintsPlayerDecorations == self.tintsPlayerDecorations) {
        return;
    }

    [self setBool:tintsPlayerDecorations forKey:kTintsPlayerDecorationsKey];
    [self synchronize];

    [NSNotificationCenter.defaultCenter postNotificationName:LWDidChangePlayerTintSettingNotification object:nil];
}

// The key is the one the single setting used, so a choice made before there were two stays where it
// was: on the podcasts somebody follows, which is what that setting was about.
- (NSString *)followedNotificationSoundFileName {
    return [self stringForKey:kNotificationSoundKey];
}

- (void)setFollowedNotificationSoundFileName:(NSString *)fileName {
    [self setObject:fileName forKey:kNotificationSoundKey];
    [self synchronize];
}

- (NSString *)otherNotificationSoundFileName {
    return [self stringForKey:kOtherNotificationSoundKey];
}

- (void)setOtherNotificationSoundFileName:(NSString *)fileName {
    [self setObject:fileName forKey:kOtherNotificationSoundKey];
    [self synchronize];
}

// With a sound, which is what Podlive did before this was a setting.
- (LWLiveAnnouncement)followedLiveAnnouncement {
    if (![self objectForKey:kFollowedLiveAnnouncementKey]) {
        return LWLiveAnnouncementWithSound;
    }

    // Nothing at all is not on offer here, so a stored value that says so is read as the quiet one.
    let stored = (LWLiveAnnouncement)[self integerForKey:kFollowedLiveAnnouncementKey];

    return (stored == LWLiveAnnouncementNone ? LWLiveAnnouncementSilent : stored);
}

- (void)setFollowedLiveAnnouncement:(LWLiveAnnouncement)announcement {
    [self setInteger:announcement forKey:kFollowedLiveAnnouncementKey];
    [self synchronize];

    // The notification extension has a copy of this choice.
    [NSNotificationCenter.defaultCenter postNotificationName:LWAudioAnnouncementModeDidChangeNotification object:self];
}

// Quietly, because a podcast nobody follows going live is worth knowing about and not worth being
// interrupted by. The banner is there to be seen whenever the screen is next looked at.
- (LWLiveAnnouncement)otherLiveAnnouncement {
    if (![self objectForKey:kOtherLiveAnnouncementKey]) {
        return LWLiveAnnouncementSilent;
    }

    return (LWLiveAnnouncement)[self integerForKey:kOtherLiveAnnouncementKey];
}

- (void)setOtherLiveAnnouncement:(LWLiveAnnouncement)announcement {
    [self setInteger:announcement forKey:kOtherLiveAnnouncementKey];
    [self synchronize];
}

- (BOOL)remembersAirPlaySpeakerVolume {
    return [self boolForKey:kRememberAirPlaySpeakerVolumeKey];
}

- (void)setRemembersAirPlaySpeakerVolume:(BOOL)enabled {
    [self setBool:enabled forKey:kRememberAirPlaySpeakerVolumeKey];
}

@end
