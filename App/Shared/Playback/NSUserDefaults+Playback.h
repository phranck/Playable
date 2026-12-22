#import <Foundation/Foundation.h>

/**
 How an analyser draws its bands.

 From the floor, which is how a level meter is usually read, or from a line through the middle in both
 directions, which fills the height it has whether the sound is loud or quiet.
 */
typedef NS_ENUM(NSInteger, LWSpectrumStyle) {
    LWSpectrumStyleFromTheFloor = 0,
    LWSpectrumStyleFromTheMiddle = 1
};

/// Posted when the analyser is asked to draw its bands the other way, which is a click on it.
FOUNDATION_EXPORT NSString * _Nonnull const LWDidChangeSpectrumStyleNotification;

/// Posted when the analyser is switched on or off, so the player picks it up whilst it is playing.
FOUNDATION_EXPORT NSString * _Nonnull const LWDidChangeSpectrumSettingNotification;

typedef NS_ENUM(NSInteger, LWPlayerVolumeLevelPersistenceBehaviour) {
    LWPlayerVolumeLevelPersistenceBehaviourGlobal,
    LWPlayerVolumeLevelPersistenceBehaviourPerChannel                      // this default value
};

/// The initial local playback level for either persistence mode.
FOUNDATION_EXPORT const float kDefaultPlayerVolume;

/// Shared audio preferences. Each application uses its own defaults domain.
@interface NSUserDefaults (Playback)
/**
 Whether the player shows the spectrum of what is playing.

 A new installation does. Switching it off stops the analysis as well as the drawing, because nothing is
 measured whilst nobody is watching. Setting it posts LWDidChangeSpectrumSettingNotification.
 */
@property (nonatomic, assign) BOOL showsSpectrumAnalyzer;

/**
 The analyzer draws bars from the bottom by default (`LWSpectrumStyleFromTheFloor`).
 Clicking the analyzer switches between this style and `LWSpectrumStyleFromTheMiddle`.
 The choice persists across updates. Changing it posts `LWDidChangeSpectrumStyleNotification`.
 */
@property (nonatomic, assign) LWSpectrumStyle spectrumStyle;

@property (nonatomic, assign) LWPlayerVolumeLevelPersistenceBehaviour volumeLevelPersistenceBehaviour;

/**
 The one volume every channel plays at, which is what `volumeLevelPersistenceBehaviour` reaches for in
 its Global setting.
 */
@property (nonatomic, assign) float playerVolume;

/**
 Remembers `playerVolume` for one channel on its own, which is what the Per Podcast setting reaches for.

 @param playerVolume The level, between 0 and 1.
 @param channelId    The channel it belongs to.
 */
- (void)setPlayerVolume:(float)playerVolume forChannelId:(NSString *_Nonnull)channelId;

/**
 The level `channelId` was last played at.

 A channel that has never been played takes `kDefaultPlayerVolume`, and that is stored for it, so the
 answer does not change underneath a caller who asks twice.

 @param channelId The channel to look up.
 @return The level, between 0 and 1.
 */
- (float)playerVolumeForChannelId:(NSString *_Nonnull)channelId;

@end
