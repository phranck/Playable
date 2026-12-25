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

/// Every request in order, such as "listen p1".
@property (nonatomic, readonly) NSMutableArray<NSString *> *requests;

/// Can be replaced, followed by `-announceChange`.
@property (nonatomic, copy, readwrite) NSArray<LWShelfPodcast *> *podcasts;
@property (nonatomic, copy, readwrite, nullable) NSString *listeningID;

/// Which digit opens which podcast.
@property (nonatomic, readonly) NSMutableDictionary<NSNumber *, NSString *> *digits;

/// Whether every cover fails to load, as without a network.
@property (nonatomic) BOOL withholdsCovers;

/// How often the cover of each podcast was asked for.
@property (nonatomic, readonly) NSCountedSet<NSString *> *coverRequests;

/// Tells the shelf that something is different.
- (void)announceChange;

/**
 Sends the loudness of the sound to everybody who watches.

 @param bands From low to high, each from 0 to 1.
 @return How many are watching.
 */
- (NSUInteger)sendLevels:(NSArray<NSNumber *> *)bands;

@end

NS_ASSUME_NONNULL_END
