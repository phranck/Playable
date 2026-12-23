//
//  Created by Frank Gregor on 25.11.15.
//  Copyright © 2015 LAYERED. All rights reserved.
//

#import "NSUserDefaults+Playback.h"

@interface NSUserDefaults (Playable)

@property (nonatomic, assign) LWChannelFilterCriteria channelFilterCriteria;

/**
 Whether the main window stood open when Playable last quit.

 Written at termination and read at the next launch, which is what puts the window back the way it was
 left. A fresh installation opens it, because a first launch with nothing on screen reads as an app that
 failed to start.
 */
@property (nonatomic, assign) BOOL mainWindowWasOpen;

/**
 The language Playable speaks, as a code such as `de`, or nil for whatever macOS is set to.

 Stored where macOS reads it, which is the app's own AppleLanguages, so it takes effect the next time
 Playable starts and needs nothing else to apply it.
 */
@property (nullable, nonatomic, copy) NSString *preferredLanguage;

/**
 Whether Playable shows itself in the Dock, in the menu bar, or in both.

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


@end
