//
//  Created by Frank Gregor on 19.09.26.
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWBackendSwitch.h"
#import "Macros.h"

// The position in the Backends array, which carries staging first and production second.
typedef NS_ENUM(NSInteger, LWBackendType) {
    LWBackendTypeStaging = 0,
    LWBackendTypeProduction = 1
};

static NSString *const kBackendsKey = @"Backends";

static NSString *const kApplicationIdKey = @"ParseApplicationId";
static NSString *const kClientKeyKey     = @"ParseClientKey";
static NSString *const kServerUrlKey     = @"ParseServerUrl";

@implementation LWBackendSwitch

+ (NSString *)applicationId {
    return [self backendValueForKey:kApplicationIdKey];
}

+ (NSString *)clientKey {
    return [self backendValueForKey:kClientKeyKey];
}

+ (NSString *)serverUrl {
    return [self backendValueForKey:kServerUrlKey];
}

/**
 Which backend this build talks to.

 The compiler decides, and nothing at runtime does. A build somebody is developing against must not
 be able to reach the podcasts, the accounts and the installation records that people actually use,
 and a setting that can say otherwise is a setting that will, quietly, on the one machine where
 nobody looks.

 Playable always uses staging. On the Mac, `Scripts/install-staging-build.sh` defines `PODLIVE_STAGING`
 to select staging for an optimized build.
 */
+ (BOOL)isStaging {
#if TARGET_OS_IOS || DEBUG || PODLIVE_STAGING
    return YES;
#else
    return NO;
#endif
}

// MARK: - Reading the file

// Read afresh each time rather than held, because this is asked a handful of times at launch and never
// again, and a copy kept here would be one more thing to be wrong after the file is edited.
+ (NSString *)path {
    return [NSBundle.mainBundle pathForResource:@"Parse" ofType:@"plist"];
}

/**
 Reads the backend list in staging first order. Older files use the array as their root.
 */
+ (nullable NSArray *)backends {
    let path = [self path];
    if (!path) {
        LWLogError(@"Parse.plist is missing from the bundle");
        return nil;
    }

    let file = [NSDictionary dictionaryWithContentsOfFile:path];
    if (file) {
        return file[kBackendsKey];
    }

    let older = [NSArray arrayWithContentsOfFile:path];
    if (older) {
        static dispatch_once_t onceToken;
        dispatch_once(&onceToken, ^{
            LWLogInfo(@"Parse.plist carries the older shape, where the array of backends is the whole file. "
                      @"It still works. Wrap the array under a Backends key when you next touch it.");
        });

        return older;
    }

    LWLogError(@"Parse.plist is neither a dictionary nor an array of backends");

    return nil;
}

+ (NSString *)backendValueForKey:(NSString *)key {
    let backends = [self backends];
#if TARGET_OS_IOS
    // A Mac configuration also contains production credentials. Refuse it on the phone.
    if (![backends isKindOfClass:NSArray.class] || backends.count != 1) return nil;
#endif
    let backendType = (self.isStaging ? LWBackendTypeStaging : LWBackendTypeProduction);

    // Parse.plist is the only source of the server credentials, so a wrong shape here means the app
    // cannot talk to anything. It is worth saying so rather than raising an out-of-bounds exception at
    // launch.
    if (![backends isKindOfClass:NSArray.class] || backendType >= (LWBackendType)backends.count) {
        LWLogError(@"Parse.plist has no backend at index %ld", (long)backendType);
        return nil;
    }

    id backend = backends[backendType];
    if (![backend isKindOfClass:NSDictionary.class]) {
        LWLogError(@"the backend at index %ld in Parse.plist is not a dictionary", (long)backendType);
        return nil;
    }

    id value = ((NSDictionary *)backend)[key];
    return [value isKindOfClass:NSString.class] && [value length] ? value : nil;
}

@end
