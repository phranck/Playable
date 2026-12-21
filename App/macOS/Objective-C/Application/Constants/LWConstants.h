//
//  Created by Frank Gregor on 21/02/2017.
//  Copyright © 2017 LAYERED. All rights reserved.
//

// How many podcasts may stand in a row at the very most. The window's greatest width follows from this
// and from the grid's own measurements, so widening the app is a matter of this one number.
#define MAX_WINDOW_WIDTH_IN_GRIDITEMS 8

/**
 Where Podlive shows itself on the Mac.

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

/// Posted when the interface shape changes, so anything drawing itself in it redraws.

/// Posted when Podlive is asked to show itself somewhere else, which the application delegate answers.
FOUNDATION_EXPORT NSString *const LWDidChangeApplicationPresenceNotification;

/// Posted when the greyscale setting changes, so every view that follows the window's state re-reads it.
FOUNDATION_EXPORT NSString *const LWDidChangeDesaturationSettingNotification;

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
FOUNDATION_EXPORT NSString *const LWDidChangeSpectrumStyleNotification;

/// Posted when the analyser is switched on or off, so the player picks it up whilst it is playing.
FOUNDATION_EXPORT NSString *const LWDidChangeSpectrumSettingNotification;

/// Posted when the player is told to take its colour from somewhere else.
FOUNDATION_EXPORT NSString *const LWDidChangePlayerTintSettingNotification;

@interface LWConstants : NSObject
@end



// Autolayout
FOUNDATION_EXPORT const CGFloat kOuterEdgeMargin;
FOUNDATION_EXPORT const CGFloat kInnerEdgeMargin;
FOUNDATION_EXPORT const CGFloat kInnerEdgeDoubleMargin;

// What the grid keeps between its items and the window's edge, the same on every side.
FOUNDATION_EXPORT const CGFloat kLWGridEdgePadding;

// The rounding for anything that is not up against the window's edge, such as the cover art inside
// the detail panel. What sits against the edge takes LWGridItemCornerRadius below instead.
FOUNDATION_EXPORT const CGFloat kLWCornerRadius;

/**
 The corner radius the system has given `window`, in points.

 AppKit answers this only from macOS 27, through -effectiveCornerRadii. There is nothing to ask on the
 versions before it, so each of those carries a figure measured on it instead.

 @param window The window to ask, which may be nil before a view has one.
 @return The radius in points.
 */
FOUNDATION_EXPORT CGFloat LWWindowCornerRadius(NSWindow *window);

/**
 The rounding a grid item takes, which is the window's own corner less the distance the grid keeps
 from it. That is what holds the gap between the two curves the same the whole way round.

 @param window The window the item is in, which may be nil before it has one.
 @return The radius in points, never below zero.
 */
FOUNDATION_EXPORT CGFloat LWGridItemCornerRadius(NSWindow *window);

// The size every SF Symbol in a toolbar is drawn at, in the main window and in Preferences alike.
FOUNDATION_EXPORT const CGFloat kLWToolbarSymbolPointSize;

// Everything in the title bar stands this tall: the filter, the search button and the avatar. One
// height is what makes the bar read as a row of controls rather than as three things beside each other.
FOUNDATION_EXPORT const CGFloat kLWToolbarItemHeight;

// How tall the mark inside those controls is drawn, the mark rather than the picture around it. Asked
// for as a height rather than a point size, because two symbols at one point size come out different
// sizes on screen.
FOUNDATION_EXPORT const CGFloat kLWToolbarSymbolInkHeight;

// How thick the rim round the follow button in the overlay is.
FOUNDATION_EXPORT const CGFloat kLWGridItemBadgeOutlineWidth;

// The ring around a badge on a cover, in the colour of the surface the covers lie on, which is what
// makes the badge read as the cover being cut away rather than as something laid on it.
FOUNDATION_EXPORT const CGFloat kLWGridItemBadgeRingWidth;

// How far a badge stands outside the cover on the two edges it sits on. Its middle goes on the
// corner and it is then brought back in by its radius less one and a half ring widths, which leaves
// this much over the artwork whatever size the badge is.
FOUNDATION_EXPORT const CGFloat kLWGridItemBadgeOverhang;

// What stands between the two badges on the cover's top right, so they read as two marks rather than
// as one shape with a notch in it.
FOUNDATION_EXPORT const CGFloat kLWGridItemBadgeGap;

// How tall every badge on a cover stands, whether it holds a symbol or a word. One figure, so the ends
// of a capsule are the circle of a symbol badge and neither is a nuance off the other. The word and
// the glyph both sit inside it rather than deciding it, so neither can push it about.
FOUNDATION_EXPORT const CGFloat kLWBadgeShapeHeight;

