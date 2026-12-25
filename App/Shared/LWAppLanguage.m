#import "LWAppLanguage.h"
#import <objc/runtime.h>

NSNotificationName const LWAppLanguageDidChangeNotification = @"LWAppLanguageDidChangeNotification";

/// The address identifies the translation attached to a bundle.
static const void *const LWTranslationKey = &LWTranslationKey;
/// Absent until the language changes for the first time in this process.
static NSLocale *LWChosenLocale = nil;

/// Adds no storage, so an existing bundle can adopt this class.
@interface LWTranslatedBundle : NSBundle
/// The selected `lproj` folder, or `nil` for the language chosen at launch.
@property (nonatomic, readonly, nullable) NSBundle *translation;
@end

@implementation LWTranslatedBundle

- (NSBundle *)translation { return objc_getAssociatedObject(self, LWTranslationKey); }

- (NSString *)localizedStringForKey:(NSString *)key value:(NSString *)value table:(NSString *)table {
    NSBundle *translation = self.translation;
    return translation ? [translation localizedStringForKey:key value:value table:table] : [super localizedStringForKey:key value:value table:table];
}

/// Documents without a translation remain available from the original bundle.
- (NSURL *)URLForResource:(NSString *)name withExtension:(NSString *)extension {
    return [self.translation URLForResource:name withExtension:extension] ?: [super URLForResource:name withExtension:extension];
}

- (NSDictionary<NSString *, id> *)localizedInfoDictionary {
    NSURL *strings = [self.translation URLForResource:@"InfoPlist" withExtension:@"strings"];
    return (strings ? [NSDictionary dictionaryWithContentsOfURL:strings error:nil] : nil) ?: super.localizedInfoDictionary;
}

@end

@implementation LWAppLanguage

+ (void)useLanguages:(NSArray<NSString *> *)languages inBundle:(NSBundle *)bundle {
    NSString *language = [NSBundle preferredLocalizationsFromArray:bundle.localizations forPreferences:languages].firstObject;
    NSString *path = language ? [bundle pathForResource:language ofType:@"lproj"] : nil;
    NSBundle *translation = path ? [NSBundle bundleWithPath:path] : nil;
    if (!translation) return;
    objc_setAssociatedObject(bundle, LWTranslationKey, translation, OBJC_ASSOCIATION_RETAIN);
    /// Foundation and every text macro share this instance, so no call site needs to know the choice.
    if (![bundle isKindOfClass:LWTranslatedBundle.class]) object_setClass(bundle, LWTranslatedBundle.class);
    NSMutableDictionary *components = [NSLocale componentsFromLocaleIdentifier:NSLocale.currentLocale.localeIdentifier].mutableCopy;
    components[NSLocaleLanguageCode] = language;
    /// A script belongs to the previous language.
    [components removeObjectForKey:NSLocaleScriptCode];
    LWChosenLocale = [NSLocale localeWithLocaleIdentifier:[NSLocale localeIdentifierFromComponents:components]];
    [NSNotificationCenter.defaultCenter postNotificationName:LWAppLanguageDidChangeNotification object:nil];
}

+ (NSLocale *)locale { return LWChosenLocale ?: NSLocale.currentLocale; }

+ (NSString *)listOfNames:(NSArray<NSString *> *)names {
    NSListFormatter *formatter = NSListFormatter.new;
    formatter.locale = self.locale;
    return [formatter stringFromItems:names] ?: @"";
}

+ (NSString *)textOfNumber:(NSNumber *)number style:(NSNumberFormatterStyle)style {
    NSNumberFormatter *formatter = NSNumberFormatter.new;
    formatter.locale = self.locale;
    formatter.numberStyle = style;
    return [formatter stringFromNumber:number] ?: @"";
}

+ (NSString *)textOfDuration:(NSTimeInterval)duration {
    /// This formatter takes its language from the calendar alone.
    NSCalendar *calendar = [NSCalendar calendarWithIdentifier:NSCalendarIdentifierGregorian];
    calendar.locale = self.locale;
    NSDateComponentsFormatter *formatter = NSDateComponentsFormatter.new;
    formatter.calendar = calendar;
    formatter.unitsStyle = NSDateComponentsFormatterUnitsStyleFull;
    formatter.allowedUnits = NSCalendarUnitHour | NSCalendarUnitMinute;
    return [formatter stringFromTimeInterval:duration] ?: @"";
}

@end
