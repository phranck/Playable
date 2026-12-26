//
//  LWDeviceControlsTests.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

@import XCTest;
#import "LWModule.h"
#import "Macros.h"

/// The keys, the faders, the bars and the modules of the player's device.
@interface LWDeviceControlsTests : XCTestCase
@end

@implementation LWDeviceControlsTests

/// A fader from 0 to 300 whose slot begins at its edge.
static LWFader *fader(void) { return [LWFader faderAt:CGRectMake(0, 0, 300, LWFaderHeight) inset:0 name:@"Volume Kitchen"]; }
/// The middle of that fader's cap, seen from the middle of its slot at a level.
static CGPoint place(double level) { return CGPointMake(150 + (level - 0.5) * 280, 12); }

// MARK: - Keys

- (void)testAKeyActsWhereItIsLetGo {
    let key = [LWKey keyAt:CGRectMake(10, 10, 46, 40) finish:LWKeyGray name:@"Stop"];
    __block NSUInteger pressed = 0;
    key.action = ^{ pressed++; };
    [key pressAt:CGPointMake(20, 20)];
    XCTAssertEqual(pressed, 0u);
    [key releaseAt:CGPointMake(20, 20)];
    XCTAssertEqual(pressed, 1u);
    [key pressAt:CGPointMake(20, 20)];
    [key dragTo:CGPointMake(200, 20)];
    [key releaseAt:CGPointMake(200, 20)];
    XCTAssertEqual(pressed, 1u);
    XCTAssertTrue([key accessibilityPerformPress]);
    XCTAssertEqual(pressed, 2u);
}

- (void)testADisabledKeyIgnoresVoiceOver {
    let key = [LWKey keyAt:CGRectMake(0, 0, 46, 40) finish:LWKeyGray name:@"Chat"];
    key.action = ^{ XCTFail(@"It must not act."); };
    key.enabled = NO;
    XCTAssertFalse([key accessibilityPerformPress]);
}

- (void)testAStationKeyActsAsItGoesDown {
    let key = [LWKey keyAt:CGRectMake(0, 0, 46, 40) finish:LWKeyGray name:@"Amber"];
    __block NSUInteger pressed = 0;
    key.actsAtOnce = YES;
    key.action = ^{ pressed++; };
    [key pressAt:CGPointMake(5, 5)];
    XCTAssertEqual(pressed, 1u);
    [key releaseAt:CGPointMake(5, 5)];
    XCTAssertEqual(pressed, 1u);
}

- (void)testALatchedKeyLightsItsLamp {
    let key = [LWKey keyAt:CGRectMake(0, 0, 46, 40) finish:LWKeyYellow name:@"Play"];
    key.lamp = [LWLamp lampAt:CGPointZero color:LWWhiteLight];
    key.latched = YES;
    XCTAssertTrue(key.lamp.isLit);
    key.latched = NO;
    XCTAssertFalse(key.lamp.isLit);
}

/// A book over the player holds the play key down and never presses it.
- (void)testASunkKeyIsDownWithoutActing {
    let key = [LWKey keyAt:CGRectMake(0, 0, 46, 40) finish:LWKeyYellow name:@"Play"];
    key.lamp = [LWLamp lampAt:CGPointZero color:LWWhiteLight];
    key.action = ^{ XCTFail(@"It must not act."); };
    CALayer *shade = [key valueForKey:@"shade"];
    key.sunk = YES;
    XCTAssertEqual(shade.opacity, 1);
    XCTAssertFalse(key.lamp.isLit);
    key.sunk = NO;
    XCTAssertEqual(shade.opacity, 0);

    key.latched = YES;
    key.sunk = YES;
    key.sunk = NO;
    XCTAssertEqual(shade.opacity, 1, @"A key that is down stays down");
}

// MARK: - Faders

- (void)testAHandSetsTheLevelAndTellsIt {
    let volume = fader();
    let told = [NSMutableArray<NSNumber *> new];
    volume.changed = ^(double level) { [told addObject:@(level)]; };
    [volume pressAt:place(0.5)];
    [volume dragTo:place(0.75)];
    XCTAssertEqualWithAccuracy(volume.level, 0.75, 0.011);
    XCTAssertTrue(volume.held);
    [volume releaseAt:place(0.75)];
    XCTAssertFalse(volume.held);
    XCTAssertEqualWithAccuracy(told.lastObject.doubleValue, 0.75, 0.011);
}