// The glyph on a symbol badge, small enough to leave the coloured shape visible around it.
FOUNDATION_EXPORT const CGFloat kLWBadgeSymbolPointSize;

// The marks for what a podcast is doing, named once because the player and the menu both draw them
// and one of them drawn differently would read as two different things.
FOUNDATION_EXPORT NSString *const kLWListenersSymbolName;
FOUNDATION_EXPORT NSString *const kLWPlayingTimeSymbolName;

// The buttons in the overlay: how wide each mark is, and the glyph on the one that carries a glyph.
// One figure for both, because the follow button and the share button stand at the same height and
// a difference between them would read as a mistake rather than as a distinction.
//
// The follow mark is the same mark as the badge on the corner at a larger size, so the two read as
// one thing.
FOUNDATION_EXPORT const CGFloat kLWOverlayButtonDiameter;
FOUNDATION_EXPORT const CGFloat kLWOverlayButtonGlyphPointSize;

// What the button measures around that mark. The mark is what somebody sees and this is what they
// can hit, so the difference is the room a small target needs to stay comfortable.
FOUNDATION_EXPORT const CGFloat kLWOverlayButtonHitSlack;

// The word on the state badge, which has to stay legible on artwork whilst leaving the cover readable.
FOUNDATION_EXPORT const CGFloat kLWStateBadgeFontSize;

// What stands either side of that word inside the coloured capsule. Nothing says how much stands above
// and below it: the capsule is as tall as the mark beside it, and the word sits in the middle of that.
FOUNDATION_EXPORT const CGFloat kLWStateBadgePaddingHorizontal;

// The shadow under a cover: how far it is blurred, and how far below the cover it falls. Subtle enough
// to lift the artwork off the window without reading as a drop shadow of its own.
FOUNDATION_EXPORT const CGFloat kLWCoverShadowRadius;
FOUNDATION_EXPORT const CGFloat kLWCoverShadowDrop;
FOUNDATION_EXPORT const CGFloat kLWCoverShadowOpacity;

/**
 How far the grid is clipped from the window's edge, which is less than the distance the covers keep.

 Two things reach past a cover: the badge on its corner and the shadow under it. The clip answers to
 whichever reaches further, because the covers stand where kLWGridEdgePadding puts them and whatever
 leans out from the last column would otherwise be sliced down its right side.
 */
FOUNDATION_EXPORT const CGFloat kLWGridClipInset;

/**
 The rounding the grid's clip takes, which is the window's own corner less the distance that clip
 keeps from it.

 @param window The window the grid is in, which may be nil before it has one.
 @return The radius in points, never below zero.
 */
FOUNDATION_EXPORT CGFloat LWGridClipCornerRadius(NSWindow *window);


// Motion
//
// Everything that arrives in this window travels on one spring, and everything that leaves falls away
// on one curve: the player bar, the search field in the title bar, the mark on a subscribed cover and
// the panel a podcast opens into.

/** How long a departure takes. */
FOUNDATION_EXPORT const NSTimeInterval kLWDepartureDuration;

/** How long an arrival takes, from setting off to standing still after its second bounce. */
FOUNDATION_EXPORT const NSTimeInterval kLWArrivalDuration;

/**
 How far an arrival still has to go at a given moment.

 @param elapsed Seconds since the arrival began.
 @return The share of the distance left to travel. Starts at 1, goes past 0 twice where it bounces, and
         ends at 0 after kLWArrivalDuration.
 */
FOUNDATION_EXPORT CGFloat LWArrivalRemainder(NSTimeInterval elapsed);

/**
 That same curve as a list, for Core Animation, which animates keyframes but knows no curve of this
 shape. Anything that steps its own value asks LWArrivalRemainder instead.

 @param count How many samples, evenly spaced over kLWArrivalDuration. At least two.
 @return One remainder per sample, the first 1 and the last 0.
 */
FOUNDATION_EXPORT NSArray<NSNumber *> *LWArrivalRemainderSamples(NSUInteger count);

/** The curve a departure falls on, for anything Core Animation animates by itself. */
FOUNDATION_EXPORT CAMediaTimingFunction *LWDepartureCurve(void);

/** The curve a movement settles on, for anything Core Animation animates by itself. */
FOUNDATION_EXPORT CAMediaTimingFunction *LWSettlingCurve(void);

/**
 The same curve solved here, for anything stepped by hand.

 @param elapsed Seconds since the departure began.
 @return How much of the distance has been covered, from 0 to 1.
 */
FOUNDATION_EXPORT CGFloat LWDepartureProgress(NSTimeInterval elapsed);

