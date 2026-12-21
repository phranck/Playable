//
//  Created by Frank Gregor on 24/03/2017.
//  Copyright © 2017 LAYERED. All rights reserved.
//


@class LWAirPlayReceiver;
@class LWChannel;

/// Posted on the main thread when a speaker or group volume changes.
FOUNDATION_EXPORT NSNotificationName _Nonnull const LWPlayerDidChangeAirPlayVolumeNotification;

typedef NS_ENUM(NSInteger, LWPlayerStatus) {
    LWPlayerStatusPaused,
    LWPlayerStatusWaiting,
    LWPlayerStatusPlaying,
    LWPlayerStatusEnded,
    LWPlayerStatusUndefined
};


@protocol LWPlayerDelegate <NSObject>
/// How long this channel has been playing, in seconds, roughly twice a second.
- (void)playerCurrentPlayingTime:(NSTimeInterval)playingTime;

@optional
/// The stream stopped arriving, or never started. A live stream has no proper end, so this is the only
/// way playing comes to an end without somebody asking for it.
- (void)playerDidFailWithError:(nullable NSError *)error;
@end

@interface LWPlayer : NSObject

+ (nonnull instancetype)sharedInstance;
- (void)setupPlayerWithChannel:(nonnull LWChannel *)channel;

@property (nullable, nonatomic, weak) id<LWPlayerDelegate> delegate;
@property (nonnull, nonatomic, readonly) LWChannel *currentChannel;
@property (nonatomic, readonly) LWPlayerStatus status;
/// Level of the active destination: the AirPlay group or this Mac.
@property (nonatomic) float volume;

@property (nonatomic) BOOL exterminateEnabled;
/// Level retained for this Mac while AirPlay is active.
@property (nonatomic) float localVolume;

/**
 Asks to be told the loudness of each band of the spectrum, from low to high.

 Each figure runs from 0 to 1, and the handler is called on the main thread. Nothing is measured whilst
 nobody is watching, so a player nobody is looking at costs no arithmetic; several watchers are allowed,
 because the window and the menu bar panel both show the same sound.

 @param handler Called with the bands as they are measured.
 @return A token to hand back when the bands are no longer wanted.
 */
- (nonnull id)addSpectrumWatcher:(nonnull void (^)(NSArray<NSNumber *> *_Nonnull bands))handler;

/**
 Stops telling this watcher.

 @param token What -addSpectrumWatcher: handed back.
 */
- (void)removeSpectrumWatcher:(nonnull id)token;

/**
 The AirPlay speakers the audio is going to, or an empty array whilst it stays on this Mac.

 It survives a pause and a change of podcast, because it is where somebody is listening rather than
 something about the podcast. It is given up only when they choose the Mac again or the speaker ends
 the session itself.
 */
@property (nonnull, nonatomic, readonly) NSArray<LWAirPlayReceiver *> *airPlayReceivers;
@property (nonnull, nonatomic, readonly) NSDictionary<NSString *, NSNumber *> *airPlaySpeakerVolumes;
@property (nullable, nonatomic, readonly) NSNumber *airPlayGroupVolume;

/**
 Sends the audio to one or more AirPlay speakers, or brings it back to this Mac.

 Pairing with a speaker takes a couple of seconds, so the handler is what says whether it worked.
 A refusal leaves the previous output in place, whether that is this Mac or an existing group.

 @param receivers The speakers to play to, or an empty array for this Mac.
 @param handler  Called on the main thread with nil once the audio has moved, or with what went wrong.
 */
- (void)setAirPlayReceivers:(nonnull NSArray<LWAirPlayReceiver *> *)receivers
         completionHandler:(nullable void (^)(NSError *_Nullable error))handler;

/// Changes one speaker, or the group mean when `identifier` is nil.
- (void)setAirPlayVolume:(float)volume forReceiverIdentifier:(nullable NSString *)identifier
      completionHandler:(nullable void (^)(NSError *_Nullable error))handler;

/// Applies the Audio preference to active and future AirPlay sessions.
- (void)setRemembersAirPlaySpeakerVolume:(BOOL)enabled;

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

FOUNDATION_EXTERN const CGFloat kLWPlayerViewHeight;
