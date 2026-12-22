#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Peak memory belongs to a single display because different widths group different frequencies.
@interface LWSpectrumLevels : NSObject
/// Normalized high water marks in display order. Empty until the first reading.
@property (nonatomic, readonly) NSArray<NSNumber *> *peaks;
/**
 Groups adjacent FFT bands without averaging away narrow peaks.
 @param bands Normalized readings in frequency order.
 @param count Available slots. Zero leaves the input unchanged.
 @returns The loudest reading in each group.
 */
+ (NSArray<NSNumber *> *)bands:(NSArray<NSNumber *> *)bands groupedInto:(NSUInteger)count;
/**
 Advances the falling marks once per frame. A change of width resets the old grouping.
 @param bands Grouped display readings, or an empty array to reset.
 @param now Current time in seconds on the same clock as the preceding reading.
 */
- (void)updateWithBands:(NSArray<NSNumber *> *)bands atTime:(NSTimeInterval)now;
@end

NS_ASSUME_NONNULL_END
