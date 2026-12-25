#import "LWPlaybackSession.h"
#import "LWEpisodeStream.h"

NS_ASSUME_NONNULL_BEGIN
/// Platform adapters choose a destination and validate requests before opening a stream.
@interface LWPlaybackSession (Platform)
/// Active connection, absent during pause, failure or stop.
@property (nonatomic, readonly, nullable) LWAudioStream *stream;
/// The Mac clock includes setup. Other clients wait until playback starts.
@property (nonatomic, readonly) BOOL timesConnection;
/// Restores the gain for a new connection without persisting an intermediate slider value.
- (float)initialLocalVolumeForChannel:(LWChannel *)channel;
/**
 Select a channel without opening a decoder while the platform prepares output.
 @param channel Validated live selection. The caller publishes the waiting state after installing cancellation.
 */
- (void)prepareChannel:(LWChannel *)channel;
/**
 End an attempt through the same retry path for output and decoder failures.
 @param error The original failure, or `nil` for a clean end of a live connection.
 */
- (void)failPlaybackWithError:(nullable NSError *)error;
/// Detach the stream and stop I/O before the platform relinquishes its output during teardown.
- (void)closeStream;
/// Replaces any previous attempt with a new connection to the validated channel.
- (void)startChannel:(LWChannel *)channel;
/**
 Opens one decoder after validation and retains the catalog identity for future retries.
 @param channel Current catalog entry.
 @param url Direct stream address after resolution, or the catalog URL for a fresh start.
 */
- (void)startChannel:(LWChannel *)channel atURL:(NSURL *)url;
/// Creates a fresh, unopened decoder for this attempt. Offline tests supply a transport double.
- (LWAudioStream *)streamForURL:(NSURL *)url;
/// Connects to an episode afresh.
/// @param position Where it begins, in seconds.
- (void)startEpisode:(LWEpisode *)episode at:(NSTimeInterval)position;
/// Creates an unopened stream for an episode. Offline tests supply a double.
- (LWEpisodeStream *)streamForEpisode:(LWEpisode *)episode position:(NSTimeInterval)position;
/// Applies the current destination before playback starts, including after a pause.
- (void)routeStreamToDestination;
/// Publishes changes to metadata or controls without altering the transport.
- (void)publishPlayback;
/// Reports a terminal failure to the platform after freezing the clock.
- (void)playbackFailed:(nullable NSError *)error;
/// Forwards a clock tick to platform observers.
- (void)clockTick;
@end
NS_ASSUME_NONNULL_END