/**
 A movement that sets off at once and settles into its place, solved for anything stepped by hand.

 For something that closes over what has left rather than leaving itself: a grid taking back the room
 a section gave up has arrived when it stops, so it slows into that rather than accelerating out of it.

 @param elapsed  Seconds since the movement began.
 @param duration How long it takes.
 @return How much of the distance has been covered, from 0 to 1.
 */
FOUNDATION_EXPORT CGFloat LWSettlingProgress(NSTimeInterval elapsed, NSTimeInterval duration);

/**
 The spring something pops in on: out of its own middle, a quarter past its size, and back.

 Core Animation solves a spring for itself on the way in and offers no way to ask it what it did, so the
 path is worked out here. That is what makes it reversible, and going out is the same journey read from
 the far end.

 @param size      How big the thing is when it has arrived, which is what turns a difference in scale
                  into one on screen and decides where the travel is cut short.
 @param appearing Whether it is coming in or going out.
 @return A keyframe animation on `transform`, ready to be added to a layer. It holds its last value, so
         whoever adds it puts the layer where it belongs afterwards.
 */
FOUNDATION_EXPORT CAKeyframeAnimation *LWPopAnimation(NSSize size, BOOL appearing);

/// What a grid item's growing or shrinking is held under, so it can be taken off again from either end.
FOUNDATION_EXPORT NSString *const kLWGridItemPopAnimationKey;

/**
 A scale about the middle of something this size.

 Scaling a layer-backed view is done in the transform rather than by moving the layer's anchor, which
 AppKit positions the layer by and would shift the view by half its size.

 @param size  How big the thing is.
 @param scale What to multiply it by.
 @return The transform, ready to be put on a layer.
 */
FOUNDATION_EXPORT CATransform3D LWScaleAboutCentre(NSSize size, CGFloat scale);


// Notifications
FOUNDATION_EXPORT NSString *const LWUserUpdatedNotification;
FOUNDATION_EXPORT NSString *const LWPushNotificationChannelStateUpdated;
FOUNDATION_EXPORT NSString *const LWChannelSubscriptionUpdatedNotification;

/// Posted when a podcast gains or loses a follower, with its identifier and the new count.
FOUNDATION_EXPORT NSString *const LWChannelFollowerCountUpdatedNotification;
FOUNDATION_EXPORT NSString *const LWPushNotificationChannelListenerCountUpdated;

FOUNDATION_EXPORT NSString *const LWLogInSuccessNotification;
FOUNDATION_EXPORT NSString *const LWLogInFailureNotification;
FOUNDATION_EXPORT NSString *const LWSignUpSuccessNotification;
FOUNDATION_EXPORT NSString *const LWSignUpFailureNotification;
FOUNDATION_EXPORT NSString *const LWLogOutNotification;

// Posted once a session the server had rejected has been replaced by a working one. Anything that
// failed whilst the old one was in place is worth trying again.
FOUNDATION_EXPORT NSString *const LWUserSessionRecoveredNotification;


// Parse Notifications
FOUNDATION_EXPORT NSString *const LWParseRealtimeNotifications;


// NSUserDefaults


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

typedef NS_ENUM(NSInteger, LWPlayerVolumeLevelPersistenceBehaviour) {
    LWPlayerVolumeLevelPersistenceBehaviourGlobal,
    LWPlayerVolumeLevelPersistenceBehaviourPerChannel                      // this default value
};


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


// Parse field names
FOUNDATION_EXPORT NSString *const kChannelsKeyPath;
FOUNDATION_EXPORT NSString *const kUserKeyPath;


// userInfo Dictionary Keys
FOUNDATION_EXPORT NSString *const kUserInfoPlayingChannelKey;
FOUNDATION_EXPORT NSString *const kUserInfoReplacedChannelKey;

// The identifier of the channel an update is about, and its listener count. A push payload names
// them the same way, so a notification built from either source reads alike.
FOUNDATION_EXPORT NSString *const kUserInfoChannelIdKey;

/**
 The state a channel has changed into, as the backend words it.

 Carried by LWPushNotificationChannelStateUpdated, from either route, because the channel itself is
 not given the new state until the list is fetched again and whoever hears the notification has to
 know now.
 */
FOUNDATION_EXPORT NSString *const kUserInfoChannelStateKey;
FOUNDATION_EXPORT NSString *const kUserInfoListenerCountKey;
FOUNDATION_EXPORT NSString *const kUserInfoFollowerCountKey;


// main window toolbar item identifiers
FOUNDATION_EXPORT NSString *const kLWChannelFilterIdentifier;
FOUNDATION_EXPORT NSString *const kLWToolbarSearchFieldIdentifier;
FOUNDATION_EXPORT NSString *const kLWToolbarLoginButtonIdentifier;
