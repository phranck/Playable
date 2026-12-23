//
//  Created by Frank Gregor on 04/03/2017.
//  Copyright © 2017 LAYERED. All rights reserved.
//

#import "NSAppearance+Playable.h"

// The two keys keep their old names on purpose. They are what every installation has its appearance
// stored under, and renaming them would throw that choice away on the next launch.
static NSString *const kAppearanceModeKey = @"CCNAppearanceMode";

// Installations from before this setting became a mode hold an appearance name under this key. It is
// read once, translated, and removed.
static NSString *const kLegacyAppearanceNameKey = @"CCNCurrentAppearance";

@implementation NSAppearance (Playable)

+ (LWApplicationAppearance)applicationAppearance {
    let defaults = NSUserDefaults.standardUserDefaults;

    if (![defaults objectForKey:kAppearanceModeKey]) {
        self.applicationAppearance = [self appearanceCarriedOverFromDefaults];
    }

    return [defaults integerForKey:kAppearanceModeKey];
}

+ (void)setApplicationAppearance:(LWApplicationAppearance)applicationAppearance {
    [NSUserDefaults.standardUserDefaults setInteger:applicationAppearance forKey:kAppearanceModeKey];

    [self applyApplicationAppearance];
}

// One appearance for the whole application. AppKit hands it down to every window, sheet and popover,
// including the ones opened afterwards, so there is nothing to set per window.
+ (void)applyApplicationAppearance {
    switch (self.applicationAppearance) {
        case LWApplicationAppearanceLight:
            NSApp.appearance = [NSAppearance appearanceNamed:NSAppearanceNameAqua];
            break;

        case LWApplicationAppearanceDark:
            NSApp.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
            break;

        case LWApplicationAppearanceAuto:
            // No appearance of its own is what makes an application follow the system, and keep
            // following it when it switches at sunset.
            NSApp.appearance = nil;
            break;
    }
}

// MARK: - Private Helper

+ (LWApplicationAppearance)appearanceCarriedOverFromDefaults {
    let defaults = NSUserDefaults.standardUserDefaults;
    let storedName = [defaults stringForKey:kLegacyAppearanceNameKey];

    if (!storedName) {
        return LWApplicationAppearanceAuto;
    }

    [defaults removeObjectForKey:kLegacyAppearanceNameKey];

    // NSAppearanceNameVibrantDark is what the dark choice used to be written as.
    let choseDark = ([storedName isEqualToString:NSAppearanceNameVibrantDark] ||
                     [storedName isEqualToString:NSAppearanceNameDarkAqua]);

    return (choseDark ? LWApplicationAppearanceDark : LWApplicationAppearanceLight);
}

@end
