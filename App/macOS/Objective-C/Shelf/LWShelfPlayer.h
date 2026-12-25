//
//  LWShelfPlayer.h
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWShelfPlayerState.h"

@class LWPlayer;

NS_ASSUME_NONNULL_BEGIN

/**
 Keeps the state of the shelf's player in step with the transport.

 It opens a lost connection again, gives up after two minutes and lets the sound stop by itself. Nothing here depends
 on a window, so all of it goes on whilst the window is closed. Main thread only.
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

/// Whether the round button pauses. Otherwise it plays.
@property (nonatomic, readonly) BOOL offersPause;

/// The seconds this podcast was heard until now.
@property (nonatomic, readonly) NSTimeInterval heardTime;

/// Whether the first connection takes long enough to show it.
@property (nonatomic, readonly) BOOL showsLoading;

/// Called after every change, also after one that changes nothing visible.
@property (nonatomic, copy, nullable) dispatch_block_t didChange;

/// Pauses, or plays and tries again. Does nothing once the broadcast is over.
- (void)toggleSound;

/// Discards the podcast. The player disappears.
- (void)stop;

/**
 Chooses when the sound stops by itself.

 @param delay The seconds from now on, or `0` for never.
 */
- (void)stopAfter:(NSTimeInterval)delay;

/// Changes between the small and the large form.
- (void)toggleLarge;

/// Opens the page for the sound or closes it.
- (void)toggleSoundPage;

/**
 Closes exactly one level.

 @return `NO` where the player is small or hidden.
 */
- (BOOL)closeOneLevel;

/// Does what is due. Its own timer calls it.
- (void)carryOut;

@end

NS_ASSUME_NONNULL_END
