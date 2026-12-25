//
//  LWPlayerAnalyzerTests.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <XCTest/XCTest.h>
#import "LWPlayerAnalyzer.h"
#import "LWSpectrumLevels.h"
#import "LWSpectrumView.h"
#import "Macros.h"

static NSArray<NSNumber *> *Bands(double level) {
    let bands = [NSMutableArray<NSNumber *> new];
    for (NSUInteger i = 0; i < 64; i++) [bands addObject:@(level)];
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

/// The lowest and the highest line of the first bar without its mark, from the upper edge.
- (NSRange)linesOfFirstBar {
    let picture = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:452 pixelsHigh:50 bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES
                                                            isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
    [self.analyzer.row cacheDisplayInRect:self.analyzer.row.bounds toBitmapImageRep:picture];
    let lines = NSMutableIndexSet.new;
    for (NSInteger y = 0; y < 50; y++) {
        let alpha = [picture colorAtX:3 y:y].alphaComponent;
        if (alpha > 0.4 && alpha < 0.8) [lines addIndex:(NSUInteger)y];
    }
    return lines.count ? NSMakeRange(lines.firstIndex, lines.lastIndex - lines.firstIndex + 1) : NSMakeRange(NSNotFound, 0);
}

- (void)testItsBarsStandOnTheFloorOrGrowFromTheMiddle {
    [self.analyzer showLevels:Bands(0.5)];
    let floor = self.linesOfFirstBar;
    XCTAssertEqualWithAccuracy(floor.length, 25, 1);
    XCTAssertEqual(NSMaxRange(floor), 50U);

    self.analyzer.style = LWSpectrumStyleFromTheMiddle;
    let middle = self.linesOfFirstBar;
    XCTAssertEqualWithAccuracy(middle.length, 32.5, 1.5, @"They reach further, so quiet passages stay visible");
    XCTAssertEqualWithAccuracy(middle.location + middle.length / 2.0, 25, 1);
}

- (void)testItRestsWithoutLevelsAndForgetsItsPeaks {
    XCTAssertEqualObjects(self.analyzer.row.bands, Bands(0));
    [self.analyzer showLevels:Bands(0.8)];
    [self.analyzer showLevels:nil];
    XCTAssertEqualObjects(self.analyzer.row.bands, Bands(0));
    LWSpectrumLevels *levels = [self.analyzer.row valueForKey:@"levels"];
    XCTAssertEqualObjects([NSSet setWithArray:levels.peaks], [NSSet setWithObject:@0]);
}

- (void)testAPressReachesItAndNotItsBars {
    let around = [[NSView alloc] initWithFrame:self.analyzer.frame];
    [around addSubview:self.analyzer];
    XCTAssertEqual([around hitTest:NSMakePoint(100, 20)], self.analyzer);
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
