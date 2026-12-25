#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN
@class LWChannel, LWEpisode, LWLibraryPodcast, LWPodcastLibrary;

/// The session publishes completed transitions on the main queue with itself as the object.
FOUNDATION_EXPORT NSNotificationName const LWPlaybackDidChangeNotification;
/// Elapsed time advances separately so a clock tick never reloads a cover or refreshes a control.
FOUNDATION_EXPORT NSNotificationName const LWPlaybackClockNotification;

/// How far one step leads back or ahead in an episode, in seconds.
FOUNDATION_EXPORT const NSTimeInterval LWSkipBackTime, LWSkipAheadTime;

/// Ended retains a failed live channel until the application stops or retries it.
typedef NS_ENUM(NSInteger, LWPlayerStatus) {
    LWPlayerStatusPaused,
    LWPlayerStatusWaiting,
    LWPlayerStatusPlaying,
    LWPlayerStatusEnded,
    LWPlayerStatusUndefined
};

/// One main-thread owner of the current channel, stream, clock and sample subscriptions.
@interface LWPlaybackSession : NSObject
/// Nil only when stopped. Pausing and interruptions retain the same catalog identity.
@property (nullable, nonatomic, readonly) LWChannel *currentChannel;
/// Supplies name, artwork and subscription of what plays, just as the catalog shows them. A podcast can have
/// several registrations, and `currentChannel` is the one that is connected. Nil only when stopped.
@property (nullable, nonatomic, readonly) LWChannel *currentPodcast;
/// What plays instead of a live channel, or `nil`. Never set together with `currentChannel`.
@property (nullable, nonatomic, readonly) LWEpisode *currentEpisode;
/// The podcast of the current episode, or `nil` where `library` does not know it.
@property (nullable, nonatomic, readonly) LWLibraryPodcast *currentEpisodePodcast;
/// Where the current episode is heard or will go on, in seconds. 0 without one.
@property (nonatomic, readonly) NSTimeInterval position;
/// How long the current episode is, in seconds. 0 without one and where nobody knows.
@property (nonatomic, readonly) NSTimeInterval length;
/// Keeps how far each episode was heard. Without one nothing is kept.
@property (nullable, nonatomic, strong) LWPodcastLibrary *library;
/// Waiting lasts until the decoder starts playing the buffered audio. It returns when the audio runs dry.
@property (nonatomic, readonly) LWPlayerStatus status;
/// Error reported by the last attempt. A clean EOF can interrupt a live stream without an error.
@property (nonatomic, readonly, nullable) NSError *lastError;
/// Seconds since the latest live start, frozen during pause and interruption.
@property (nonatomic, readonly) NSTimeInterval elapsed;
/// Local mixer gain independent of any receiver levels.
@property (nonatomic) float localVolume;
/// How loud everything is compared with the chosen volumes, from 0 to 1. It fades the sound without moving a volume.
@property (nonatomic) float loudness;

/**
 Whether somebody opens a lost connection again by itself. `NO` until they say so.

 An ended status then lasts only until the next attempt, so media keys and headphones go on offering to pause.
 */
@property (nonatomic) BOOL triesAgain;

/// Whether something plays or is about to, which is when a play button offers to pause.
@property (nonatomic, readonly) BOOL offersPause;

/**
 Plays an episode where it was left, instead of whatever plays now. One that is current already goes on or is left alone.

 A new object for the current episode is taken over, so its title stays current.

 @param episode What to play.
 */
- (void)playEpisode:(LWEpisode *)episode;
/// Goes on with the current episode, also after a lost connection. After its end it begins again.
- (void)resumeEpisode;
/// Goes on elsewhere in the current episode, or waits there while it is paused.
/// @param position The target in seconds.
- (void)jumpTo:(NSTimeInterval)position;
/// Hands the position to `library`. Only needed before the app ends, everything else happens by itself.
- (void)noteListening;

/// Closes the connection of a channel while retaining it and its clock reading. An episode is only held.
- (void)pause;
/// Discards the channel, its time and any failure.
- (void)stop;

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

/// The time between two readings of the spectrum, in seconds. `0` before anything was measured.
@property (nonatomic, readonly) NSTimeInterval spectrumInterval;

@end
NS_ASSUME_NONNULL_END
