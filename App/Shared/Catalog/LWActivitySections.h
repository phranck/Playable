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
    /// Longer ago or never seen active, by name. The only section a listener can collapse.
    LWActivitySectionSilent = 3
};

/// How many sections there are, including empty ones.
FOUNDATION_EXPORT const NSInteger LWActivitySectionCount;

/// Divides the published catalog by activity. Pure, except for the one stored choice below.
@interface LWActivitySections : NSObject

/**
 Puts every podcast into exactly one section.
 @param catalog Live and offline podcasts as the channel manager publishes them, filtered or not.
 @param now The moment to measure from. A later activity date counts as recent.
 @returns An array for each `LWActivitySection`, empty where nothing belongs.
 */
+ (NSDictionary<NSNumber *, NSArray<LWChannel *> *> *)sectionsForCatalog:(NSDictionary<NSNumber *, NSArray<LWChannel *> *> *)catalog
                                                                     now:(NSDate *)now;

/**
 Reads whether the listener expanded the last section. Both apps use the same key in their own defaults.
 @param defaults Store of the app. Previews and tests pass their own or `nil`.
 @returns `NO` until the listener expands it.
 */
+ (BOOL)showsSilentPodcastsInDefaults:(nullable NSUserDefaults *)defaults;

/**
 Remembers the choice for the next launch.
 @param shows Whether the last section is expanded.
 @param defaults Store of the app, or `nil` to forget it with the view.
 */
+ (void)setShowsSilentPodcasts:(BOOL)shows inDefaults:(nullable NSUserDefaults *)defaults;

@end

NS_ASSUME_NONNULL_END