- (void)testASnappingFaderRestsOnTheMarksOfItsScale {
    let volume = fader();
    volume.snaps = YES;
    [volume pressAt:place(0.33)];
    XCTAssertEqual(volume.level, 0.3);
    [volume dragTo:place(0.36)];
    XCTAssertEqual(volume.level, 0.4);
    [volume dragTo:place(1.4)];
    XCTAssertEqual(volume.level, 1);
    [volume dragTo:place(-0.4)];
    XCTAssertEqual(volume.level, 0);
    [volume releaseAt:place(-0.4)];
}

/// Whoever lets go of ⌘ a moment before the mouse keeps the mark.
- (void)testAFaderSnapsAtOnceAndGoesOnFreelyWithTheHand {
    let volume = fader();
    [volume pressAt:place(0.33)];
    XCTAssertEqual(volume.level, 0.33);
    volume.snaps = YES;
    XCTAssertEqual(volume.level, 0.3);
    volume.snaps = NO;
    XCTAssertEqual(volume.level, 0.3);
    [volume dragTo:place(0.34)];
    XCTAssertEqual(volume.level, 0.34);
    [volume releaseAt:place(0.34)];
    volume.snaps = YES;
    XCTAssertEqual(volume.level, 0.34, @"Nobody holds it");
}

- (void)testTheHandWinsAgainstTheMotor {
    let volume = fader();
    [volume goTo:0.2 motor:NO];
    [volume pressAt:place(0.2)];
    [volume goTo:0.9 motor:YES];
    XCTAssertEqualWithAccuracy(volume.level, 0.2, 0.011);
    [volume releaseAt:place(0.2)];
    [volume goTo:0.9 motor:YES];
    XCTAssertEqual(volume.level, 0.9);
}

- (void)testTheMotorTellsNothing {
    let volume = fader();
    volume.changed = ^(double level) { XCTFail(@"Nobody asked for %f.", level); };
    [volume goTo:0.4 motor:YES];
    XCTAssertEqual(volume.level, 0.4);
}

- (void)testKeysStayWithinTheEnds {
    let volume = fader();
    [volume goTo:0.98 motor:NO];
    XCTAssertTrue([volume takeKey:NSEndFunctionKey]);
    XCTAssertEqual(volume.level, 1);
    XCTAssertTrue([volume takeKey:NSHomeFunctionKey]);
    XCTAssertEqual(volume.level, 0);
    [volume goTo:0.43 motor:NO];
    XCTAssertTrue([volume takeKey:NSRightArrowFunctionKey]);
    XCTAssertEqualWithAccuracy(volume.level, 0.5, 0.001);
    XCTAssertFalse([volume takeKey:'x']);
}

- (void)testVoiceOverReadsAndChangesTheLevel {
    let volume = fader();
    [volume goTo:0.6 motor:NO];
    XCTAssertEqualObjects(volume.accessibilityValue, @60);
    XCTAssertTrue([volume accessibilityPerformIncrement]);
    XCTAssertEqualObjects(volume.accessibilityValue, @65);
    volume.enabled = NO;
    XCTAssertFalse([volume accessibilityPerformDecrement]);
}

// MARK: - Bars

- (void)testBarsFollowAReadingAndFallAfterwards {
    let levels = LWLevels.new;
    let reading = [NSMutableArray<NSNumber *> new];
    for (NSUInteger band = 0; band < 64; band++) [reading addObject:band == 63 ? @1 : @0];
    [levels advanceTo:10 sounding:YES];
    XCTAssertTrue(levels.silent);
    [levels take:reading];
    [levels advanceTo:10.01 sounding:YES];
    XCTAssertEqual(levels->bands[LWBandCount - 1], 1);
    XCTAssertEqual(levels->bands[0], 0);
    XCTAssertFalse(levels.silent);
    [levels advanceTo:10.06 sounding:YES];
    XCTAssertEqualWithAccuracy(levels->bands[LWBandCount - 1], 0.87, 0.001);
    XCTAssertEqualWithAccuracy(levels->peaks[LWBandCount - 1], 0.975, 0.001);
    for (NSUInteger step = 1; step <= 30; step++) [levels advanceTo:10.06 + 0.1 * (double)step sounding:NO];
    XCTAssertTrue(levels.silent);
}

