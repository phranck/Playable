//
//  LWPlayerTintTests.m
//  The color of the player in the menu bar and the switch for it.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <XCTest/XCTest.h>
#import "LWConstants.h"
#import "LWPlayerTint.h"
#import "LWStatusMenuViewController.h"
#import "Macros.h"
#import "NSUserDefaults+Playable.h"

static NSString *const kKey = @"TintsMenuBarPlayer";
/// The keys of two settings that are gone. Installations may still have values for them.
static NSString *const kFormerModeKey = @"PlayerTintMode", *const kFormerSwitchKey = @"TintsPlayerDecorations";

/// The panel of the menu bar. It only counts how often it is built.
@interface LWTestMenu : LWStatusMenuViewController
@property (nonatomic) NSUInteger builds;
@end
@implementation LWTestMenu
- (void)reload { self.builds++; }
@end

@interface LWPlayerTintTests : XCTestCase
@property (nonatomic) NSUserDefaults *defaults;
@property (nonatomic) NSDictionary<NSString *, id> *stored;
@property (nonatomic) NSColor *dark, *light;
@end

@implementation LWPlayerTintTests

- (void)setUp {
    // The tint reads the standard defaults, so what they hold comes back after each test.
    self.defaults = NSUserDefaults.standardUserDefaults;
    let stored = NSMutableDictionary.new;
    for (NSString *key in @[kKey, kFormerModeKey, kFormerSwitchKey]) {
        stored[key] = [self.defaults objectForKey:key];
        [self.defaults removeObjectForKey:key];
    }
    self.stored = stored;
    self.dark = [NSColor colorWithSRGBRed:0.5 green:0.1 blue:0.2 alpha:1];
    self.light = [NSColor colorWithSRGBRed:0.95 green:0.85 blue:0.3 alpha:1];
    [LWPlayerTint.sharedTint takeColor:nil];
}

- (void)tearDown {
    for (NSString *key in @[kKey, kFormerModeKey, kFormerSwitchKey]) [self.defaults setObject:self.stored[key] forKey:key];
    [LWPlayerTint.sharedTint takeColor:nil];
}

- (void)testThePlayerIsNeutralUntilSomebodyAsksForTheColor {
    let tint = LWPlayerTint.sharedTint;
    [tint takeColor:self.dark];
    XCTAssertFalse(self.defaults.tintsMenuBarPlayer);
    XCTAssertNil(tint.color);
}

- (void)testTheSwitchGivesItTheColorOfTheCover {
    let tint = LWPlayerTint.sharedTint;
    self.defaults.tintsMenuBarPlayer = YES;
    XCTAssertTrue([self.defaults boolForKey:kKey]);

    [tint takeColor:self.dark];
    XCTAssertEqualObjects(tint.color, self.dark);
    XCTAssertEqualObjects(tint.hoverForegroundColor, NSColor.whiteColor);
    XCTAssertEqualObjects([tint.foregroundColor colorWithAlphaComponent:1], NSColor.whiteColor);

    [tint takeColor:self.light];
    XCTAssertEqualObjects(tint.color, self.light);
    XCTAssertEqualObjects(tint.hoverForegroundColor, NSColor.blackColor);
    XCTAssertEqualObjects([tint.foregroundColor colorWithAlphaComponent:1], NSColor.blackColor);
}

- (void)testStoredValuesOfTheFormerSettingsChangeNothing {
    let tint = LWPlayerTint.sharedTint;
    [tint takeColor:self.dark];
    [self.defaults setBool:YES forKey:kFormerSwitchKey];
    for (NSInteger mode = 0; mode < 3; mode++) {
        [self.defaults setInteger:mode forKey:kFormerModeKey];
        [self.defaults removeObjectForKey:kKey];
        XCTAssertNil(tint.color);
        self.defaults.tintsMenuBarPlayer = YES;
        XCTAssertEqualObjects(tint.color, self.dark);
        XCTAssertEqualObjects(tint.hoverForegroundColor, NSColor.whiteColor);
    }
}

- (void)testAChangeReachesAnOpenMenuAtOnce {
    [LWPlayerTint.sharedTint takeColor:self.dark];
    let menu = LWTestMenu.new;
    [menu loadViewIfNeeded];
    let before = menu.builds;
    self.defaults.tintsMenuBarPlayer = YES;
    XCTAssertEqual(menu.builds, before + 1);
    [LWPlayerTint.sharedTint takeColor:self.light];
    XCTAssertEqual(menu.builds, before + 2);
    self.defaults.tintsMenuBarPlayer = NO;
    XCTAssertEqual(menu.builds, before + 3);
    [LWPlayerTint.sharedTint takeColor:self.dark];
    XCTAssertEqual(menu.builds, before + 3, @"A cover changes nothing in a neutral player");
}

@end
