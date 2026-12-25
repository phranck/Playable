//
//  Created by Frank Gregor on 19.09.26.
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWBackendSwitch.h"
#import "Macros.h"

/// The iPhone and the Mac app share this identifier. Only they may use production, in either build configuration.
static NSString *const kProductionBundle = @"work.layered.Playable";
/// The scheme, host and mount path must match exactly.
static NSString *const kProductionServer = @"https://parse-server.podlive.eu/parse";
/// Playable Test keeps its guest in its own app container in both build configurations.
#if TARGET_OS_IOS
static NSString *const kStagingBundle = @"work.layered.playable-ios.staging";
#else
static NSString *const kStagingBundle = @"work.layered.playable-mac.staging";
#endif
/// Playable Test accepts only this exact endpoint, including the mount path.
static NSString *const kStagingServer = @"https://parse-server-staging.podlive.eu/parse";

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
 Reports the environment used for catalog requests.
 @return `YES` for Playable Test with a valid staging entry.
 */
+ (BOOL)isStaging {
    return [kStagingServer isEqual:self.serverUrl];
}

// MARK: - Reading the file

// Read afresh each time rather than held, because this is asked a handful of times at launch and never
// again, and a copy kept here would be one more thing to be wrong after the file is edited.
+ (NSString *)path {
    if (NSClassFromString(@"XCTestCase") || getenv("XCTestConfigurationFilePath") || getenv("XCInjectBundleInto")) return nil;
    return [NSBundle.mainBundle pathForResource:@"Parse" ofType:@"plist"];
}

/**
 Validates the complete entry before exposing any field.
 @param configuration The root dictionary from `Parse.plist`.
 @param bundleIdentifier The main bundle identifier. Only Playable Test permits staging in either build configuration.
 @return The sole matching entry, or `nil` for an unknown bundle or invalid configuration.
 */
+ (nullable NSDictionary *)previewBackendForConfiguration:(nullable NSDictionary *)configuration
                                         bundleIdentifier:(nullable NSString *)bundleIdentifier {
    /// An unrecognized bundle has no default server, even with a complete entry.
    NSString *expectedServer = [kProductionBundle isEqual:bundleIdentifier] ? kProductionServer : nil;
    if ([kStagingBundle isEqual:bundleIdentifier]) expectedServer = kStagingServer;
    if (!expectedServer || ![configuration isKindOfClass:NSDictionary.class]) return nil;
    NSArray *backends = configuration[kBackendsKey];
    if (![backends isKindOfClass:NSArray.class] || backends.count != 1) return nil;
    NSDictionary *entry = backends.firstObject;
    if (![entry isKindOfClass:NSDictionary.class] || ![expectedServer isEqual:entry[kServerUrlKey]]) return nil;
    for (NSString *key in @[ kApplicationIdKey, kClientKeyKey ]) {
        NSString *value = entry[key];
        if (![value isKindOfClass:NSString.class] || ![value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].length) return nil;
    }
    return entry;
}

+ (NSString *)backendValueForKey:(NSString *)key {
#if TARGET_OS_SIMULATOR
    return nil;
#else
    let path = [self path];
    if (!path) return nil;
    let file = [NSDictionary dictionaryWithContentsOfFile:path];
    let backend = [self previewBackendForConfiguration:file bundleIdentifier:NSBundle.mainBundle.bundleIdentifier];
    if (!backend) LWLogError(@"Parse.plist has no valid entry for this app");
    return backend[key];
#endif
}

@end
