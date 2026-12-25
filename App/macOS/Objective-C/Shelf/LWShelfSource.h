//
//  LWShelfSource.h
//  What the shelf window needs from the rest of the app.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWShelfPodcast.h"

NS_ASSUME_NONNULL_BEGIN

/**
 Delivers podcasts and covers to the shelf and carries out what the listener asks for.

 The window knows nothing about the catalog, the account or the player. Everything here runs on the main thread.
 */
@protocol LWShelfSource <NSObject>

/// Every known podcast, followed or not, in any order.
@property (nonatomic, copy, readonly) NSArray<LWShelfPodcast *> *podcasts;

/// The podcast that plays or connects right now, or `nil`.
@property (nonatomic, copy, readonly, nullable) NSString *listeningID;

/// Called after `podcasts` or `listeningID` changed.
@property (nonatomic, copy, nullable) dispatch_block_t didChange;

/**
 Delivers the cover of a podcast.

 @param identifier The permanent ID of the podcast.
 @param completion Receives a `CGImageRef`. Called at most once, and not at all without a cover.
 */
- (void)loadCoverOfPodcast:(NSString *)identifier completion:(void (^)(id cover))completion;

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
