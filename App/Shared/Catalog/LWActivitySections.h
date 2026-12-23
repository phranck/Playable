#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@class LWChannel;

/// The complete catalog by the latest activity, in the order the sections are shown.
typedef NS_ENUM(NSInteger, LWActivitySection) {
    /// Every podcast on air, in the order of the published list.
    LWActivitySectionOnAir = 0,
    /// Active within the last 30 days, latest first.
    LWActivitySectionRecent = 1,
    /// Active within the last 365 days, latest first.
    LWActivitySectionEarlier = 2,
    /// Longer ago or never seen active, by name.
    LWActivitySectionSilent = 3
};

/// How many sections there are, including empty ones.
FOUNDATION_EXPORT const NSInteger LWActivitySectionCount;

/// Divides the published catalog by activity. Pure, except for the stored choices below.
@interface LWActivitySections : NSObject

/**
 Puts every podcast into exactly one section.
 @param catalog Live and offline podcasts as the channel manager publishes them, filtered or not.
 @param now The moment to measure from. A later activity date counts as recent.
 @returns An array for each `LWActivitySection`, empty where nothing belongs.
 */
+ (NSDictionary<NSNumber *, NSArray<LWChannel *> *> *)sectionsForCatalog:(NSDictionary<NSNumber *, NSArray<LWChannel *> *> *)catalog
                                                                     now:(NSDate *)now;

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
