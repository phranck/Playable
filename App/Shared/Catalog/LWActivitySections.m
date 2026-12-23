#import "LWActivitySections.h"
#import "LWChannel.h"
#import "LWChannelManager.h"

const NSInteger LWActivitySectionCount = 4;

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
                                                                     now:(NSDate *)now {
    NSMutableArray<LWChannel *> *recent = NSMutableArray.new, *earlier = NSMutableArray.new, *silent = NSMutableArray.new;
    /// Each date is read once. A card compares all of its registrations for it.
    NSMapTable<LWChannel *, NSDate *> *dates = [NSMapTable mapTableWithKeyOptions:NSMapTableObjectPointerPersonality valueOptions:0];
    for (LWChannel *podcast in catalog[@(LWChannelSectionOffline)]) {
        NSDate *date = podcast.lastActivityAt;
        NSTimeInterval age = date ? [now timeIntervalSinceDate:date] : INFINITY;
        if (date) [dates setObject:date forKey:podcast];
        [(age <= LWRecentAge ? recent : age <= LWEarlierAge ? earlier : silent) addObject:podcast];
    }

    NSComparator byName = ^NSComparisonResult(LWChannel *one, LWChannel *other) {
        return [one.name ?: @"" localizedCaseInsensitiveCompare:other.name ?: @""];
    };
    NSComparator byDate = ^NSComparisonResult(LWChannel *one, LWChannel *other) {
        NSComparisonResult order = [[dates objectForKey:other] compare:[dates objectForKey:one]];
        return order == NSOrderedSame ? byName(one, other) : order;
    };
    return @{
        @(LWActivitySectionOnAir): catalog[@(LWChannelSectionLive)] ?: @[],
        @(LWActivitySectionRecent): [recent sortedArrayUsingComparator:byDate],
        @(LWActivitySectionEarlier): [earlier sortedArrayUsingComparator:byDate],
        @(LWActivitySectionSilent): [silent sortedArrayUsingComparator:byName]
    };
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
