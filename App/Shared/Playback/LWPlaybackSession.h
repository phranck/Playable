#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN
@class LWChannel;

/// The session publishes completed transitions on the main queue with itself as the object.
FOUNDATION_EXPORT NSNotificationName const LWPlaybackDidChangeNotification;
/// Elapsed time advances separately so a clock tick never reloads a cover or refreshes a control.
FOUNDATION_EXPORT NSNotificationName const LWPlaybackClockNotification;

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

/// Closes the connection while retaining the channel and its clock reading.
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

@end
NS_ASSUME_NONNULL_END
