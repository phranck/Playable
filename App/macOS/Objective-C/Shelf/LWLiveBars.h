//
//  LWLiveBars.h
//  The five bars of a broadcast.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

/// Five bars that stand still, swing by themselves or follow a sound. Core Animation swings them without the app.
@interface LWLiveBars : CALayer

/// The size of all bars together, in points.
@property (class, nonatomic, readonly) CGSize size;

/// The color of the bars.
@property (nonatomic, nullable) CGColorRef color;

/// Whether the bars swing by themselves. Ends as soon as levels arrive.
@property (nonatomic, getter=isSwinging) BOOL swinging;

/**
 Shows the loudness of a sound.

 @param bands From low to high, each from 0 to 1, or `nil` for bars that stand still.
 */
- (void)showLevels:(nullable NSArray<NSNumber *> *)bands;

@end

NS_ASSUME_NONNULL_END
