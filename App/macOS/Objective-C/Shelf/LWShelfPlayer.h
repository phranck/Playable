//
//  LWShelfPlayer.h
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWShelfPlayerState.h"

@class LWEpisode, LWEpisodeChapter, LWPlayer;

NS_ASSUME_NONNULL_BEGIN

/**
 Keeps the state of the shelf's player in step with the transport.

 It opens a lost connection again and gives up after two minutes. Nothing here depends on a window, so all of it goes
 on whilst the window is closed. Main thread only.
 */
@interface LWShelfPlayer : NSObject

/**
 Takes up whatever plays already.

 @param player The transport.
 @param clock  Tells the time in seconds and never jumps.
 @return The player, hidden where nothing plays.
 */
- (instancetype)initWithPlayer:(LWPlayer *)player clock:(NSTimeInterval (^)(void))clock NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

/// The form and the sound. Only the methods below change it.
@property (nonatomic, readonly) LWShelfPlayerState *state;

/// The name of the podcast, or `nil` for a hidden player.
@property (nonatomic, readonly, nullable) NSString *name;

/// The episode that is played, or `nil` for a broadcast and a hidden player.
@property (nonatomic, readonly, nullable) LWEpisode *episode;

/// The chapters of the episode in their order. Empty until they are known and where there is none.
@property (nonatomic, copy, readonly) NSArray<LWEpisodeChapter *> *chapters;

/// The chapter that is heard, or `NSNotFound`.
@property (nonatomic, readonly) NSUInteger chapterIndex;

/// How long the episode is, in seconds. `0` for a broadcast and where nobody knows.
@property (nonatomic, readonly) NSTimeInterval length;

/// Whether the round button pauses. Otherwise it plays.
@property (nonatomic, readonly) BOOL offersPause;

/// The seconds a broadcast was heard until now, or the place in the episode.
@property (nonatomic, readonly) NSTimeInterval heardTime;

/// Whether the first connection takes long enough to show it.
@property (nonatomic, readonly) BOOL showsLoading;

/// Whether nothing is heard although it plays on. The next podcast and the next episode are heard again.
@property (nonatomic, readonly, getter=isMuted) BOOL muted;

/// Who makes the podcast of a broadcast, or `nil` for an episode and where nobody knows.
@property (nonatomic, readonly, nullable) NSString *creator;

/// The chat of the broadcast, or `nil` for an episode and where the podcast names none that can be opened.
@property (nonatomic, readonly, nullable) NSURL *chatAddress;

/// How many people listen to this broadcast, or `0` where nobody knows.
@property (nonatomic, readonly) NSInteger listenerCount;

/// Called after every change, also after one that changes nothing visible.
@property (nonatomic, copy, nullable) dispatch_block_t didChange;

/// Pauses, or plays and tries again. Does nothing once the broadcast is over.
- (void)toggleSound;

/// Silences every output or lets it be heard again. No volume changes, and those who watch the levels go on receiving them.
- (void)toggleMute;

/// Discards what is played. The player disappears.
- (void)stop;

/**
 Goes on elsewhere in the episode. Does nothing for a broadcast.

 @param position The target in seconds.
 */
- (void)jumpTo:(NSTimeInterval)position;

/// Goes one step back or ahead in the episode. Does nothing for a broadcast.
- (void)skipBack;
- (void)skipAhead;

/// Shows the speakers or closes them.
- (void)toggleSpeakers;

/// Shows the chapters or closes them. Does nothing where there are none.
- (void)toggleChapters;

/// Changes between the small and the large form.
- (void)toggleLarge;

/**
 Opens a page or closes it.

 @param page The one with the chapters opens only where there are some.
 */
- (void)togglePage:(LWShelfPlayerPage)page;

/**
 Closes exactly one level.

 @return `NO` where the player is small or hidden.
 */
- (BOOL)closeOneLevel;

/// Does what is due. Its own timer calls it.
- (void)carryOut;

/**
 Delivers the cover of the podcast.

 @param edge       The size it is drawn at, in points.
 @param completion Receives a `CGImageRef`. Called at most once, and not at all without a cover.
 */
- (void)loadCoverDrawnAt:(CGFloat)edge completion:(void (^)(id cover))completion;

/**
 Reports the loudness until the token is handed back.

 @param handler Receives the bands from low to high, each from 0 to 1.
 @return The token for `-stopWatchingLevels:`.
 */
- (id)watchLevels:(void (^)(NSArray<NSNumber *> *bands))handler;

/**
 Ends the reports.

 @param token What `-watchLevels:` handed back.
 */
- (void)stopWatchingLevels:(id)token;

@end

NS_ASSUME_NONNULL_END
