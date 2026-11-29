//
//  Created by Frank Gregor on 24/03/2017.
//  Copyright © 2017 cocoa:naut. All rights reserved.
//


@class CCNChannel;

typedef NS_ENUM(NSInteger, CCNPlayerStatus) {
    CCNPlayerStatusPaused,
    CCNPlayerStatusWaiting,
    CCNPlayerStatusPlaying,
    CCNPlayerStatusEnded,
    CCNPlayerStatusUndefined
};


@protocol CCNPlayerDelegate <NSObject>
/// How long this channel has been playing, in seconds, roughly twice a second.
- (void)playerCurrentPlayingTime:(NSTimeInterval)playingTime;

@optional
/// The stream stopped arriving, or never started. A live stream has no proper end, so this is the only
/// way playing comes to an end without somebody asking for it.
- (void)playerDidFailWithError:(nullable NSError *)error;
@end

@interface CCNPlayer : NSObject

+ (nonnull instancetype)sharedInstance;
- (void)setupPlayerWithChannel:(nonnull CCNChannel *)channel;

@property (nullable, nonatomic, weak) id<CCNPlayerDelegate> delegate;
@property (nonnull, nonatomic, readonly) CCNChannel *currentChannel;
@property (nonatomic, readonly) CCNPlayerStatus status;
@property (nonatomic) float volume;

/**
 Called on the main thread with the loudness of each band of the spectrum, from low to high.

 Each figure runs from 0 to 1. Leave it nil and nothing is measured at all, so a player nobody is
 watching costs no arithmetic.
 */
@property (nullable, nonatomic, copy) void (^spectrumHandler)(NSArray<NSNumber *> *_Nonnull bands);

- (void)play;
- (void)resume;
- (void)pause;
- (void)stop;

/**
 Pauses what is playing, or picks it up again where it was paused or ended.

 Does nothing whilst no channel is loaded. The play/pause button and the space bar both come through
 here, so the two can never disagree about what the key does.
 */
- (void)togglePlayback;

@end

FOUNDATION_EXTERN const CGFloat kCCNPlayerViewHeight;
