#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Audio events describe the current playback attempt. None of them authorizes a new stream.
typedef NS_ENUM(NSUInteger, LWPlaybackAudioEvent) {
    /// The system deactivated the session. Cancel pending playback and halt the current stream.
    LWPlaybackAudioInterrupted,
    /// An output disappeared. Cancel pending selections and silence the stream before returning.
    LWPlaybackAudioOutputLost,
    /// The system suggests resuming the interrupted item. The player decides whether to rejoin live.
    LWPlaybackAudioResumeSuggested,
    /// The interruption ended without an affirmative recommendation.
    LWPlaybackAudioResumeNotSuggested,
    /// Discard audio objects and pending selections. Only explicit Play may create a fresh stream.
    LWPlaybackAudioMediaServicesReset
};

/**
 Receives events on the main thread. Capture the player weakly and stop its I/O synchronously on loss.
 @param event Output loss, a media services reset, an interruption or its recommendation.
 Resume only on a positive recommendation for the same previously playing podcast. A manual pause,
 Stop, a different selection, a failure, a reset or output loss cancels that intent.
 */
typedef void (^LWPlaybackAudioEventHandler)(LWPlaybackAudioEvent event);

/**
 Reports the result of a session operation on the main thread.
 @param error The audio system's failure, or `nil` on success.
 */
typedef void (^LWPlaybackAudioCompletion)(NSError * _Nullable error);

/// One main-thread owner per player. Creating it leaves the app's audio session untouched.
@interface LWPlaybackAudioSession : NSObject
- (instancetype)init NS_UNAVAILABLE;
/**
 Prepares an idle adapter. Release it on the main thread after stopping all player I/O.
 @param handler Receives events for the current attempt, including while activation is pending.
 @returns An adapter that never starts or resumes a stream itself.
 */
- (instancetype)initWithEventHandler:(LWPlaybackAudioEventHandler)handler;

/// Observe loss while validating a replacement playlist without acquiring or configuring audio.
/// Call `stopWithCompletion:` if the player abandons the request and has no current stream.
- (void)monitorPendingPlayback;

/// With no running I/O, discard the previous start and release even a late acquisition. Keep
/// observing the replacement's route until its address is ready or the player stops.
- (void)releaseForPendingPlayback;

/**
 Requests playback before starting the decoder. Repeated requests share the activation. Pending
 output checks defer both activation and decoder startup. After a media services reset,
 call this method only for an explicit Play request to configure the session again.
 A failure ends observation before delivery. A new request can retry without an intervening Stop.
 @param completion Only the latest request may start a stream on success. Stop, interruption,
 reset, output loss, teardown and `releaseForPendingPlayback` invalidate pending completions.
 Recheck the selection before starting.
 */
- (void)activateForPlayback:(LWPlaybackAudioCompletion)completion;

/**
 Invalidates callbacks immediately and releases this player's activation after any pending system call.
 Call after stopping I/O. During an interruption, keep the adapter attached to receive the system's
 recommendation unless the user stops, changes the selection or otherwise cancels that intent.
 @param completion Receives the result of deactivation, or `nil` when no response is needed.
 */
- (void)stopWithCompletion:(nullable LWPlaybackAudioCompletion)completion;
@end

NS_ASSUME_NONNULL_END
