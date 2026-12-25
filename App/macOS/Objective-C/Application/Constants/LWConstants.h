//
//  Created by Frank Gregor on 21/02/2017.
//  Copyright © 2017 LAYERED. All rights reserved.
//

/**
 Where Playable shows itself on the Mac.

 The Dock and the menu bar are two separate places to be reached from, and an installation that has
 said nothing is in both.
 */
typedef NS_ENUM(NSInteger, LWApplicationPresence) {
    LWApplicationPresenceDock = 0,
    LWApplicationPresenceMenuBar = 1,
    LWApplicationPresenceBoth = 2
};

/**
 Where the player takes its colour from.

 None leaves the bar the way it has always looked. Dynamic reads it off the cover of whatever is
 playing, and System takes the accent colour set in System Settings.
 */
typedef NS_ENUM(NSInteger, LWPlayerTintMode) {
    LWPlayerTintModeNone = 0,
    LWPlayerTintModeDynamic = 1,
    LWPlayerTintModeSystem = 2
};

/// Posted when Playable is asked to show itself somewhere else, which the application delegate answers.
FOUNDATION_EXPORT NSString *const LWDidChangeApplicationPresenceNotification;

/// Posted when the greyscale setting changes, so every view that follows the window's state re-reads it.
FOUNDATION_EXPORT NSString *const LWDidChangeDesaturationSettingNotification;

#import "NSUserDefaults+Playback.h"

/// Posted when the player is told to take its colour from somewhere else.
FOUNDATION_EXPORT NSString *const LWDidChangePlayerTintSettingNotification;

/// The page in System Settings that lets Playable use the local network, which AirPlay needs.
FOUNDATION_EXPORT NSString *const LWLocalNetworkSettingsAddress;

/// The mark beside the number of listeners.
FOUNDATION_EXPORT NSString *const kLWListenersSymbolName;

/**
 A scale about the middle of something this size.

 Scaling a layer-backed view is done in the transform rather than by moving the layer's anchor, which
 AppKit positions the layer by and would shift the view by half its size.

 @param size  How big the thing is.
 @param scale What to multiply it by.
 @return The transform, ready to be put on a layer.
 */
FOUNDATION_EXPORT CATransform3D LWScaleAboutCentre(NSSize size, CGFloat scale);

#import "LWCatalogNotifications.h"

// Player
// All five carry a nil object. The channel they are about sits in the userInfo dictionary under
// kUserInfoPlayingChannelKey, and a channel change additionally carries the one it replaced under
// kUserInfoReplacedChannelKey.
FOUNDATION_EXPORT NSString *const LWPlayerDidStartPlayingNotification;
FOUNDATION_EXPORT NSString *const LWPlayerDidChangedChannelNotification;
FOUNDATION_EXPORT NSString *const LWPlayerDidPausePlayingNotification;
FOUNDATION_EXPORT NSString *const LWPlayerDidStopPlayingNotification;
FOUNDATION_EXPORT NSString *const LWPlayerDidResumePlayingNotification;

// Posted when a channel cannot be played at all, with the channel under kUserInfoPlayingChannelKey.
FOUNDATION_EXPORT NSString *const LWPlayerErrorPlayingNotification;

// Posted whenever the audio moves between this Mac and an AirPlay speaker, carrying a nil object and
// no userInfo. The player is asked for the destination, because a speaker that ends the session moves
// the audio without anybody having chosen that.
FOUNDATION_EXPORT NSString *const LWPlayerDidChangeAirPlayDestinationNotification;

/**
 Which podcasts an announcement setting is about.

 The two are set separately, because somebody following four podcasts and watching a hundred wants
 different things from each.
 */
typedef NS_ENUM(NSInteger, LWLiveAnnouncementScope) {
    /// The podcasts somebody follows. Their notification comes from the backend.
    LWLiveAnnouncementScopeFollowed,

    /// Everything else. Their notification is made by the app, off the silent push.
    LWLiveAnnouncementScopeOther
};

/// How much is said when a podcast goes live.
typedef NS_ENUM(NSInteger, LWLiveAnnouncement) {
    /**
     Nothing at all.

     Only a scope of LWLiveAnnouncementScopeOther can be set to this, because the notification for a
     podcast somebody follows is sent by the backend and shown by the system before the app is asked.
     Somebody who wants to hear nothing about one of those unfollows it.
     */
    LWLiveAnnouncementNone,

    /// The notification, and no sound with it.
    LWLiveAnnouncementSilent,

    /// The notification, and the sound chosen for that scope.
    LWLiveAnnouncementWithSound
};

// userInfo Dictionary Keys
FOUNDATION_EXPORT NSString *const kUserInfoPlayingChannelKey;
FOUNDATION_EXPORT NSString *const kUserInfoReplacedChannelKey;
