//
//  LWPlayerAnalyzerTests.m
//  The analyzer of the large player: its bars, its marks and its two styles.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <XCTest/XCTest.h>

#import "LWPlayerAnalyzer.h"
#import "Macros.h"

/// Bands that are all equally loud, as many as the stream delivers.
static NSArray<NSNumber *> *Bands(double level) {
    let bands = [NSMutableArray<NSNumber *> new];
    while (bands.count < 64) [bands addObject:@(level)];
    return bands;
}

@interface LWPlayerAnalyzerTests : XCTestCase
@property (nonatomic, strong) LWPlayerAnalyzer *analyzer;
@end

@implementation LWPlayerAnalyzerTests

- (void)setUp {
    self.analyzer = LWPlayerAnalyzer.new;
    self.analyzer.frame = NSMakeRect(0, 0, 452, 50);
}

/// Readings are gathered for a moment, because they arrive several at a time.
- (void)wait { [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]]; }

- (void)testItRestsUntilSomethingIsHeard {
    XCTAssertEqual(self.analyzer.heights.count, 64U);
    XCTAssertEqualObjects([NSSet setWithArray:self.analyzer.heights], [NSSet setWithObject:@2]);
    XCTAssertEqualObjects([NSSet setWithArray:self.analyzer.peaks], [NSSet setWithObject:@0]);
}

- (void)testEveryBandHasItsBarFromLowToHigh {
    let bands = [NSMutableArray<NSNumber *> new];
    for (NSUInteger i = 0; i < 64; i++) [bands addObject:@(i / 63.0)];
    [self.analyzer showLevels:bands];
    [self wait];
    XCTAssertEqual(self.analyzer.heights.firstObject.doubleValue, 2, @"A silent band still shows its foot");
    XCTAssertEqualWithAccuracy(self.analyzer.heights[32].doubleValue, 50 * 32 / 63.0, 0.01);
    XCTAssertEqual(self.analyzer.heights.lastObject.doubleValue, 50);
}

- (void)testANarrowOneShowsFewerBarsAndLosesNoPeak {
    [self.analyzer setFrameSize:NSMakeSize(120, 50)];
    XCTAssertEqual(self.analyzer.heights.count, 20U);
    let bands = Bands(0).mutableCopy;
    bands[63] = @1;
    [self.analyzer showLevels:bands];
    [self wait];
    XCTAssertEqual(self.analyzer.heights.count, 20U);
    XCTAssertEqual(self.analyzer.heights.lastObject.doubleValue, 50);
}

- (void)testAMarkStaysAboveABarThatFell {
    [self.analyzer showLevels:Bands(0.8)];
    [self.analyzer showLevels:Bands(0.2)];
    [self wait];
    XCTAssertEqualWithAccuracy(self.analyzer.heights[5].doubleValue, 10, 0.01);
    XCTAssertGreaterThan(self.analyzer.peaks[5].doubleValue, 38, @"The first of two readings that arrive together counts as well");
    XCTAssertLessThan(self.analyzer.peaks[5].doubleValue, 40);
}

- (void)testAMarkHidesWhereItWouldTouchItsBar {
    [self.analyzer showLevels:Bands(0.8)];
    [self wait];
    XCTAssertEqual(self.analyzer.peaks[5].doubleValue, 0);
}

- (void)testBarsFromTheMiddleReachFurtherAndHaveNoMarks {
    self.analyzer.style = LWSpectrumStyleFromTheMiddle;
    [self.analyzer showLevels:Bands(1)];
    [self.analyzer showLevels:Bands(0.5)];
    [self wait];
    XCTAssertEqualWithAccuracy(self.analyzer.heights[5].doubleValue, 32.5, 0.01);
    XCTAssertEqualObjects([NSSet setWithArray:self.analyzer.peaks], [NSSet setWithObject:@0]);
}

- (void)testWithoutLevelsItRestsAtOnceAndForgetsWhatWasWaiting {
    [self.analyzer showLevels:Bands(0.8)];
    [self wait];
    [self.analyzer showLevels:Bands(0.9)];
    [self.analyzer showLevels:nil];
    XCTAssertEqual(self.analyzer.heights[5].doubleValue, 2);
    [self wait];
    XCTAssertEqual(self.analyzer.heights[5].doubleValue, 2);
    XCTAssertEqual(self.analyzer.peaks[5].doubleValue, 0);
}

- (void)testItKeepsItsLevelsInAnotherSizeAndStyle {
    [self.analyzer showLevels:Bands(0.5)];
    [self wait];
    [self.analyzer setFrameSize:NSMakeSize(452, 100)];
    XCTAssertEqual(self.analyzer.heights[5].doubleValue, 50);
    self.analyzer.style = LWSpectrumStyleFromTheMiddle;
    XCTAssertEqual(self.analyzer.heights[5].doubleValue, 65);
}

- (void)testVoiceOverKnowsItsStyle {
    XCTAssertEqualObjects(self.analyzer.accessibilityRole, NSAccessibilityButtonRole);
    XCTAssertGreaterThan(self.analyzer.accessibilityLabel.length, 0U);
    NSString *before = self.analyzer.accessibilityValue;
    XCTAssertGreaterThan(before.length, 0U);
    self.analyzer.style = LWSpectrumStyleFromTheMiddle;
    XCTAssertNotEqualObjects(self.analyzer.accessibilityValue, before);
}

@end
