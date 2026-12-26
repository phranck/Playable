//
//  Created by Frank Gregor on 21.09.26.
//  Copyright © 2026 LAYERED. All rights reserved.
//

@import AVFoundation;
#import "AirplayKit.h"

@class LWAirPlayReceiver;

NS_ASSUME_NONNULL_BEGIN

/// Errors this class raises itself, as opposed to the ones the network hands it.
FOUNDATION_EXPORT NSErrorDomain const LWAirPlayOutputErrorDomain;

typedef NS_ERROR_ENUM(LWAirPlayOutputErrorDomain, LWAirPlayOutputError) {
    /// The receiver could not be reached at all.
    LWAirPlayOutputErrorUnreachable = 1,

    /// The receiver answered and refused to pair.
    LWAirPlayOutputErrorPairingRefused,

    /// The receiver ended the session after it had been set up.
    LWAirPlayOutputErrorSessionEnded,

    /// The sender failed for a reason nothing here can act on.
    LWAirPlayOutputErrorSenderFailed
};

/**
 Sends the player's audio to one or more AirPlay speakers on a shared timeline.

 Samples come in as the engine produces them, in whatever format the stream turned out to be, and go
 out as the 16 bit stereo at 44100 hertz that AirPlay carries. The conversion is set up from the
 first buffer that arrives, because the stream's own format is not known until then.

 Membership changes keep the existing stream running through AirplayKit's group API.
 */
@interface LWAirPlayOutput : NSObject

/**
 @param receiver   Where to play, as the browser reported it.
 @param senderName What the speaker shows as the source, such as "Playable".
 */
- (instancetype)initWithReceiver:(LWAirPlayReceiver *)receiver
                      senderName:(NSString *)senderName;
- (instancetype)initWithReceivers:(NSArray<LWAirPlayReceiver *> *)receivers
                       senderName:(NSString *)senderName NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

@property (nonatomic, readonly) NSArray<LWAirPlayReceiver *> *receivers;

/// Optional application-owned store retained by an open AirplayKit group.
@property (nonatomic, assign, nullable) PAVolumeMemory *volumeMemory;

/// Whether the group is still taking audio.
@property (nonatomic, readonly, getter=isRunning) BOOL running;

/**
 The selected speakers' volume, from 0 to 1. It moves each speaker's control rather than the samples.

 Read as an amplitude, which is how the local mixer reads it, so a position means the same
 attenuation whichever way the audio goes. Below -30 dB, which is a volume of about 0.03, the
 protocol carries nothing but silence and the speaker is muted.
 */
@property (nonatomic, assign) float volume;

/**
 Whether every speaker is silent, although each keeps its volume. Set it from any thread, also before the group is open.

 Speakers fall silent at once, and so does one that joins. Keep writing whilst muted: the sound goes on unheard and is
 back three quarters of a second after unmuting.
 */
@property (nonatomic, assign, getter=isMuted) BOOL muted;

/// Last known member levels and their mean, on the same amplitude scale as `volume`.
@property (nonatomic, readonly) NSDictionary<NSString *, NSNumber *> *speakerVolumes;
@property (nonatomic, readonly, nullable) NSNumber *groupVolume;
/// Called on the main thread when AirplayKit reports changed levels.
@property (nonatomic, copy, nullable) void (^volumeChangedHandler)(NSDictionary<NSString *, NSNumber *> *volumes,
                                                                   NSNumber *_Nullable groupVolume);

/// Changes one member, or the group mean when `identifier` is nil.
- (void)setVolume:(float)volume forReceiverIdentifier:(nullable NSString *)identifier
 completionHandler:(nullable void (^)(NSError *_Nullable error))handler;

/// Called on the main thread when the group ends, so the player can come home.
@property (nonatomic, copy, nullable) void (^endedHandler)(void);
/// Called on the main thread when one receiver leaves unexpectedly.
@property (nonatomic, copy, nullable) void (^receiverLostHandler)(NSString *identifier);

/**
 Pairs with the selected speakers and opens their shared group.

 Pairing is several round trips and a speaker that was asleep takes a moment, so the work happens off
 the calling thread and the handler arrives on the main thread once it is settled.

 @param handler Called with nil once audio can be sent, or with what went wrong.
 */
- (void)openWithCompletionHandler:(void (^)(NSError *_Nullable error))handler;

/// Changes membership while the existing speakers continue playing.
- (void)addReceiver:(LWAirPlayReceiver *)receiver
 completionHandler:(void (^)(NSError *_Nullable error))handler;
- (void)removeReceiver:(LWAirPlayReceiver *)receiver
    completionHandler:(void (^)(NSError *_Nullable error))handler;

/**
 Hands the group the next audio.

 Safe to call from the audio thread: it converts and hands over without waiting, and a speaker that
 has not caught up simply loses those frames, which for a live stream is the right answer.
 */
- (void)writeBuffer:(AVAudioPCMBuffer *)buffer;

/**
 In how many seconds the speakers play the first sample of the next `-writeBuffer:`, or NAN while the group cannot tell.

 Asked on the thread that writes. It waits no longer than writing does.
 */
@property (nonatomic, readonly) NSTimeInterval latency;

/**
 Throws away audio buffered locally for the group but not yet sent.

 For a change of podcast, where the previous one is holding a couple of seconds that would otherwise
 go out whilst the new one is still connecting. It also stops the crackle that a source trickling to
 a stop produces, because the session then sends silence rather than alternating between the last
 few frames and nothing.

 The group stays up, so the speakers are not paired again. Audio already sent to a speaker cannot
 be taken back, except whilst muted, when it is not heard after unmuting either.

 The speakers play again only once half a second of new audio has been written. Whoever writes less
 than that hears nothing of it.

 @return How many frames were thrown away, which is nought when no group is open.
 */
- (NSUInteger)discardHeldAudio;

/// Ends the group. Calling it twice changes nothing, and releasing the output does it anyway.
- (void)close;

@end

NS_ASSUME_NONNULL_END
