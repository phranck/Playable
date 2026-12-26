//
//  LWShelfPlayerState.h
//  What the player of the shelf shows.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// The forms of the player, each wider than the one before.
typedef NS_ENUM(NSInteger, LWShelfPlayerForm) {
    /// Nothing was played yet, or the listener stopped.
    LWShelfPlayerFormHidden,
    /// A spine at the right edge.
    LWShelfPlayerFormSmall,
    LWShelfPlayerFormLarge,
    /// The large form with a page beside it.
    LWShelfPlayerFormPage
};

/// What the page beside the large form shows.
typedef NS_ENUM(NSInteger, LWShelfPlayerPage) {
    /// Speakers and volume.
    LWShelfPlayerPageSound,
    /// The chapters of the episode.
    LWShelfPlayerPageChapters
};

/// What is heard.
typedef NS_ENUM(NSInteger, LWShelfPlayerSound) {
    LWShelfPlayerSoundNone,
    /// The listener asked for it and nothing has arrived yet.
    LWShelfPlayerSoundConnecting,
    LWShelfPlayerSoundPlaying,
    LWShelfPlayerSoundPaused,
    /// The sound broke off or never came, and new attempts follow by themselves.
    LWShelfPlayerSoundReconnecting,
    /// Two minutes passed without sound. It waits for the listener.
    LWShelfPlayerSoundMissing,
    /// The broadcast is over.
    LWShelfPlayerSoundEnded
};

/**
 The state of the player without any view, sound or clock.

 Every event carries its time in seconds, from any clock that never jumps. Whoever holds the state calls
 `-advanceTo:` at `nextMoment`.
 */
@interface LWShelfPlayerState : NSObject

/// The permanent ID of the podcast, or `nil` for a hidden player.
@property (nonatomic, copy, readonly, nullable) NSString *podcastID;

/// The number of the episode, or `0` for a broadcast and a hidden player.
@property (nonatomic, readonly) int64_t episode;

/// The form it has now.
@property (nonatomic, readonly) LWShelfPlayerForm form;

/// The page that is open, or was the last time.
@property (nonatomic, readonly) LWShelfPlayerPage page;

/// What is heard now.
@property (nonatomic, readonly) LWShelfPlayerSound sound;

/// The width of the form in points, `0` for a hidden player.
@property (nonatomic, readonly) CGFloat width;

/// Whether pressing play can bring sound. `NO` once the broadcast is over.
@property (nonatomic, readonly) BOOL canPlay;

/// The time of the next change that happens by itself, or `INFINITY`.
@property (nonatomic, readonly) NSTimeInterval nextMoment;

/// The seconds chosen in `-stopAfter:from:`, or `0`.
@property (nonatomic, readonly) NSTimeInterval stopDelay;

// MARK: - The form

/// Changes between the small and the large form. A hidden player stays hidden.
- (void)toggleLarge;

/**
 Opens a page, from the small form as well, or closes it where it is open. A hidden player stays hidden.

 @param page Takes the place of another one that is open.
 */
- (void)togglePage:(LWShelfPlayerPage)page;

/**
 Closes exactly one level, as Escape does.

 @return `NO` where the player is small or hidden.
 */
- (BOOL)closeOneLevel;

// MARK: - The sound

/**
 Notes that a connection to a podcast begins because the listener asked for it.

 The same podcast keeps the time heard so far.

 @param podcastID The permanent ID of the podcast.
 @param now       The time in seconds.
 */
- (void)listenTo:(NSString *)podcastID at:(NSTimeInterval)now;

/**
 Notes that a connection to an episode begins. Another one closes the page with the chapters of the one before.

 @param podcastID The permanent ID of its podcast.
 @param episode   The number of the episode, or `0` for a broadcast.
 @param now       The time in seconds.
 */
- (void)listenTo:(NSString *)podcastID episode:(int64_t)episode at:(NSTimeInterval)now;

/**
 Notes that sound is heard.

 @param now The time in seconds.
 */
- (void)soundArrivedAt:(NSTimeInterval)now;

/**
 Notes that the sound broke off or that an attempt failed. Ignored where nobody waits for sound.

 @param now The time in seconds.
 */
- (void)soundWasLostAt:(NSTimeInterval)now;

/**
 Notes a pause, which also ends all attempts and takes back `-stopAfter:from:`.

 @param now The time in seconds.
 */
- (void)pauseAt:(NSTimeInterval)now;

/// Notes that the listener stopped. The player disappears.
- (void)stop;

/**
 Notes whether the podcast is on air. Without sound, the end of the broadcast shows at once. A podcast that comes back
 waits for the listener like a paused one.

 @param onAir `NO` once the broadcast is over.
 */
- (void)setOnAir:(BOOL)onAir;

/**
 Carries out what is due.

 @param now The time in seconds.
 @return `YES` where a new attempt to connect has to begin now.
 */
- (BOOL)advanceTo:(NSTimeInterval)now;

/**
 The time this podcast was heard, without pauses and gaps.

 @param now The time in seconds.
 @return The seconds heard.
 */
- (NSTimeInterval)heardTimeAt:(NSTimeInterval)now;

/**
 Tells whether the first connection takes long enough to show it.

 @param now The time in seconds.
 @return `YES` from 400 milliseconds on.
 */
- (BOOL)showsLoadingAt:(NSTimeInterval)now;

// MARK: - Stopping by itself

/**
 Chooses when the sound stops by itself. A pause, the end of the broadcast and giving up take it back.

 @param delay The seconds from now on, or `0` for never.
 @param now   The time in seconds.
 */
- (void)stopAfter:(NSTimeInterval)delay from:(NSTimeInterval)now;

/**
 How loud the sound is compared with the chosen volume. It falls during the last 20 seconds.

 @param now The time in seconds.
 @return From 0 to 1.
 */
- (float)loudnessAt:(NSTimeInterval)now;

/**
 Tells whether the chosen time is over and a pause is due.

 @param now The time in seconds.
 @return `YES` from that moment until `-pauseAt:`.
 */
- (BOOL)shouldStopAt:(NSTimeInterval)now;

@end

NS_ASSUME_NONNULL_END
