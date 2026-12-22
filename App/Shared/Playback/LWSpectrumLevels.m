#import "LWSpectrumLevels.h"
#import "Macros.h"

// How far a peak mark sinks per second once nothing holds it up, as a share of the height. Slow enough
// that the mark still hangs over the beat that put it there when the eye goes looking for it.
static const CGFloat kPeakFallPerSecond = 0.5;

@implementation LWSpectrumLevels {
    /// A zero timestamp means the first frame has no preceding decay interval.
    NSTimeInterval _lastPeakUpdate;
    /// Mutable storage stays private to this display.
    NSMutableArray<NSNumber *> *_marks;
}

- (NSArray<NSNumber *> *)peaks { return _marks ?: @[]; }

+ (NSArray<NSNumber *> *)bands:(NSArray<NSNumber *> *)bands groupedInto:(NSUInteger)count {
    if (count == 0 || bands.count <= count) {
        return bands;
    }

    let grouped = [NSMutableArray arrayWithCapacity:count];
    for (NSUInteger index = 0; index < count; index++) {
        let from = (index * bands.count) / count;
        let upTo = MAX(((index + 1) * bands.count) / count, from + 1);

        var loudest = 0.0;
        for (NSUInteger band = from; band < upTo && band < bands.count; band++) {
            loudest = MAX(loudest, bands[band].doubleValue);
        }

        [grouped addObject:@(loudest)];
    }

    return grouped;
}

- (void)updateWithBands:(NSArray<NSNumber *> *)bands atTime:(NSTimeInterval)now {
    /// Decay depends on time between samples, independent of the decoder's buffer size.
    let elapsed = _lastPeakUpdate > 0 ? MAX(0, now - _lastPeakUpdate) : 0;
    _lastPeakUpdate = now;
    if (_marks.count != bands.count) {
        _marks = bands.mutableCopy;
    }
    let fall = kPeakFallPerSecond * elapsed;
    for (NSUInteger index = 0; index < bands.count; index++) {
        let level = MIN(MAX(bands[index].doubleValue, 0.0), 1.0);
        _marks[index] = @(MAX(level, _marks[index].doubleValue - fall));
    }
}

@end
