//
//  Created by Frank Gregor on 24/03/2017.
//  Copyright © 2017 LAYERED. All rights reserved.
//

#import "LWPlaybackSession.h"

@class LWAirPlayReceiver;
@class LWChannel;

/// Posted on the main thread when a speaker or group volume changes.
FOUNDATION_EXPORT NSNotificationName _Nonnull const LWPlayerDidChangeAirPlayVolumeNotification;

@protocol LWPlayerDelegate <NSObject>
/// How long this channel has been playing, in seconds, roughly twice a second.
- (void)playerCurrentPlayingTime:(NSTimeInterval)playingTime;

@optional
/// The stream stopped arriving, or never started. A live stream has no proper end, so this is the only
/// way playing comes to an end without somebody asking for it.
- (void)playerDidFailWithError:(nullable NSError *)error;
@end

/// Mac control surface and receiver routing for the shared playback engine.
@interface LWPlayer : LWPlaybackSession

+ (nonnull instancetype)sharedInstance;

/**
 Starts a podcast, pauses it whilst it plays, or picks it up again after a pause.

 A podcast with several registrations stays on the one it is connected to for as long as that one can be
 heard, and starts the one on air otherwise. A single registration is taken as it is.

 @param channel A podcast from the catalog, or one of its registrations.
 */
- (void)setupPlayerWithChannel:(nonnull LWChannel *)channel;

@property (nullable, nonatomic, weak) id<LWPlayerDelegate> delegate;
/// Advanced with every connection, because one that is attempted again can also bring a missing cover.
@property (nonatomic, readonly) NSUInteger artworkRevision;
/// Level of the active destination: the AirPlay group or this Mac.
@property (nonatomic) float volume;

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

/**
 Says why the speakers did not change.

 @param error     What `-setAirPlayReceivers:completionHandler:` reported.
 @param requested The speakers that were asked for. The one that differs from those now playing failed.
 @return The sentence, or `nil` where the listener ended the attempt.
 */
- (nullable NSString *)messageForAirPlayError:(nonnull NSError *)error
                           requestedReceivers:(nonnull NSArray<LWAirPlayReceiver *> *)requested;

/**
 Whether this Mac plays along while the audio goes to speakers. `NO` until somebody asks for it.

 The Mac then waits for the speakers, which play what they receive about two seconds later. Without speakers this
 Mac always plays, whatever stands here.
 */
@property (nonatomic) BOOL playsAlongSpeakers;
/// Whether this Mac is among the places the audio goes to. Its own level is `localVolume`.
@property (nonatomic, readonly) BOOL soundsHere;

/// Changes one speaker, or the group mean when `identifier` is nil.
- (void)setAirPlayVolume:(float)volume forReceiverIdentifier:(nullable NSString *)identifier
      completionHandler:(nullable void (^)(NSError *_Nullable error))handler;

/// Applies the Audio preference to active and future AirPlay sessions.
- (void)setRemembersAirPlaySpeakerVolume:(BOOL)enabled;

- (void)play;
- (void)resume;

/**
 Pauses what is playing, or picks it up again where it was paused or ended.

 Does nothing whilst no channel is loaded. The play/pause button and the space bar both come through
 here, so the two can never disagree about what the key does.
 */
- (void)togglePlayback;

@end

FOUNDATION_EXTERN const CGFloat kLWPlayerViewHeight;