- (void)testReadingsThatComeTogetherAreShownOneByOne {
    let levels = LWLevels.new;
    for (NSNumber *level in @[@0.2, @0.4, @0.6, @0.8]) [levels take:@[level]];
    float seen = 0;
    for (NSUInteger step = 1; step <= 4; step++) {
        [levels advanceTo:(NSTimeInterval)step / 60 sounding:YES];
        XCTAssertGreaterThan(levels->bands[0], seen);
        seen = levels->bands[0];
    }
    XCTAssertEqualWithAccuracy(seen, 0.8, 0.001);
}

- (void)testSilenceForgetsWhatWaits {
    let levels = LWLevels.new;
    [levels take:@[@1]];
    [levels advanceTo:1 sounding:NO];
    [levels advanceTo:2 sounding:YES];
    XCTAssertTrue(levels.silent);
}

// MARK: - Modules

- (void)testAModuleTakesItsControlsAlong {
    let look = [[LWModuleLook alloc] initWithInk:NSColor.whiteColor phosphor:LWPhosphorBlue];
    let module = [[LWModule alloc] initWithLook:look name:@"Volume Kitchen" caption:@"ON" keyName:@"Kitchen" finish:LWKeyYellow fader:YES lamp:LWYellowLight];
    let before = module.key.area;
    module.place = CGPointMake(100, 40);
    XCTAssertTrue(CGRectEqualToRect(module.key.area, CGRectOffset(before, 100, 40)));
    XCTAssertEqual(module.controls.count, 3u);
}

/// Its recess and its slot lie on the lines of the large plate, without a rim around them.
- (void)testNoFrameSurroundsAModule {
    let look = [[LWModuleLook alloc] initWithInk:NSColor.whiteColor phosphor:LWPhosphorBlue];
    let module = [[LWModule alloc] initWithLook:look name:@"Volume Kitchen" caption:@"ON" keyName:@"Kitchen" finish:LWKeyYellow fader:YES lamp:LWYellowLight];
    XCTAssertEqual(CGRectGetMinX(module.text.area), LWRecessWall);
    XCTAssertEqual(CGRectGetMinY(module.text.area), LWRecessWall);
    XCTAssertEqual(CGRectGetMaxX(module.key.area), LWModuleSize.width - LWSlotWall);
}

- (void)testAModuleSaysWhatItsSpeakerDoes {
    let look = [[LWModuleLook alloc] initWithInk:NSColor.whiteColor phosphor:LWPhosphorBlue];
    let module = [[LWModule alloc] initWithLook:look name:@"Volume Kitchen" caption:@"ON" keyName:@"Kitchen" finish:LWKeyYellow fader:YES lamp:LWYellowLight];
    [module showName:@"Kitchen" detail:@"Sonos One" reason:nil lit:YES];
    XCTAssertEqualObjects(module.text.accessibilityLabel, @"Kitchen");
    XCTAssertEqualObjects(module.text.accessibilityValue, @"Sonos One");
    [module showOn:NO busy:YES];
    XCTAssertTrue(module.key.lamp.isLit);
    XCTAssertTrue(module.key.lamp.blinks);
    XCTAssertFalse(module.key.isLatched);
    [module showOn:YES busy:NO];
    XCTAssertTrue(module.key.lamp.isLit);
    XCTAssertFalse(module.key.lamp.blinks);
    XCTAssertTrue(module.key.isLatched);
}

/// The lamp says enough about a speaker, so its key goes without a caption.
- (void)testAKeyNeedsNoCaption {
    let look = [[LWModuleLook alloc] initWithInk:NSColor.whiteColor phosphor:LWPhosphorBlue];
    let module = [[LWModule alloc] initWithLook:look name:@"Volume Kitchen" caption:nil keyName:@"Kitchen" finish:LWKeyYellow fader:YES lamp:LWYellowLight];
    XCTAssertNil(module.key.caption);
    XCTAssertEqualObjects(module.key.accessibilityLabel, @"Kitchen");
    XCTAssertEqual(module.controls.count, 3u);
}

- (void)testANoticeWithoutAKeyIsOnlyADisplay {
    let look = [[LWModuleLook alloc] initWithInk:NSColor.whiteColor phosphor:LWPhosphorBlue];
    let module = [[LWModule alloc] initWithLook:look name:@"" caption:nil keyName:nil finish:LWKeyGray fader:NO lamp:LWWhiteLight];
    XCTAssertNil(module.key);
    XCTAssertNil(module.fader);
    XCTAssertEqual(module.controls.count, 1u);
}

@end
