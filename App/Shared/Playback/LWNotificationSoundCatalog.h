#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Lyra is the default for both audiences. Its file name stays stable when the list is reordered.
static NSString *const LWDefaultNotificationSoundFileName = @"notification-sound-02";

/// Only resource lookup uses the extension. Preferences store the bare file name.
static NSString *const LWNotificationSoundFileExtension = @"caf";

/**
 Builds the platform's immutable list in order of increasing brightness, from Titan to Sirius.
 The names are the same in every language. Aurora lives at the bundle root.
 @param makeSound Creates one platform object from its display name, stored file name and bundle
 directory. A `nil` directory denotes the root. The factory must return an object for every entry.
 @returns The ordered choices for either audience, without loading any audio resources.
 */
NS_INLINE NSArray *LWNotificationSoundCatalog(id (^makeSound)(NSString *name, NSString *fileName, NSString * _Nullable directory)) {
    /// A folder reference preserves the directory inside the bundle.
    NSString *const folder = @"Notification Sounds";
    return @[
        makeSound(@"Titan",  @"notification-sound-12", folder),
        makeSound(@"Luna",   @"notification-sound-05", folder),
        makeSound(@"Atlas",  @"notification-sound-09", folder),
        makeSound(@"Mira",   @"notification-sound-03", folder),
        makeSound(@"Hydra",  @"notification-sound-16", folder),
        makeSound(@"Orion",  @"notification-sound-06", folder),
        makeSound(@"Juno",   @"notification-sound-01", folder),
        makeSound(@"Vela",   @"notification-sound-07", folder),
        makeSound(@"Lyra",   LWDefaultNotificationSoundFileName, folder),
        makeSound(@"Rhea",   @"notification-sound-15", folder),
        makeSound(@"Carina", @"notification-sound-14", folder),
        makeSound(@"Nova",   @"notification-sound-10", folder),
        makeSound(@"Thea",   @"notification-sound-04", folder),
        makeSound(@"Aurora", @"quite-impressed", nil),
        makeSound(@"Iris",   @"notification-sound-08", folder),
        makeSound(@"Vega",   @"notification-sound-11", folder),
        makeSound(@"Sirius", @"notification-sound-13", folder),
    ];
}

NS_ASSUME_NONNULL_END
