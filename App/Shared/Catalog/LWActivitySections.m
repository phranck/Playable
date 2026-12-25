#import "LWActivitySections.h"
#import "LWChannel.h"
#import "LWChannelManager.h"

const NSInteger LWActivitySectionCount = 4;
const NSInteger LWActivityOrderCount = 3;

/// Holds a value of `LWActivityOrder`.
static NSString *const LWOrderKey = @"LWCatalogOrder";

/// Exact ages, so the clock change and the calendar of the listener never move a podcast.
static const NSTimeInterval LWDay = 24 * 60 * 60;
static const NSTimeInterval LWRecentAge = 30 * LWDay;
static const NSTimeInterval LWEarlierAge = 365 * LWDay;

/**
 Names the stored choice of a section. Each key says whether the section is open.
 @param section Any activity section.
 @returns `nil` for the section that always stays open.
 */
static NSString *LWShownKey(LWActivitySection section) {
    switch (section) {
        case LWActivitySectionOnAir:   return @"LWShowsLivePodcasts";
        case LWActivitySectionRecent:  return nil;
        case LWActivitySectionEarlier: return @"LWShowsEarlierPodcasts";
        case LWActivitySectionSilent:  return @"LWShowsSilentPodcasts";
    }
    return nil;
}

@implementation LWActivitySections

+ (NSDictionary<NSNumber *, NSArray<LWChannel *> *> *)sectionsForCatalog:(NSDictionary<NSNumber *, NSArray<LWChannel *> *> *)catalog
                                                                     now:(NSDate *)now
                                                                   order:(LWActivityOrder)order {
    NSArray<LWChannel *> *live = catalog[@(LWChannelSectionLive)] ?: @[], *offline = catalog[@(LWChannelSectionOffline)] ?: @[];
    /// Each date is read once. A card compares all of its registrations for it.
    NSMapTable<LWChannel *, NSDate *> *dates = [NSMapTable mapTableWithKeyOptions:NSMapTableObjectPointerPersonality valueOptions:0];
    for (LWChannel *podcast in [live arrayByAddingObjectsFromArray:offline]) {
        NSDate *date = podcast.lastActivityAt;
        if (date) [dates setObject:date forKey:podcast];
    }

    NSMutableArray<LWChannel *> *recent = NSMutableArray.new, *earlier = NSMutableArray.new, *silent = NSMutableArray.new;
    for (LWChannel *podcast in offline) {
        NSDate *date = [dates objectForKey:podcast];
        NSTimeInterval age = date ? [now timeIntervalSinceDate:date] : INFINITY;
        [(age <= LWRecentAge ? recent : age <= LWEarlierAge ? earlier : silent) addObject:podcast];
    }

    NSComparator comparator = [self comparatorForOrder:order dates:dates];
    return @{
        @(LWActivitySectionOnAir): [live sortedArrayUsingComparator:comparator],
        @(LWActivitySectionRecent): [recent sortedArrayUsingComparator:comparator],
        @(LWActivitySectionEarlier): [earlier sortedArrayUsingComparator:comparator],
        @(LWActivitySectionSilent): [silent sortedArrayUsingComparator:comparator]
    };
}

/**
 Compares two podcasts of the same section.
 @param order The listener's choice.
 @param dates The latest activity of each podcast that has one.
 @returns A comparator that falls back to the name.
 */
+ (NSComparator)comparatorForOrder:(LWActivityOrder)order dates:(NSMapTable<LWChannel *, NSDate *> *)dates {
    NSComparator byName = ^NSComparisonResult(LWChannel *one, LWChannel *other) {
        return [one.name ?: @"" localizedCaseInsensitiveCompare:other.name ?: @""];
    };
    switch (order) {
        case LWActivityOrderName: return byName;
        case LWActivityOrderFollowers: return ^NSComparisonResult(LWChannel *one, LWChannel *other) {
            NSInteger followers = one.followerCount, others = other.followerCount;
            if (followers == others) return byName(one, other);
            return followers > others ? NSOrderedAscending : NSOrderedDescending;
        };
        case LWActivityOrderLatest: break;
    }
    return ^NSComparisonResult(LWChannel *one, LWChannel *other) {
        NSDate *never = NSDate.distantPast;
        NSComparisonResult result = [[dates objectForKey:other] ?: never compare:[dates objectForKey:one] ?: never];
        return result == NSOrderedSame ? byName(one, other) : result;
    };
}

+ (LWActivityOrder)orderInDefaults:(NSUserDefaults *)defaults {
    NSInteger order = [defaults integerForKey:LWOrderKey];
    return order >= 0 && order < LWActivityOrderCount ? order : LWActivityOrderLatest;
}

+ (void)storeOrder:(LWActivityOrder)order inDefaults:(NSUserDefaults *)defaults {
    [defaults setInteger:order forKey:LWOrderKey];
}

+ (BOOL)canCollapseSection:(LWActivitySection)section {
    return LWShownKey(section) != nil;
}

+ (NSIndexSet *)collapsedSectionsInDefaults:(NSUserDefaults *)defaults {
    NSMutableIndexSet *collapsed = NSMutableIndexSet.new;
    for (NSInteger section = 0; section < LWActivitySectionCount; section++) {
        NSString *key = LWShownKey(section);
        if (!key) continue;
        BOOL shown = [defaults objectForKey:key] ? [defaults boolForKey:key] : section != LWActivitySectionSilent;
        if (!shown) [collapsed addIndex:section];
    }
    return collapsed.copy;
}

+ (NSIndexSet *)sectionsAfterTogglingSection:(LWActivitySection)section
                                 inCollapsed:(NSIndexSet *)collapsed
                                    defaults:(NSUserDefaults *)defaults {
    NSString *key = LWShownKey(section);
    if (!key) return collapsed;
    BOOL wasCollapsed = [collapsed containsIndex:section];
    NSMutableIndexSet *updated = collapsed.mutableCopy;
    if (wasCollapsed) [updated removeIndex:section];
    else [updated addIndex:section];
    [defaults setBool:wasCollapsed forKey:key];
    return updated.copy;
}

@end
