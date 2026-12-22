@import AVFoundation;

NS_ASSUME_NONNULL_BEGIN
@class LWAirPlayBrowser, LWAirPlayOutput, LWAirPlayReceiver;

/// Posted on the main thread with the destination as object after any change the sheet can show.
FOUNDATION_EXPORT NSNotificationName const LWAirPlayDestinationDidChangeNotification;

/// What the search for speakers has found so far.
typedef NS_ENUM(NSInteger, LWAirPlaySearch) {
    /// The sheet is closed and nothing touches the local network.
    LWAirPlaySearchIdle,
    /// The search has just begun and nothing has answered yet.
    LWAirPlaySearchRunning,
    /// Nothing answered in the usual time. The search continues.
    LWAirPlaySearchEmpty,
    /// At least one speaker is visible.
    LWAirPlaySearchFound,
    /// iOS withholds the local network. Only the listener can change that in Settings.
    LWAirPlaySearchDenied,
    /// The search ended for another reason and can be retried.
    LWAirPlaySearchFailed
};

/// Why the listener is not hearing the speaker they expected.
typedef NS_ENUM(NSInteger, LWAirPlayFailure) {
    /// The speaker answered and refused. Nothing says which of its settings is the cause.
    LWAirPlayFailureRejected,
    /// A Mac refused. Its AirPlay Receiver settings decide who may connect.
    LWAirPlayFailureRejectedByMac,
    /// A HomePod or an Apple TV refused. The Home app decides who may connect.
    LWAirPlayFailureRejectedByHome,
    /// The speaker could not be reached or the connection could not be completed.
    LWAirPlayFailureConnection,
    /// A group member could not be removed and keeps playing.
    LWAirPlayFailureRemoval,
    /// A connected speaker went away. The rest of the group or this iPhone continues.
    LWAirPlayFailureLost
};

/**
 Decides where the sound goes: this iPhone or a group of AirPlay speakers.

 The confirmed destination changes only after a speaker has accepted. It belongs to the player, so it
 outlives the sheet, a pause and a change of podcast. Use it on the main thread.
 */
@interface LWAirPlayDestination : NSObject
/**
 Starts on this iPhone without touching the network.
 @param defaults Holds the volume preference and the speaker levels saved under it.
 */
- (instancetype)initWithDefaults:(NSUserDefaults *)defaults NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

/// Called before the notification when audio has to take a different way.
@property (nonatomic, copy, nullable) dispatch_block_t routeChanged;
/// Set by the visible sheet. Receives the names of the affected speakers.
@property (nonatomic, copy, nullable) void (^failureHandler)(LWAirPlayFailure failure, NSString *name);

/// Visible speakers and every selected one, even if the search has lost it. Sorted by name.
@property (nonatomic, readonly) NSArray<LWAirPlayReceiver *> *receivers;
/// The confirmed group. Empty while the sound comes from this iPhone.
@property (nonatomic, readonly) NSArray<LWAirPlayReceiver *> *selected;
/// What a speaker is, such as "Sonos One", for the line under its name. `nil` where nothing says so.
- (nullable NSString *)productNameForReceiver:(LWAirPlayReceiver *)receiver;
/// The speaker being connected or removed. Further speaker taps wait until it is settled.
@property (nonatomic, readonly, nullable) LWAirPlayReceiver *pending;
/// Current result of the search.
@property (nonatomic, readonly) LWAirPlaySearch search;
/// Whether AirPlay speakers carry the sound.
@property (nonatomic, readonly, getter=isActive) BOOL active;

/// Looks for speakers, which makes iOS ask for local network access once. Repeating it retries a failed search.
- (void)startDiscovery;
/// Ends the search. Connected speakers keep playing.
- (void)stopDiscovery;

/**
 Connects a speaker, adds it to the group or removes it. Removing the last one returns to this iPhone.
 @param receiver Entry of `receivers`. Ignored while another change is pending.
 */
- (void)toggleReceiver:(LWAirPlayReceiver *)receiver;
/// Returns at once, even from a connection that is still being set up.
- (void)returnToPhone;

/**
 Last level a speaker confirmed.
 @param identifier Speaker, or `nil` for the group.
 @returns A level from 0 to 1, or `nil` if it cannot be read.
 */
- (nullable NSNumber *)volumeForIdentifier:(nullable NSString *)identifier;
/**
 Requests a level and saves it once the speaker has confirmed. A failure leaves the saved level alone.
 @param volume Level from 0 to 1. Only the latest one waits while the speaker answers.
 @param identifier Speaker, or `nil` for the group.
 */
- (void)setVolume:(float)volume forIdentifier:(nullable NSString *)identifier;
/// Whether a requested level still awaits an answer, so `volumeForIdentifier:` is about to change.
- (BOOL)isAdjustingIdentifier:(nullable NSString *)identifier;

/**
 Applies the levels saved for a podcast if the listener keeps one per podcast.
 @param channelId Podcast about to play. Repeating the current one changes nothing.
 */
- (void)adoptChannel:(NSString *)channelId;
/// Takes decoded audio for the confirmed group. Absent while this iPhone plays.
@property (nonatomic, readonly, nullable) void (^audioHandler)(AVAudioPCMBuffer *buffer);
/// Drops audio of a closed stream that has not been sent yet.
- (void)discardHeldAudio;
@end

/// Tests replace the two objects that reach the network.
@interface LWAirPlayDestination (Transport)
/// Creates the search for one opening of the sheet.
- (LWAirPlayBrowser *)makeBrowser;
/// Creates an unopened connection to one speaker.
- (LWAirPlayOutput *)makeOutputForReceiver:(LWAirPlayReceiver *)receiver;
@end
NS_ASSUME_NONNULL_END
