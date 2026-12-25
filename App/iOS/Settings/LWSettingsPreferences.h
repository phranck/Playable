#import <UIKit/UIKit.h>
#import "NSUserDefaults+Playback.h"

NS_ASSUME_NONNULL_BEGIN

/// The stored values follow the Mac player color choices.
typedef NS_ENUM(NSInteger, LWSettingsPlayerColor) {
    /// Leave the player background neutral on a new installation.
    LWSettingsPlayerColorNone = 0,
    /// Derive the background from the current cover.
    LWSettingsPlayerColorDynamic = 1,
    /// Use the system accent color.
    LWSettingsPlayerColorSystem = 2
};

/// The language list uses this order. System removes the app override.
typedef NS_ENUM(NSInteger, LWSettingsLanguage) {
    /// Follow the device language order.
    LWSettingsLanguageSystem,
    /// Request German.
    LWSettingsLanguageGerman,
    /// Request English.
    LWSettingsLanguageEnglish,
    /// Request Spanish.
    LWSettingsLanguageSpanish,
    /// Request French.
    LWSettingsLanguageFrench,
    /// Request Turkish.
    LWSettingsLanguageTurkish
};

/// An appearance choice changed. The notification object is the injected defaults store.
FOUNDATION_EXPORT NSNotificationName const LWSettingsAppearanceDidChangeNotification;
/// The requested language changed. The notification object is the injected defaults store.
FOUNDATION_EXPORT NSNotificationName const LWSettingsLanguageDidChangeNotification;

/// Settings and playback share one store. No access to a scene or player is required.
@interface LWSettingsPreferences : NSObject
/**
 Opens preferences without writing defaults on first use.
 @param defaults The app domain or an isolated test suite.
 @return A view of the current values in that store.
 */
- (instancetype)initWithDefaults:(NSUserDefaults *)defaults;
- (instancetype)init NS_UNAVAILABLE;
/// The analyzer switch uses the shared playback property on this store.
@property (nonatomic, strong, readonly) NSUserDefaults *defaults;
/// Auto follows iOS through UIUserInterfaceStyleUnspecified.
@property (nonatomic) UIUserInterfaceStyle interfaceStyle;
/// Defaults to LWSettingsPlayerColorNone.
@property (nonatomic) LWSettingsPlayerColor playerColor;
/// Text and symbols are neutral by default.
@property (nonatomic) BOOL tintsPlayerDecorations;
/// Stored for the next launch as well. Displays apply the choice when the notification arrives.
@property (nonatomic) LWSettingsLanguage language;
/// The chosen language, or the device's preferred languages in order for System.
@property (nonatomic, copy, readonly) NSArray<NSString *> *effectiveLanguages;
@end

NS_ASSUME_NONNULL_END
