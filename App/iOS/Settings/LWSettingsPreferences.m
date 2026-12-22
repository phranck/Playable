#import "LWSettingsPreferences.h"

NSNotificationName const LWSettingsAppearanceDidChangeNotification = @"LWSettingsAppearanceDidChangeNotification";

/// UIKit stores Auto as the unspecified interface style.
static NSString *const LWInterfaceStyleKey = @"InterfaceStyle";
/// The app switcher preference only describes artwork.
static NSString *const LWGrayscaleCoversKey = @"GrayscaleCoversInAppSwitcher";
/// Player background and controls have independent choices.
static NSString *const LWPlayerColorKey = @"PlayerTintMode";
/// A missing flag leaves labels and symbols neutral.
static NSString *const LWTintedControlsKey = @"TintsPlayerDecorations";
/// The explicit choice distinguishes System from an inherited list with one language.
static NSString *const LWPreferredLanguageKey = @"PreferredAppLanguage";
/// The override lives in the same defaults domain as the choice.
static NSString *const LWLanguagesKey = @"AppleLanguages";
/// The bundle localization identifiers also serve as persistent values.
static NSString *const LWGerman = @"de";
/// English remains an explicit choice even on an English device.
static NSString *const LWEnglish = @"en";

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

- (BOOL)grayscaleCovers {
    return [self.defaults boolForKey:LWGrayscaleCoversKey];
}

- (void)setGrayscaleCovers:(BOOL)grayscaleCovers {
    if (grayscaleCovers != self.grayscaleCovers) [self storeAppearanceValue:@(grayscaleCovers) forKey:LWGrayscaleCoversKey];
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
    NSString *code = [self.defaults stringForKey:LWPreferredLanguageKey];
    if ([code isEqualToString:LWGerman]) return LWSettingsLanguageGerman;
    if ([code isEqualToString:LWEnglish]) return LWSettingsLanguageEnglish;
    return LWSettingsLanguageSystem;
}

- (void)setLanguage:(LWSettingsLanguage)language {
    if (language == LWSettingsLanguageSystem) {
        [self.defaults removeObjectForKey:LWLanguagesKey];
        [self.defaults removeObjectForKey:LWPreferredLanguageKey];
        return;
    }
    if (language != LWSettingsLanguageGerman && language != LWSettingsLanguageEnglish) return;
    NSString *code = language == LWSettingsLanguageGerman ? LWGerman : LWEnglish;
    [self.defaults setObject:@[code] forKey:LWLanguagesKey];
    [self.defaults setObject:code forKey:LWPreferredLanguageKey];
}

@end
