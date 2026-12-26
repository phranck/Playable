//
//  LWShelfSource.h
//  What the shelf window needs from the rest of the app.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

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

/// The podcast that plays or connects right now, or `nil`.
@property (nonatomic, copy, readonly, nullable) NSString *listeningID;

/// Whether `podcasts` can be trusted right now. After a failure the source tries again by itself.
@property (nonatomic, readonly) LWShelfSupply supply;

/// Every podcast that went through `-toggleSubscription:` since the start. All other subscriptions came with the account.
@property (nonatomic, copy, readonly) NSSet<NSString *> *toggledIDs;

/// Called after `podcasts`, `listeningID` or `supply` changed.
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
