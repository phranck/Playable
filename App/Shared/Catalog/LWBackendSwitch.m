//
//  Created by Frank Gregor on 19.09.26.
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWBackendSwitch.h"
#import "Macros.h"

/// Match the complete production endpoint, including its scheme and mount path.
static NSString *const kPreviewServer = @"https://parse-server.podlive.eu/parse";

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

/// Only Mac builds can select the staging entry.
+ (BOOL)isStaging {
#if !TARGET_OS_IOS && (DEBUG || PODLIVE_STAGING)
    return YES;
#else
    return NO;
#endif
}

// MARK: - Reading the file

// Read afresh each time rather than held, because this is asked a handful of times at launch and never
// again, and a copy kept here would be one more thing to be wrong after the file is edited.
+ (NSString *)path {
    if (NSClassFromString(@"XCTestCase") || getenv("XCTestConfigurationFilePath") || getenv("XCInjectBundleInto")) return nil;
    return [NSBundle.mainBundle pathForResource:@"Parse" ofType:@"plist"];
}

/**
 Validates the complete preview entry before exposing any field.
 @param configuration The root dictionary from `Parse.plist`. Legacy arrays are Mac only.
 @return The sole production entry, or `nil` for a missing or invalid configuration.
 */
+ (nullable NSDictionary *)previewBackendForConfiguration:(NSDictionary *)configuration {
    if (![configuration isKindOfClass:NSDictionary.class]) return nil;
    NSArray *backends = configuration[kBackendsKey];
    if (![backends isKindOfClass:NSArray.class] || backends.count != 1) return nil;
    NSDictionary *entry = backends.firstObject;
    if (![entry isKindOfClass:NSDictionary.class] || ![kPreviewServer isEqual:entry[kServerUrlKey]]) return nil;
    for (NSString *key in @[ kApplicationIdKey, kClientKeyKey ]) {
        NSString *value = entry[key];
        if (![value isKindOfClass:NSString.class] || ![value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].length) return nil;
    }
    return entry;
}

#if !TARGET_OS_IOS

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

#endif

+ (NSString *)backendValueForKey:(NSString *)key {
#if TARGET_OS_SIMULATOR
    return nil;
#elif TARGET_OS_IOS
    let path = [self path];
    if (!path) return nil;
    let file = [NSDictionary dictionaryWithContentsOfFile:path];
    return [self previewBackendForConfiguration:file][key];
#else
    let backends = [self backends];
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
#endif
}

@end
