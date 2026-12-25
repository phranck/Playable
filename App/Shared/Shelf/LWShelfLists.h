//
//  LWShelfLists.h
//  Which podcasts the pages of the shelf show, and in which order.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWShelfPodcast.h"

NS_ASSUME_NONNULL_BEGIN

/// What stays visible on the wall of all subscriptions.
typedef NS_ENUM(NSInteger, LWShelfFilter) {
    LWShelfFilterAll,
    /// Only what can be listened to right now.
    LWShelfFilterLive,
    /// Only what the listener keeps in the shelf.
    LWShelfFilterInShelf
};

/// The order in which the listener browses.
typedef NS_ENUM(NSInteger, LWShelfOrder) {
    /// Broadcasts first, then whoever was on air last.
    LWShelfOrderActivity,
    LWShelfOrderName,
    LWShelfOrderFollowers
};

/// Picks and sorts podcasts for the pages. Names are compared as the language of the Mac does, whatever their case.
@interface LWShelfLists : NSObject

/**
 Everything on air, for the page of today.

 @param podcasts Every known podcast.
 @return Subscribed ones first. Within both halves what can be heard comes before a break and before a start that is due.
 */
+ (NSArray<LWShelfPodcast *> *)podcastsOnAirAmong:(NSArray<LWShelfPodcast *> *)podcasts;

/**
 Every subscription, for the wall of covers.

 @param podcasts Every known podcast.
 @return The subscribed ones by name.
 */
+ (NSArray<LWShelfPodcast *> *)subscriptionsAmong:(NSArray<LWShelfPodcast *> *)podcasts;

/**
 Tells whether a podcast stays visible on the wall.

 @param filter  What the listener chose.
 @param podcast A subscription.
 @return `NO` for one that fades out.
 */
+ (BOOL)filter:(LWShelfFilter)filter keeps:(LWShelfPodcast *)podcast;

/**
 Sorts podcasts for browsing.

 @param podcasts The podcasts.
 @param order    What decides. The name decides between equal ones.
 @return All of them in their order.
 */
+ (NSArray<LWShelfPodcast *> *)podcasts:(NSArray<LWShelfPodcast *> *)podcasts orderedBy:(LWShelfOrder)order;

/**
 Podcasts for a listener who has not subscribed to anything yet.

 @param podcasts Every known podcast.
 @param limit    The greatest number.
 @return Broadcasts first, then the most followed.
 */
+ (NSArray<LWShelfPodcast *> *)suggestionsAmong:(NSArray<LWShelfPodcast *> *)podcasts limit:(NSUInteger)limit;

@end

NS_ASSUME_NONNULL_END
