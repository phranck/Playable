#import "NSUserDefaults+Playback.h"
#import "Macros.h"

NSString *const LWDidChangeSpectrumSettingNotification = @"LWDidChangeSpectrumSettingNotification";
NSString *const LWDidChangeSpectrumStyleNotification = @"LWDidChangeSpectrumStyleNotification";
NSString *const LWPrefPlayerVolume                        = @"PlayerVolume";
NSString *const LWPrefVolumePersistanceBehaviour          = @"VolumePersistanceBehaviour";

static NSString *const kSpectrumAnalyzerKey                = @"ShowsSpectrumAnalyzer";
static NSString *const kSpectrumStyleKey                   = @"SpectrumStyle";
const float kDefaultPlayerVolume = 0.75;

// One key per channel, all of them under the key the global volume already uses. A bare channel
// identifier would put an opaque key at the top level of the defaults beside PlayerVolume and
// ChannelFilterCriteria, where nothing says what it is or which code owns it.
static NSString *LWPlayerVolumeKeyForChannelId(NSString *channelId) {
    return [NSString stringWithFormat:@"%@.%@", LWPrefPlayerVolume, channelId];
}

@implementation NSUserDefaults (Playback)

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

// Keep the fallback independent of the numeric values in `LWSpectrumStyle`.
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

- (void)setPlayerVolume:(float)playerVolume forChannelId:(NSString *)channelId {
    [self setFloat:playerVolume forKey:LWPlayerVolumeKeyForChannelId(channelId)];
    [self synchronize];
}

- (float)playerVolumeForChannelId:(NSString *)channelId {
    let volumeKey = LWPlayerVolumeKeyForChannelId(channelId);

#if TARGET_OS_OSX
    if (![self objectForKey:volumeKey]) {
        [self adoptVolumeStoredUnderChannelId:channelId];
    }
#endif

    if (![self objectForKey:volumeKey]) {
        [self setPlayerVolume:kDefaultPlayerVolume forChannelId:channelId];
    }

    return [self floatForKey:volumeKey];
}

#if TARGET_OS_OSX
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
#endif

@end
