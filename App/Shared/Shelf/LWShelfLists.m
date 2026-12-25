//
//  LWShelfLists.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWShelfLists.h"
#import "Macros.h"

/// Lists the greater number first.
static NSComparisonResult Descending(double one, double other) {
    return one > other ? NSOrderedAscending : one < other ? NSOrderedDescending : NSOrderedSame;
}

/// How much a broadcast offers right now, from nothing at 0 to sound at 3.
static NSInteger Presence(LWShelfPodcast *podcast) {
    if (LWShelfBroadcastIsAudible(podcast.broadcast)) return 3;
    return podcast.broadcast == LWShelfBroadcastBreak ? 2 : podcast.broadcast == LWShelfBroadcastSoon ? 1 : 0;
}

/// Sorts by what a rule says and by name where it says nothing.
static NSArray<LWShelfPodcast *> *Sorted(NSArray<LWShelfPodcast *> *podcasts, NSComparisonResult (^_Nullable rule)(LWShelfPodcast *one, LWShelfPodcast *other)) {
    return [podcasts sortedArrayUsingComparator:^NSComparisonResult(LWShelfPodcast *one, LWShelfPodcast *other) {
        let result = rule ? rule(one, other) : NSOrderedSame;
        return result != NSOrderedSame ? result : [one.name localizedCaseInsensitiveCompare:other.name];
    }];
}

/// The podcasts a rule keeps.
static NSArray<LWShelfPodcast *> *Kept(NSArray<LWShelfPodcast *> *podcasts, BOOL (^rule)(LWShelfPodcast *podcast)) {
    return [podcasts filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(LWShelfPodcast *podcast, NSDictionary *bindings) { return rule(podcast); }]];
}

@implementation LWShelfLists

+ (NSArray<LWShelfPodcast *> *)podcastsOnAirAmong:(NSArray<LWShelfPodcast *> *)podcasts {
    let onAir = Kept(podcasts, ^BOOL(LWShelfPodcast *podcast) { return podcast.broadcast != LWShelfBroadcastNone; });
    return Sorted(onAir, ^NSComparisonResult(LWShelfPodcast *one, LWShelfPodcast *other) {
        if (one.isSubscribed != other.isSubscribed) return Descending(one.isSubscribed, other.isSubscribed);
        return Descending(Presence(one), Presence(other));
    });
}

+ (NSArray<LWShelfPodcast *> *)subscriptionsAmong:(NSArray<LWShelfPodcast *> *)podcasts {
    return Sorted(Kept(podcasts, ^BOOL(LWShelfPodcast *podcast) { return podcast.isSubscribed; }), nil);
}

+ (BOOL)filter:(LWShelfFilter)filter keeps:(LWShelfPodcast *)podcast {
    switch (filter) {
        case LWShelfFilterAll: return YES;
        case LWShelfFilterLive: return LWShelfBroadcastIsAudible(podcast.broadcast);
        case LWShelfFilterInShelf: return podcast.isPinned;
    }
}

+ (NSArray<LWShelfPodcast *> *)podcasts:(NSArray<LWShelfPodcast *> *)podcasts orderedBy:(LWShelfOrder)order {
    if (order == LWShelfOrderName) return Sorted(podcasts, nil);

    return Sorted(podcasts, ^NSComparisonResult(LWShelfPodcast *one, LWShelfPodcast *other) {
        if (order == LWShelfOrderFollowers) return Descending(one.followers, other.followers);

        let presence = Descending(Presence(one), Presence(other));
        if (presence != NSOrderedSame) return presence;
        return Descending((one.lastActivity ?: NSDate.distantPast).timeIntervalSinceReferenceDate,
                          (other.lastActivity ?: NSDate.distantPast).timeIntervalSinceReferenceDate);
    });
}

+ (NSArray<LWShelfPodcast *> *)suggestionsAmong:(NSArray<LWShelfPodcast *> *)podcasts limit:(NSUInteger)limit {
    let sorted = Sorted(podcasts, ^NSComparisonResult(LWShelfPodcast *one, LWShelfPodcast *other) {
        let presence = Descending(Presence(one), Presence(other));
        return presence != NSOrderedSame ? presence : Descending(one.followers, other.followers);
    });
    return [sorted subarrayWithRange:NSMakeRange(0, MIN(limit, sorted.count))];
}

@end
