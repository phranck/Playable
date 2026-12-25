#import "LWPlaybackSession.h"
#import "NSUserDefaults+Playback.h"

NS_ASSUME_NONNULL_BEGIN
@class LWAirPlayDestination, LWChannel, LWChannelManager, LWPlaybackSelection, LWPodcastFavorites;

/// The posting player's selection changed without necessarily changing the audible broadcast.
FOUNDATION_EXPORT NSNotificationName const LWLivePlaybackSelectionDidChangeNotification;
/// Identifier of a replacement that failed while the current podcast was kept. Absent when the
/// listener canceled or superseded it.
FOUNDATION_EXPORT NSString *const LWLivePlaybackFailedIdentifierKey;

/// The posting player has changed its live eligibility before a catalog publication reaches details.
FOUNDATION_EXPORT NSNotificationName const LWLivePlaybackAvailabilityDidChangeNotification;

/// The iPhone scene shares one session across playback surfaces and external entry points.
@interface LWLivePlayer : LWPlaybackSession
/**
 Creates the scene session only when the installed backend configuration allows network access.
 @param catalog The same manager that supplies all three tabs.
 @returns An idle player, or `nil` for previews, tests and unconfigured devices.
 */
+ (nullable instancetype)scenePlayerWithCatalog:(LWChannelManager *)catalog;

/**
 Observes the same unfiltered catalog as details. Creating a session performs no network work.
 @param catalog Source of current identities and successful refreshes.
 @param defaults Local audio settings for this installation.
 @returns An idle session with no audio connection.
 */
- (instancetype)initWithCatalog:(LWChannelManager *)catalog defaults:(NSUserDefaults *)defaults;
- (instancetype)init NS_UNAVAILABLE;

/// The manager keeps channel identity stable across successful refreshes.
@property (nonatomic, strong, readonly) LWChannelManager *catalog;
/// Podcasts the remote commands Next and Previous go through. Initially `nil`, which offers neither.
@property (nonatomic, strong, nullable) LWPodcastFavorites *favorites;
/// Registration whose address or audio output is still being checked, also while the current podcast continues.
/// `nil` once its stream opens or the request ends.
@property (nonatomic, readonly, nullable) NSString *requestedIdentifier;

/**
 Validates a podcast against the complete published catalog without affecting playback.
 @param identifier Stable podcast identifier from the action's original binding.
 @returns Whether a live connection can be attempted.
 */
- (BOOL)canPlayIdentifier:(NSString *)identifier;
/**
 Chooses the registration to start for a podcast. Ask again at the tap, because another one can go on air.
 @param podcast Channel from the catalog, or `nil`.
 @returns The registration already connected, else the one on air, or `nil` when none can be played.
 */
- (nullable NSString *)playableIdentifierForPodcast:(nullable LWChannel *)podcast;
/**
 Handles a requested destination without toggling playback. Repeated requests preserve an
 active or pending connection. A paused broadcast opens live and a failure awaits explicit retry.
 @param identifier Podcast to open, independent of filters.
 @returns `NO` for an invalid catalog target. `YES` includes pending playlist checks. A failed
 check leaves the current session intact.
 */
- (BOOL)requestIdentifier:(NSString *)identifier;
/**
 Starts or joins an explicit selection on the main thread. A tap can retry an ended broadcast.
 @param identifier Stable podcast identifier from the selected row.
 @returns The opaque attempt, including a synchronous rejection, or `nil` for an unavailable podcast.
 */
- (nullable LWPlaybackSelection *)selectIdentifier:(NSString *)identifier;
/**
 Read immediately after selection and on `LWLivePlaybackSelectionDidChangeNotification` and `LWPlaybackDidChangeNotification`.
 @param selection The attempt returned for this action. A later retry has a distinct identity.
 @returns `LWPlayerStatusWaiting` through validation, activation and buffering, `LWPlayerStatusPlaying`
 for this decoder's audio, or `LWPlayerStatusEnded` when the action can no longer start playback.
 */
- (LWPlayerStatus)statusForSelection:(LWPlaybackSelection *)selection;
/// Rejoins the current broadcast only from pause or an explicit retry of an interruption.
- (void)resumeLive;
/// True only while a recommended live return awaits audio activation. A queued Pause may still
/// cancel it. Explicit starts and decoder buffering keep this false.
@property (nonatomic, readonly) BOOL isReactivatingAfterInterruption;
/// Both panels use the same injected domain as playback, including in offline fixtures.
@property (nonatomic, strong, readonly) NSUserDefaults *defaults;
/// Decides whether this iPhone or AirPlay speakers carry the sound. Survives pauses and podcast changes.
@property (nonatomic, strong, readonly) LWAirPlayDestination *airPlay;
/// Shared analyzer preference. Turning it off synchronously releases both displays' subscriptions.
@property (nonatomic) BOOL showsSpectrumAnalyzer;
/// Persisted independently of analyzer visibility.
@property (nonatomic) LWSpectrumStyle spectrumStyle;
/// Advanced only by a successful publication so failed cover sources can be retried.
@property (nonatomic, readonly) NSUInteger artworkRevision;
@end
NS_ASSUME_NONNULL_END
