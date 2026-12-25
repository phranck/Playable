#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Later lookups use another translation. Sent on the main thread without an object.
FOUNDATION_EXPORT NSNotificationName const LWAppLanguageDidChangeNotification;

/// Replaces the language of a loaded bundle while the app keeps running. Call only on the main thread.
@interface LWAppLanguage : NSObject
/**
 Directs all later string and document lookups to the best matching translation. Existing text stays unchanged.
 @param languages Preferred identifiers in order, usually the effective `AppleLanguages` value.
 @param bundle Bundle that holds the translations. Without a match, its launch language stays in effect.
 */
+ (void)useLanguages:(NSArray<NSString *> *)languages inBundle:(NSBundle *)bundle;

/// Locale for plural forms, lists and distances in time. It follows the chosen language and keeps the device's region.
@property (class, nonatomic, readonly) NSLocale *locale;

/**
 Joins names the way the chosen language writes a list.
 @param names Speaker names in display order.
 @returns One phrase, empty for an empty array.
 */
+ (NSString *)listOfNames:(NSArray<NSString *> *)names;
@end

NS_ASSUME_NONNULL_END
