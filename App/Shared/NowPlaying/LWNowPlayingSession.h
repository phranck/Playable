#import "LWPlaybackSession.h"

NS_ASSUME_NONNULL_BEGIN
@class LWLibraryPodcast, MPMediaItemArtwork;

/// A single event selects one bit. The enabled set is empty while stopped.
typedef NS_OPTIONS(NSUInteger, LWRemoteCommands) {
    /// Rejoin a paused broadcast or explicitly retry a lost connection.
    LWRemotePlay = 1 << 0,
    /// Close a playing stream while keeping its podcast.
    LWRemotePause = 1 << 1,
    /// Perform the available primary action on a headset button press.
    LWRemoteToggle = 1 << 2,
    /// Discard the selection, including an unfinished connection.
    LWRemoteStop = 1 << 3,
    /// Change to the following podcast. Only the iPhone offers this and `LWRemotePrevious`.
    LWRemoteNext = 1 << 4,
    /// Change to the preceding podcast.
    LWRemotePrevious = 1 << 5,
    /// Hear the last `LWSkipBackTime` of an episode again. A broadcast offers none of these three.
    LWRemoteSkipBack = 1 << 6,
    /// Leave out the next `LWSkipAheadTime` of an episode.
    LWRemoteSkipAhead = 1 << 7,
    /// Go on elsewhere in an episode.
    LWRemoteSeek = 1 << 8
};

/// What a platform's player adds to the shared session so the system can control it. Main thread only.
@protocol LWNowPlayingSession <NSObject>
/// Matches the actions offered by the platform's own player controls, or zero while stopped.
@property (nonatomic, readonly) LWRemoteCommands availableRemoteCommands;
/// Actions still honored without being offered, because a queued event can arrive after the state changed.
@property (nonatomic, readonly) LWRemoteCommands lateRemoteCommands;
/// Advanced when cover sources that failed earlier may be tried again.
@property (nonatomic, readonly) NSUInteger artworkRevision;
/// Text below the title of the current podcast, or `nil` without one.
@property (nonatomic, readonly, nullable) NSString *nowPlayingDetail;
/// Notifications besides `LWPlaybackDidChangeNotification` after which the commands or the detail can differ.
@property (nonatomic, readonly) NSArray<NSNotificationName> *nowPlayingUpdates;
/// Rejoins the current broadcast the way the platform's own play button does.
- (void)resumeLive;
/**
 Changes to a neighboring podcast, chosen when the command arrives.
 @param direction `LWRemoteNext` or `LWRemotePrevious`.
 @returns `NO` when no other podcast can be played. The current one then continues unchanged.
 */
- (BOOL)switchPodcast:(LWRemoteCommands)direction;
@end

/// One pending cover. The binding drops late deliveries by itself, so canceling only saves work.
@protocol LWNowPlayingCoverRequest <NSObject>
/// Catalog generation at the last binding.
@property (nonatomic) NSUInteger revision;
/// Stops delivery. Safe to repeat on the main queue.
- (void)cancel;
@end

/// Supplies artwork from the covers a platform already keeps for its own views. Main queue only.
@protocol LWNowPlayingCovers <NSObject>
/**
 Snapshots the sources because a catalog refresh can update the channel in place.
 @param channel The selected podcast.
 @returns Distinct sources in quality order. Equal lists mean the cover has not changed.
 */
- (NSArray *)coverSourcesForChannel:(LWChannel *)channel;
/**
 Looks up a decoded cover without starting a transfer.
 @param source One entry of the channel's source list.
 @returns Artwork from memory, or `nil` on a miss.
 */
- (nullable MPMediaItemArtwork *)cachedArtworkForSource:(id)source;
/**
 Loads one source. A known failure may complete before this method returns.
 @param source One entry of the channel's source list.
 @param revision Current catalog generation.
 @param completion Called at most once on the main queue, with `nil` after a failure.
 @returns A handle for cancellation, or `nil` where the platform's loader has none.
 */
- (nullable id<LWNowPlayingCoverRequest>)loadArtworkForSource:(id)source revision:(NSUInteger)revision
                                                  completion:(void (^)(MPMediaItemArtwork *_Nullable artwork))completion;
@optional
/**
 The sources for an episode, under the same rules. Without this method an episode has no artwork.
 @param episode What plays.
 @param podcast Its podcast, or `nil` where nobody follows it any more.
 */
- (NSArray *)coverSourcesForEpisode:(LWEpisode *)episode ofPodcast:(nullable LWLibraryPodcast *)podcast;
@end
NS_ASSUME_NONNULL_END
