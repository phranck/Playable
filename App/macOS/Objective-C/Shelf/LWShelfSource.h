//
//  LWShelfSource.h
//  What the shelf window needs from the rest of the app.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWEpisode.h"
#import "LWShelfPodcast.h"

NS_ASSUME_NONNULL_BEGIN

/// Whether the podcasts and their broadcasts are up to date.
typedef NS_ENUM(NSInteger, LWShelfSupply) {
    /// The first load has not answered yet.
    LWShelfSupplyLoading,
    LWShelfSupplyReady,
    /// This Mac has no connection. What was known before stays.
    LWShelfSupplyOffline,
    /// The server does not answer. What was known before stays.
    LWShelfSupplyUnreachable
};

/**
 Posted by a source on the main thread after `didChange`, with itself as the object.

 `didChange` belongs to the shelf. Everything inside a sheet listens to this instead.
 */
FOUNDATION_EXPORT NSNotificationName const LWShelfSourceDidChangeNotification;

/// Posted by a source on the main thread as soon as somebody has listened to an episode, with itself as the object.
FOUNDATION_EXPORT NSNotificationName const LWShelfSourceDidNoteListeningNotification;

/// The `LWEpisode` of `LWShelfSourceDidNoteListeningNotification`. Only its number, its length and what was heard of it are certain.
FOUNDATION_EXPORT NSString *const LWShelfSourceEpisodeKey;

/**
 Delivers podcasts and covers to the shelf and carries out what the listener asks for.

 The window knows nothing about the catalog, the account or the player. Everything here runs on the main thread.
 */
@protocol LWShelfSource <NSObject>

/// Every known podcast, followed or not, in any order.
@property (nonatomic, copy, readonly) NSArray<LWShelfPodcast *> *podcasts;

/**
 Several registrations can be one podcast, and a link or a notification names any of them.

 @param registration The ID of a registration.
 @return The permanent ID of its podcast, or `nil` as long as nobody knows it.
 */
- (nullable NSString *)podcastOfRegistration:(NSString *)registration;

/// The podcast whose broadcast plays or connects right now, or `nil`.
@property (nonatomic, copy, readonly, nullable) NSString *listeningID;

/// The number of the episode that plays or connects right now, or 0.
@property (nonatomic, readonly) int64_t listeningEpisode;

/// Whether `podcasts` can be trusted right now. After a failure the source tries again by itself.
@property (nonatomic, readonly) LWShelfSupply supply;

/// Every podcast that went through `-toggleSubscription:` since the start. All other subscriptions came with the account.
@property (nonatomic, copy, readonly) NSSet<NSString *> *toggledIDs;

/// Called after `podcasts`, `listeningID`, `listeningEpisode` or `supply` changed.
@property (nonatomic, copy, nullable) dispatch_block_t didChange;

/// Called with a sentence for the listener after something they asked for was refused and taken back.
@property (nonatomic, copy, nullable) void (^didRefuse)(NSString *text);

/**
 Delivers the cover of a podcast.

 @param identifier The permanent ID of the podcast.
 @param completion Receives a `CGImageRef`. Called at most once, and not at all without a cover.
 */
- (void)loadCoverOfPodcast:(NSString *)identifier completion:(void (^)(id cover))completion;

/**
 Delivers the cover of a podcast no larger than it is drawn.

 @param identifier The permanent ID of the podcast.
 @param edge       Its edge in points.
 @param completion Receives a `CGImageRef`, never before this returns. Not called without a cover.
 */
- (void)loadCoverOfPodcast:(NSString *)identifier drawnAt:(CGFloat)edge completion:(void (^)(id cover))completion;

/**
 The cover of a podcast where it is in memory already. Nothing is loaded for it.

 @param identifier The permanent ID of the podcast.
 @param edge       Its edge in points, as it was asked for before.
 @return A `CGImageRef`, or `nil`.
 */
- (nullable id)knownCoverOfPodcast:(NSString *)identifier drawnAt:(CGFloat)edge;

