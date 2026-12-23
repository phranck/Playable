#import "LWAppIcon.h"
#import "LWSettingsUI.h"

/// `Scripts/render-app-icons.sh` creates one picture set per icon with this ending.
static NSString *const LWPreviewSuffix = @"-Preview";
/// The primary icon has no alternate name, so its picture needs this one.
static NSString *const LWPrimaryIconName = @"LiveLight";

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

- (UIImage *)image {
    return [self imageForTraits:nil];
}

- (UIImage *)imageForTraits:(UITraitCollection *)traits {
    NSString *name = [self.alternateName ?: LWPrimaryIconName stringByAppendingString:LWPreviewSuffix];
    return [UIImage imageNamed:name inBundle:[NSBundle bundleForClass:LWAppIcon.class] compatibleWithTraitCollection:traits];
}

@end
