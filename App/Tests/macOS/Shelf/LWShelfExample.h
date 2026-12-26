//
//  LWShelfExample.h
//  Podcasts that exist only in tests, so the shelf can be looked at without a server.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWShelfSource.h"

NS_ASSUME_NONNULL_BEGIN

/// A source with invented podcasts and painted covers. It plays nothing and only remembers what was asked for.
@interface LWShelfExample : NSObject <LWShelfSource>

/**
 A fixed set of podcasts, the same on every run.

 @param count How many of them the listener follows. Three of the first ones are live, where there are as many.
 @return The source.
 */
+ (instancetype)exampleWithSubscriptions:(NSUInteger)count;

/**
 The same podcasts and more that the listener does not follow, all with creators and followers.

 @param count  How many the listener follows.
 @param others How many more there are. Two of the first ones are on air, where there are as many. Their IDs count on.
 @return The source.
 */
+ (instancetype)exampleWithSubscriptions:(NSUInteger)count others:(NSUInteger)others;

/// Every request in order, such as "listen p1".
@property (nonatomic, readonly) NSMutableArray<NSString *> *requests;

/// Can be replaced, followed by `-announceChange`.
@property (nonatomic, copy, readwrite) NSArray<LWShelfPodcast *> *podcasts;
@property (nonatomic, copy, readwrite, nullable) NSString *listeningID;

/// Which digit opens which podcast.
@property (nonatomic, readonly) NSMutableDictionary<NSNumber *, NSString *> *digits;

/// Whether a stage also fills the sheets. `YES` for an example with others.
@property (nonatomic) BOOL providesPages;

/// `LWShelfSupplyReady` at first. Can be replaced as well.
@property (nonatomic, readwrite) LWShelfSupply supply;

/// Whether requests change the podcasts, as they do in the app. `NO` at first.
@property (nonatomic) BOOL obeys;

/// Whether every cover fails to load, as without a network.
@property (nonatomic) BOOL withholdsCovers;

/// How often the cover of each podcast was asked for.
@property (nonatomic, readonly) NSCountedSet<NSString *> *coverRequests;

/// For which edge the cover of each podcast was last asked for.
@property (nonatomic, readonly) NSMutableDictionary<NSString *, NSNumber *> *coverEdges;

/// Tells the shelf that something is different.
- (void)announceChange;

/// The episodes of every podcast by its ID, the latest first. New, started and full ones are found among them.
@property (nonatomic, readonly) NSMutableDictionary<NSString *, NSArray<LWEpisode *> *> *episodes;

/// The chapters of every episode.
@property (nonatomic, copy) NSArray<LWEpisodeChapter *> *chapters;

/// The episode that plays. Only a test sets it.
@property (nonatomic, readwrite) int64_t listeningEpisode;

/**
 Gives a podcast episodes, one a week since yesterday, with real looking titles.

 The second one is started and the third one was heard. Every seventh one after them was heard too.

 @param count      How many.
 @param identifier The ID of the podcast.
 */
- (void)addEpisodes:(NSUInteger)count toPodcast:(NSString *)identifier;

/// Tells everybody that somebody has listened to an episode, as its values are now.
- (void)noteListeningTo:(LWEpisode *)episode;


/**
 Sends the loudness of the sound to everybody who watches.

 @param bands From low to high, each from 0 to 1.
 @return How many are watching.
 */
- (NSUInteger)sendLevels:(NSArray<NSNumber *> *)bands;

@end

NS_ASSUME_NONNULL_END