/// Loads the podcasts anew.
- (void)reload;

/**
 Starts the live broadcast of a podcast, or pauses it whilst it plays.

 @param identifier The permanent ID of the podcast.
 */
- (void)toggleListening:(NSString *)identifier;

// MARK: - Episodes

/**
 Delivers every episode of a podcast without its description, the latest first.

 @param identifier The permanent ID of the podcast.
 @param completion Called once, never before this returns. Empty where there is none.
 */
- (void)loadEpisodesOfPodcast:(NSString *)identifier completion:(void (^)(NSArray<LWEpisode *> *episodes))completion;

/**
 Delivers the latest episodes of all followed podcasts nobody has heard yet, the latest first.

 @param completion Called once, never before this returns. Receives at most 30 from the last 14 days.
 */
- (void)loadNewEpisodes:(void (^)(NSArray<LWEpisode *> *episodes))completion;

/**
 Delivers the episodes that were started and not finished, the one heard last first.

 @param completion Called once, never before this returns. Receives at most three.
 */
- (void)loadStartedEpisodes:(void (^)(NSArray<LWEpisode *> *episodes))completion;

/**
 Delivers an episode with its description and its links.

 @param number     The number of the episode.
 @param completion Called once, never before this returns. Receives `nil` where it is gone.
 */
- (void)loadEpisode:(int64_t)number completion:(void (^)(LWEpisode *_Nullable episode))completion;

/**
 Delivers the chapters of an episode, which may stand in a file that is loaded for it.

 @param number     The number of the episode.
 @param completion Called once. Empty where there is none.
 */
- (void)loadChaptersOfEpisode:(int64_t)number completion:(void (^)(NSArray<LWEpisodeChapter *> *chapters))completion;

/**
 Plays an episode where it was left, or pauses it whilst it plays.

 @param episode The episode.
 */
- (void)toggleEpisode:(LWEpisode *)episode;

/**
 Plays an episode from a certain place on.

 @param episode  The episode.
 @param position The place in seconds.
 */
- (void)playEpisode:(LWEpisode *)episode from:(NSTimeInterval)position;

// MARK: - Subscriptions and digits

/**
 Follows a podcast, or stops following it.

 @param identifier The permanent ID of the podcast.
 */
- (void)toggleSubscription:(NSString *)identifier;

/**
 Keeps a podcast in the shelf, or lets it go.

 @param identifier The permanent ID of the podcast.
 */
- (void)togglePin:(NSString *)identifier;

/**
 The podcast a digit opens.

 @param digit Any number.
 @return Its permanent ID, or `nil` for a free digit and for a podcast nobody knows at the moment.
 */
- (nullable NSString *)podcastAtDigit:(NSUInteger)digit;

/**
 The digit of a podcast in the shelf.

 @param identifier The permanent ID of the podcast.
 @return The digit, or 0 where it has none.
 */
- (NSUInteger)digitOfPodcast:(NSString *)identifier;

/**
 Gives a digit to a podcast in the shelf. Whoever had it gets the one that becomes free.

 @param digit      From `LWShelfFirstDigit` to `LWShelfLastDigit`.
 @param identifier The permanent ID of the podcast.
 */
- (void)giveDigit:(NSUInteger)digit toPodcast:(NSString *)identifier;

/**
 The address to share a podcast with.

 @param identifier The permanent ID of the podcast.
 @return The address, or `nil` where there is none.
 */
- (nullable NSURL *)shareLinkOfPodcast:(NSString *)identifier;

/**
 Reports the loudness of what is playing until the token is handed back.

 @param handler Receives the bands from low to high, each from 0 to 1.
 @return The token for `-stopWatchingLevels:`.
 */
- (id)watchLevels:(void (^)(NSArray<NSNumber *> *bands))handler;

/**
 Ends the reports.

 @param token What `-watchLevels:` handed back.
 */
- (void)stopWatchingLevels:(id)token;

@end

NS_ASSUME_NONNULL_END
