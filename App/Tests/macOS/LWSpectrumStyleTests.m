//
//  LWSpectrumStyleTests.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <XCTest/XCTest.h>
#import <Cocoa/Cocoa.h>
#import <QuartzCore/QuartzCore.h>

#import "LWChannelManager.h"
#import "LWConstants.h"
#import "NSUserDefaults+Playable.h"

/// The test host skips the app delegate. Exercise the version check if the build includes it.
@interface NSUserDefaults (SpectrumStyleTests)
/// Runs the launch policy on the test suite so a version change cannot silently reset the style.
- (void)applyWhatThisVersionDecides;
@end

/// Checks the analyzer preference in a separate defaults domain for each installation.
@interface LWSpectrumStyleTests : XCTestCase
@end

@implementation LWSpectrumStyleTests

/**
 Opens the same installation twice and checks that neither launch changes any saved preference.

 @param preferences The empty domain of a new install or the settings saved by a previous release.
 @param style The saved choice, or `LWSpectrumStyleFromTheFloor` when no choice exists.
 */
- (void)checkLaunchWithPreferences:(NSDictionary *)preferences expectedStyle:(LWSpectrumStyle)style {
    /// A unique domain confines both setup and cleanup to this installation.
    NSString *suite = [NSString stringWithFormat:@"%@.%@", NSStringFromClass(self.class), NSUUID.UUID.UUIDString];
    /// Keep the fixture separate from the instances that read it.
    NSUserDefaults *defaults = [[NSUserDefaults alloc] initWithSuiteName:suite];
    XCTAssertNotNil(defaults);
    [self addTeardownBlock:^{
        [defaults removePersistentDomainForName:suite];
        XCTAssertEqual([defaults persistentDomainForName:suite].count, 0U);
    }];
    [defaults setPersistentDomain:preferences forName:suite];

    /// Check the first launch and the next restart.
    const NSUInteger launchCount = 2;
    for (NSUInteger launch = 0; launch < launchCount; launch++) {
        /// Each launch reads the domain through a new instance.
        NSUserDefaults *reopened = [[NSUserDefaults alloc] initWithSuiteName:suite];
        XCTAssertNotNil(reopened);
        if ([reopened respondsToSelector:@selector(applyWhatThisVersionDecides)]) {
            [reopened applyWhatThisVersionDecides];
        }
        XCTAssertEqual(reopened.spectrumStyle, style);
        XCTAssertEqualObjects([reopened persistentDomainForName:suite] ?: @{}, preferences);
    }
}

/// Reading the fallback must leave the installation without a saved choice.
- (void)testFreshInstallDefaultsToTheFloorWithoutWritingPreferences {
    [self checkLaunchWithPreferences:@{} expectedStyle:LWSpectrumStyleFromTheFloor];
}

/// An upgrade must preserve both an explicit floor selection and a selection of the middle.
- (void)testUpgradeKeepsEitherSavedStyleAndTheAnalyzerVisibility {
    for (NSNumber *choice in @[@(LWSpectrumStyleFromTheMiddle), @(LWSpectrumStyleFromTheFloor)]) {
        /// Use the keys on disk so the test also detects incompatible changes to the storage format.
        NSDictionary *preferences = @{@"DecidedInVersion": @"1.3.0", @"SpectrumStyle": choice, @"ShowsSpectrumAnalyzer": @NO};
        [self checkLaunchWithPreferences:preferences expectedStyle:choice.integerValue];
    }
}

@end
