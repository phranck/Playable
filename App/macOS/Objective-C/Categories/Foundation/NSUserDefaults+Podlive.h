//
//  Created by Frank Gregor on 25.11.15.
//  Copyright © 2015 LAYERED. All rights reserved.
//

@interface NSUserDefaults (Podlive)

@property (nonatomic, assign) LWChannelFilterCriteria channelFilterCriteria;

/**
 Whether the main window stood open when Podlive last quit.

 Written at termination and read at the next launch, which is what puts the window back the way it was
 left. A fresh installation opens it, because a first launch with nothing on screen reads as an app that
 failed to start.
 */
@property (nonatomic, assign) BOOL mainWindowWasOpen;

/**
 The language Podlive speaks, as a code such as `de`, or nil for whatever macOS is set to.

 Stored where macOS reads it, which is the app's own AppleLanguages, so it takes effect the next time
 Podlive starts and needs nothing else to apply it.
 */
@property (nullable, nonatomic, copy) NSString *preferredLanguage;

/**
 Whether Podlive shows itself in the Dock, in the menu bar, or in both.

 A new installation is in both. Setting it posts LWDidChangeApplicationPresenceNotification, which the
 application delegate answers by moving the Dock icon and the menu bar item to match.
 */
@property (nonatomic, assign) LWApplicationPresence applicationPresence;

/**
 Whether the podcast covers, their badges and the detail view lose their colour whilst the window is not
 the active one.

 A new installation does not, so the artwork stays as it is whichever window is in front. Setting it
 posts LWDidChangeDesaturationSettingNotification.
 */
@property (nonatomic, assign) BOOL desaturatesWhenWindowIsInactive;

/**
 Where the player takes its colour from.

 A new installation takes none, so the player is drawn in the appearance the rest of the app is in.
 Setting it posts LWDidChangePlayerTintSettingNotification.
 */
@property (nonatomic, assign) LWPlayerTintMode playerTintMode;

/**
 Whether what the player draws on itself takes the colour too.

 The labels, the symbols, the buttons and the analyser are otherwise drawn in black or white, whichever
 reads on the colour behind them. Switched on, they take that colour instead, lifted to a brightness
 that stands on it. A new installation leaves them as they were. Setting it posts
 LWDidChangePlayerTintSettingNotification, because it changes the same thing.
 */
@property (nonatomic, assign) BOOL tintsPlayerDecorations;

/**
 Whether the player shows the spectrum of what is playing.

 A new installation does. Switching it off stops the analysis as well as the drawing, because nothing is
 measured whilst nobody is watching. Setting it posts LWDidChangeSpectrumSettingNotification.
 */
@property (nonatomic, assign) BOOL showsSpectrumAnalyzer;

/**
 How the analyser draws its bands.

 A new installation draws them standing on the floor of the row. Clicking the analyser in the player
 changes it, and setting it posts LWDidChangeSpectrumStyleNotification.
 */
@property (nonatomic, assign) LWSpectrumStyle spectrumStyle;

/**
 Puts back what a new version of Podlive decides afresh, once per version.

 Called at launch before anything is drawn. At the moment that is the analyser, which starts on the
 floor again whatever it was set to before, because that is the shape the app now ships with.
 */
- (void)applyWhatThisVersionDecides;

@property (nonatomic, assign) LWPlayerVolumeLevelPersistenceBehaviour volumeLevelPersistenceBehaviour;

/// Whether AirPlay speaker volumes are restored by stable receiver ID on reconnect.
@property (nonatomic, assign) BOOL remembersAirPlaySpeakerVolume;

/**
 How much is said when a podcast somebody follows goes live.

 Never `LWLiveAnnouncementNone`: that notification comes from the backend and the system shows it
 before the app is asked. Defaults to `LWLiveAnnouncementWithSound`, which is what Podlive has always
 done.
 */
@property (nonatomic, assign) LWLiveAnnouncement followedLiveAnnouncement;

/**
 How much is said when any other podcast goes live.

 Defaults to `LWLiveAnnouncementSilent`, so the banner appears without a sound. A podcast nobody
 follows going live is worth seeing on the next glance at the screen and not worth an interruption.
 */
@property (nonatomic, assign) LWLiveAnnouncement otherLiveAnnouncement;

/**
 The file that sounds for a podcast somebody follows, without its extension, as `LWNotificationSound`
 names it.

 Stored by file name rather than by position, so the list of sounds can be reordered without changing
 what anybody chose. Nil until something has been chosen, which leaves the default sound in force.
 */
@property (nonatomic, copy, nullable) NSString *followedNotificationSoundFileName;

/// The same, for every other podcast.
@property (nonatomic, copy, nullable) NSString *otherNotificationSoundFileName;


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

FOUNDATION_EXPORT const float kDefaultPlayerVolume;
