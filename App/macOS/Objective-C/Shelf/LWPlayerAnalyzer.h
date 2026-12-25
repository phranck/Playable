//
//  LWPlayerAnalyzer.h
//  The bars that show how loud each pitch is.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWShelfHotspot.h"
#import "NSUserDefaults+Playback.h"

NS_ASSUME_NONNULL_BEGIN

/**
 A row of bars from low on the left to high on the right, each with a mark that falls slowly from its last peak.

 Core Animation moves everything, so nothing is drawn between two deliveries. Pressing it is left to its `action`.
 It fills whatever size it gets and knows nothing about who delivers the levels.
 */
@interface LWPlayerAnalyzer : LWShelfHotspot

/// The color of the bars and marks. White until told otherwise.
@property (nonatomic, strong) NSColor *ink;

/// Whether the bars stand on the floor or grow from the middle. From the middle they have no marks. From the floor at first.
@property (nonatomic) LWSpectrumStyle style;

/// The time between two readings, in seconds. Ignored unless above `0`. That of 1,024 samples at 44,100 a second at first.
@property (nonatomic) NSTimeInterval readingTime;

/// How high each bar is as soon as its motion ends, in points.
@property (nonatomic, readonly) NSArray<NSNumber *> *heights;

/// How high the mark of each bar stands as soon as its motion ends, in points. `0` where it is hidden.
@property (nonatomic, readonly) NSArray<NSNumber *> *peaks;

/**
 Shows the loudness.

 The stream measures several times for each delivery. Readings that arrive together are played one after another,
 each for the time it was measured in.

 @param bands From low to high, each from 0 to 1, or `nil` to let everything sink and rest.
 */
- (void)showLevels:(nullable NSArray<NSNumber *> *)bands;

@end

NS_ASSUME_NONNULL_END
