#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@class LWChannel;

/// The complete catalog by the latest activity, in the order the sections are shown. `LWActivityOrder` sorts each of them.
typedef NS_ENUM(NSInteger, LWActivitySection) {
    /// Every podcast on air.
    LWActivitySectionOnAir = 0,
    /// Active within the last 30 days.
    LWActivitySectionRecent = 1,
    /// Active within the last 365 days.
    LWActivitySectionEarlier = 2,
    /// Longer ago or never seen active.
    LWActivitySectionSilent = 3
};

/// How many sections there are, including empty ones.
FOUNDATION_EXPORT const NSInteger LWActivitySectionCount;

/// How the listener sorts the podcasts within every section. Both apps store these values, so they keep their numbers.
typedef NS_ENUM(NSInteger, LWActivityOrder) {
    /// Latest activity first, podcasts without a known one last. The choice until the listener makes another.
    LWActivityOrderLatest = 0,
    /// By name in the language of the device, ignoring case.
    LWActivityOrderName = 1,
    /// Most followers first, as the published lists are sorted.
    LWActivityOrderFollowers = 2
};

/// How many orders there are to choose from.
FOUNDATION_EXPORT const NSInteger LWActivityOrderCount;

/// Divides the published catalog by activity. Pure, except for the stored choices below.
@interface LWActivitySections : NSObject

/**
 Puts every podcast into exactly one section.
 @param catalog Live and offline podcasts as the channel manager publishes them, filtered or not.
 @param now The moment to measure from. A later activity date counts as recent.
 @param order Sorts every section alike. Podcasts that are equal in it follow their name.
 @returns An array for each `LWActivitySection`, empty where nothing belongs.
 */
+ (NSDictionary<NSNumber *, NSArray<LWChannel *> *> *)sectionsForCatalog:(NSDictionary<NSNumber *, NSArray<LWChannel *> *> *)catalog
                                                                     now:(NSDate *)now
                                                                   order:(LWActivityOrder)order;

/**
 Reads the order the listener chose. Both apps use the same key in their own defaults.
 @param defaults Store of the app. Previews and tests pass their own or `nil`.
 @returns The latest activity where nothing or an unknown value is stored.
 */
+ (LWActivityOrder)orderInDefaults:(nullable NSUserDefaults *)defaults;

/**
 Remembers the chosen order for the next launch.
 @param order The listener's choice.
 @param defaults Store of the app, or `nil` to forget the choice with the view.
 */
+ (void)storeOrder:(LWActivityOrder)order inDefaults:(nullable NSUserDefaults *)defaults;

/// Whether a listener can collapse a section. The recent podcasts always stay open.
+ (BOOL)canCollapseSection:(LWActivitySection)section;

/**
 Reads which sections the listener left collapsed. Both apps use the same keys in their own defaults.
 @param defaults Store of the app. Previews and tests pass their own or `nil`.
 @returns Values of `LWActivitySection`. Only the last one until the listener chooses otherwise.
 */
+ (NSIndexSet *)collapsedSectionsInDefaults:(nullable NSUserDefaults *)defaults;

/**
 Collapses an open section or opens a collapsed one, and remembers the choice for the next launch.
 @param section The section to change. One that always stays open changes nothing.
 @param collapsed The sections collapsed so far.
 @param defaults Store of the app, or `nil` to forget the choice with the view.
 @returns The sections collapsed from now on.
 */
+ (NSIndexSet *)sectionsAfterTogglingSection:(LWActivitySection)section
                                 inCollapsed:(NSIndexSet *)collapsed
                                    defaults:(nullable NSUserDefaults *)defaults;

@end

NS_ASSUME_NONNULL_END
