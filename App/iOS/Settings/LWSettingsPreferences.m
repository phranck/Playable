#import "LWSettingsPreferences.h"

NSNotificationName const LWSettingsAppearanceDidChangeNotification = @"LWSettingsAppearanceDidChangeNotification";
NSNotificationName const LWSettingsLanguageDidChangeNotification = @"LWSettingsLanguageDidChangeNotification";

/// UIKit stores Auto as the unspecified interface style.
static NSString *const LWInterfaceStyleKey = @"InterfaceStyle";
/// Player background and controls have independent choices.
static NSString *const LWPlayerColorKey = @"PlayerTintMode";
/// A missing flag leaves labels and symbols neutral.
static NSString *const LWTintedControlsKey = @"TintsPlayerDecorations";
/// The explicit choice distinguishes System from an inherited list with one language.
static NSString *const LWPreferredLanguageKey = @"PreferredAppLanguage";
/// The override lives in the same defaults domain as the choice.
static NSString *const LWLanguagesKey = @"AppleLanguages";
/// The indices match LWSettingsLanguage. System has no stored language code.
static NSArray<NSString *> *LWLanguageCodes(void) {
    return @[@"", @"de", @"en", @"es", @"fr", @"tr"];
}

@implementation LWSettingsPreferences

- (instancetype)initWithDefaults:(NSUserDefaults *)defaults {
    self = [super init];
    if (self) _defaults = defaults;
    return self;
}

/**
 Publishes an appearance change after the new value is readable.
 @param value A validated mode or flag.
 @param key The key for this group.
 */
- (void)storeAppearanceValue:(NSNumber *)value forKey:(NSString *)key {
    [self.defaults setObject:value forKey:key];
    [NSNotificationCenter.defaultCenter postNotificationName:LWSettingsAppearanceDidChangeNotification object:self.defaults];
}

- (UIUserInterfaceStyle)interfaceStyle {
    NSInteger style = [self.defaults integerForKey:LWInterfaceStyleKey];
    return style == UIUserInterfaceStyleLight || style == UIUserInterfaceStyleDark ? style : UIUserInterfaceStyleUnspecified;
}

- (void)setInterfaceStyle:(UIUserInterfaceStyle)style {
    if (style == self.interfaceStyle) return;
    if (style != UIUserInterfaceStyleLight && style != UIUserInterfaceStyleDark && style != UIUserInterfaceStyleUnspecified) return;
    [self storeAppearanceValue:@(style) forKey:LWInterfaceStyleKey];
}

- (LWSettingsPlayerColor)playerColor {
    NSInteger color = [self.defaults integerForKey:LWPlayerColorKey];
    return color == LWSettingsPlayerColorDynamic || color == LWSettingsPlayerColorSystem ? color : LWSettingsPlayerColorNone;
}

- (void)setPlayerColor:(LWSettingsPlayerColor)color {
    if (color == self.playerColor || color < LWSettingsPlayerColorNone || color > LWSettingsPlayerColorSystem) return;
    [self storeAppearanceValue:@(color) forKey:LWPlayerColorKey];
}

- (BOOL)tintsPlayerDecorations {
    return [self.defaults boolForKey:LWTintedControlsKey];
}

- (void)setTintsPlayerDecorations:(BOOL)tinted {
    if (tinted != self.tintsPlayerDecorations) [self storeAppearanceValue:@(tinted) forKey:LWTintedControlsKey];
}

- (LWSettingsLanguage)language {
    /// An absent or unsupported override leaves the device language order in effect.
    NSString *code = [self.defaults stringForKey:LWPreferredLanguageKey];
    /// Keep persisted identifiers independent of row numbers.
    NSUInteger row = [LWLanguageCodes() indexOfObject:code ?: @""];
    return row == NSNotFound ? LWSettingsLanguageSystem : (LWSettingsLanguage)row;
}

- (void)setLanguage:(LWSettingsLanguage)language {
    NSArray<NSString *> *codes = LWLanguageCodes();
    if (language < LWSettingsLanguageSystem || (NSUInteger)language >= codes.count) return;
    if (language == LWSettingsLanguageSystem) {
        [self.defaults removeObjectForKey:LWLanguagesKey];
        [self.defaults removeObjectForKey:LWPreferredLanguageKey];
    } else {
        /// Use the same identifier for the launch request and the checkmark after relaunch.
        NSString *code = codes[language];
        [self.defaults setObject:@[code] forKey:LWLanguagesKey];
        [self.defaults setObject:code forKey:LWPreferredLanguageKey];
    }
    [NSNotificationCenter.defaultCenter postNotificationName:LWSettingsLanguageDidChangeNotification object:self.defaults];
}

- (NSArray<NSString *> *)effectiveLanguages {
    /// Without an override, the lookup falls through to the device's own list.
    return [self.defaults stringArrayForKey:LWLanguagesKey] ?: @[];
}

@end
