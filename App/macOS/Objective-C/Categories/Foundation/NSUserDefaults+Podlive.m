//
//  Created by Frank Gregor on 25.11.15.
//  Copyright © 2015 LAYERED. All rights reserved.
//

#import "NSUserDefaults+Podlive.h"

NSString *const LWPrefPlayerVolume                        = @"PlayerVolume";
NSString *const LWPrefVolumePersistanceBehaviour          = @"VolumePersistanceBehaviour";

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
static NSString *const kSpectrumAnalyzerKey                = @"ShowsSpectrumAnalyzer";
static NSString *const kPlayerTintModeKey                  = @"PlayerTintMode";
static NSString *const kSpectrumStyleKey                   = @"SpectrumStyle";

// Which version last had its say. An installation carrying an older one, or none at all, gets what the
// version below decides and then carries its number.
static NSString *const kDecidedInVersionKey                = @"DecidedInVersion";
static NSString *const kTintsPlayerDecorationsKey           = @"TintsPlayerDecorations";
static NSString *const kRememberAirPlaySpeakerVolumeKey      = @"RememberAirPlaySpeakerVolume";

const float kDefaultPlayerVolume = 0.75;

// One key per channel, all of them under the key the global volume already uses. A bare channel
// identifier would put an opaque key at the top level of the defaults beside PlayerVolume and
// ChannelFilterCriteria, where nothing says what it is or which code owns it.
static NSString *LWPlayerVolumeKeyForChannelId(NSString *channelId) {
    return [NSString stringWithFormat:@"%@.%@", LWPrefPlayerVolume, channelId];
}

@implementation NSUserDefaults (PodLive)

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
        return LWPlayerTintModeNone;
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

// The analyser is on unless somebody has said otherwise, so the absent entry has to read as YES rather
// than as the NO that -boolForKey: would give.
- (BOOL)showsSpectrumAnalyzer {
    if (![self objectForKey:kSpectrumAnalyzerKey]) {
        return YES;
    }

    return [self boolForKey:kSpectrumAnalyzerKey];
}

- (void)setShowsSpectrumAnalyzer:(BOOL)showsSpectrumAnalyzer {
    if (showsSpectrumAnalyzer == self.showsSpectrumAnalyzer) {
        return;
    }

    [self setBool:showsSpectrumAnalyzer forKey:kSpectrumAnalyzerKey];
    [self synchronize];

    [NSNotificationCenter.defaultCenter postNotificationName:LWDidChangeSpectrumSettingNotification object:nil];
}

// The floor is what an installation that has said nothing gets, which is what -integerForKey: answers
// for an absent entry anyway. Written out rather than left to that, because the two agreeing is a
// coincidence of how the cases are numbered and not something to rely on.
// Once per version, and only for what that version decides anew. Everything else somebody has set stays
// exactly as they set it.
- (void)applyWhatThisVersionDecides {
    NSString *version = NSBundle.mainBundle.infoDictionary[@"CFBundleShortVersionString"];
    if ([[self stringForKey:kDecidedInVersionKey] isEqualToString:version]) {
        return;
    }

    // The analyser stands on the floor again. The other way of drawing it is still there, one click on
    // the analyser away.
    self.spectrumStyle = LWSpectrumStyleFromTheFloor;

    [self setObject:version forKey:kDecidedInVersionKey];
    [self synchronize];
}

- (LWSpectrumStyle)spectrumStyle {
    if (![self objectForKey:kSpectrumStyleKey]) {
        return LWSpectrumStyleFromTheFloor;
    }

    return [self integerForKey:kSpectrumStyleKey];
}

- (void)setSpectrumStyle:(LWSpectrumStyle)spectrumStyle {
    if (spectrumStyle == self.spectrumStyle) {
        return;
    }

    [self setInteger:spectrumStyle forKey:kSpectrumStyleKey];
    [self synchronize];

    [NSNotificationCenter.defaultCenter postNotificationName:LWDidChangeSpectrumStyleNotification object:nil];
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

- (float)playerVolume {
    if (![self objectForKey:LWPrefPlayerVolume]) {
        self.playerVolume = kDefaultPlayerVolume;
    }
    return [self floatForKey:LWPrefPlayerVolume];
}

- (void)setPlayerVolume:(float)playerVolume {
    [self setFloat:playerVolume forKey:LWPrefPlayerVolume];
    [self synchronize];
}

- (LWPlayerVolumeLevelPersistenceBehaviour)volumeLevelPersistenceBehaviour {
    if (![self objectForKey:LWPrefVolumePersistanceBehaviour]) {
        self.volumeLevelPersistenceBehaviour = LWPlayerVolumeLevelPersistenceBehaviourPerChannel;
    }
    return [self integerForKey:LWPrefVolumePersistanceBehaviour];
}

- (void)setVolumeLevelPersistenceBehaviour:(LWPlayerVolumeLevelPersistenceBehaviour)volumeLevelPersistenceBehaviour {
    [self setInteger:volumeLevelPersistenceBehaviour forKey:LWPrefVolumePersistanceBehaviour];
    [self synchronize];
}

- (BOOL)remembersAirPlaySpeakerVolume {
    return [self boolForKey:kRememberAirPlaySpeakerVolumeKey];
}

- (void)setRemembersAirPlaySpeakerVolume:(BOOL)enabled {
    [self setBool:enabled forKey:kRememberAirPlaySpeakerVolumeKey];
}

- (void)setPlayerVolume:(float)playerVolume forChannelId:(NSString *)channelId {
    [self setFloat:playerVolume forKey:LWPlayerVolumeKeyForChannelId(channelId)];
    [self synchronize];
}

- (float)playerVolumeForChannelId:(NSString *)channelId {
    let volumeKey = LWPlayerVolumeKeyForChannelId(channelId);

    if (![self objectForKey:volumeKey]) {
        [self adoptVolumeStoredUnderChannelId:channelId];
    }

    if (![self objectForKey:volumeKey]) {
        [self setPlayerVolume:kDefaultPlayerVolume forChannelId:channelId];
    }

    return [self floatForKey:volumeKey];
}

// An installation that has played this channel before holds its volume under the bare channel
// identifier. That entry is moved the first time the channel is asked about again, so a level somebody
// set is not quietly replaced by the default.
//
// Only a number is taken, because the bare identifier is exactly the sort of key something else could
// own, and this is the one place that could delete it.
- (void)adoptVolumeStoredUnderChannelId:(NSString *)channelId {
    NSNumber *storedVolume = [self objectForKey:channelId];
    if (![storedVolume isKindOfClass:NSNumber.class]) {
        return;
    }

    [self setPlayerVolume:storedVolume.floatValue forChannelId:channelId];
    [self removeObjectForKey:channelId];
    [self synchronize];
}

@end
