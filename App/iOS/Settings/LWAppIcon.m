#import "LWAppIcon.h"
#import "LWSettingsUI.h"

/// The primary icon has no alternate name, so its picture needs this one.
static NSString *const LWPrimaryIconName = @"LiveLight";

/// Size of the larger pictures from `Scripts/render-app-icons.sh`.
static const CGFloat LWLargeSide = 80;

LWAppIconLook LWAppIconLookMake(NSInteger version, CGSize screen, CGFloat scale) {
    const NSInteger flat = 18, glass = 26, newest = 27;
    LWAppIconLook look = {.design = version < glass ? flat : MIN(version, newest)};
    const BOOL large = screen.width >= 414;
    if (scale > 2) {
        /// Since iOS 26 the icons on these iPhones are larger. Max, Plus and Air have the widest screens.
        look.side = look.design == flat ? (large ? 64 : 60) : (large ? 68 : 64);
    } else {
        /// iPhone XR and 11 have the wide screen, iPhone SE the narrow one.
        look.side = large ? 64 : 60;
    }
    /// Measured on the icon masks of iOS.
    look.cornerRadius = look.side * (look.design == flat ? 0.2245 : 0.26);
    return look;
}

@interface LWAppIcon ()
/// English name, also the key for the translations.
@property (nonatomic, copy) NSString *titleKey;
@end

@implementation LWAppIcon

/**
 Describes one compiled icon.
 @param alternateName Its name in the app bundle, `nil` for the primary icon.
 @param titleKey Key in the settings texts.
 @return An immutable icon.
 */
- (instancetype)initWithAlternateName:(NSString *)alternateName titleKey:(NSString *)titleKey {
    self = [super init];
    if (self) {
        _alternateName = [alternateName copy];
        _titleKey = [titleKey copy];
    }
    return self;
}

+ (NSArray<LWAppIcon *> *)all {
    static NSArray<LWAppIcon *> *icons;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        icons = @[
            [[LWAppIcon alloc] initWithAlternateName:nil titleKey:@"Live Light"],
            [[LWAppIcon alloc] initWithAlternateName:@"Ember" titleKey:@"Ember"],
            [[LWAppIcon alloc] initWithAlternateName:@"Bordeaux" titleKey:@"Bordeaux"],
            [[LWAppIcon alloc] initWithAlternateName:@"Paper" titleKey:@"Paper"],
            [[LWAppIcon alloc] initWithAlternateName:@"Candy" titleKey:@"Candy"],
            [[LWAppIcon alloc] initWithAlternateName:@"NeonNight" titleKey:@"Neon Night"],
            [[LWAppIcon alloc] initWithAlternateName:@"Pool" titleKey:@"Pool"],
            [[LWAppIcon alloc] initWithAlternateName:@"Flamingo" titleKey:@"Flamingo"]
        ];
    });
    return icons;
}

+ (LWAppIcon *)current {
    return [self iconNamed:UIApplication.sharedApplication.alternateIconName];
}

+ (LWAppIcon *)iconNamed:(NSString *)name {
    for (LWAppIcon *icon in self.all) {
        if (name && [icon.alternateName isEqualToString:name]) return icon;
    }
    return self.all.firstObject;
}

- (NSString *)title {
    /// Looked up on every call because the listener can change the language while the app runs.
    return LWSettingsText(self.titleKey, @"Name of an app icon");
}

+ (LWAppIconLook)currentLook {
    UIScreen *screen = UIScreen.mainScreen;
    return LWAppIconLookMake(NSProcessInfo.processInfo.operatingSystemVersion.majorVersion, screen.fixedCoordinateSpace.bounds.size, screen.scale);
}

- (UIImage *)image {
    return [self imageForDesign:LWAppIcon.currentLook.design side:LWLargeSide];
}

- (UIImage *)imageForLook:(LWAppIconLook)look {
    return [self imageForDesign:look.design side:look.side];
}

/**
 Loads one of the pictures from `Scripts/render-app-icons.sh`.
 @param design First iOS version with the look.
 @param side Width in points.
 @return The picture, or `nil` if the script does not create it.
 */
- (UIImage *)imageForDesign:(NSInteger)design side:(CGFloat)side {
    NSString *name = [NSString stringWithFormat:@"%@-%ld-%.0f", self.alternateName ?: LWPrimaryIconName, (long)design, side];
    return [UIImage imageNamed:name inBundle:[NSBundle bundleForClass:LWAppIcon.class] compatibleWithTraitCollection:nil];
}

@end
