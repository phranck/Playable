//
//  LWLiveBars.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWLiveBars.h"
#import "LWShelfMotion.h"
#import "Macros.h"

static const NSUInteger kBars = 5;
static const CGFloat kBarWidth = 3, kBarGap = 3, kBarHeight = 26, kBarRadius = 2;
/// The lowest and the highest bar whilst swinging, as a part of the whole height.
static const CGFloat kLow = 0.25, kHigh = 0.95;
/// How far each bar is ahead, in seconds.
static const NSTimeInterval kOffsets[kBars] = {0, 0.4, 0.75, 0.2, 0.6};

@implementation LWLiveBars

+ (CGSize)size { return CGSizeMake(kBars * kBarWidth + (kBars - 1) * kBarGap, kBarHeight); }

- (instancetype)init {
    if (!(self = [super init])) return nil;

    self.bounds = (CGRect) {CGPointZero, LWLiveBars.size};
    for (NSUInteger i = 0; i < kBars; i++) {
        let bar = CALayer.layer;
        bar.frame = CGRectMake(i * (kBarWidth + kBarGap), 0, kBarWidth, kBarHeight);
        bar.cornerRadius = kBarRadius;
        [self addSublayer:bar];
    }
    [self showLevels:nil];
    return self;
}

- (CGColorRef)color { return self.sublayers.firstObject.backgroundColor; }

- (void)setColor:(CGColorRef)color {
    for (CALayer *bar in self.sublayers) bar.backgroundColor = color;
}

- (void)setSwinging:(BOOL)swinging {
    if (_swinging == swinging) return;

    _swinging = swinging;
    [self.sublayers enumerateObjectsUsingBlock:^(CALayer *bar, NSUInteger index, BOOL *stop) {
        [bar removeAnimationForKey:@"swing"];
        if (!swinging) return;

        let swing = [CAKeyframeAnimation animationWithKeyPath:@"transform.scale.y"];
        let ease = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
        swing.values = @[@(kLow), @(kHigh), @(kLow)];
        swing.timingFunctions = @[ease, ease];
        swing.duration = 1;
        swing.timeOffset = kOffsets[index];
        swing.repeatCount = HUGE_VALF;
        // The bars are small, so 30 pictures a second look the same and let the display rest.
        swing.preferredFrameRateRange = CAFrameRateRangeMake(15, 30, 30);
        [bar addAnimation:swing forKey:@"swing"];
    }];
}

- (void)showLevels:(NSArray<NSNumber *> *)bands {
    if (bands) self.swinging = NO;
    LWShelfAtOnce(^{
        [self.sublayers enumerateObjectsUsingBlock:^(CALayer *bar, NSUInteger index, BOOL *stop) {
            let first = index * bands.count / kBars, end = MAX(first + 1, (index + 1) * bands.count / kBars);
            var level = bands ? 0 : (kLow + kHigh) / 2;
            for (NSUInteger i = first; i < MIN(end, bands.count); i++) level = MAX(level, bands[i].doubleValue);
            bar.transform = CATransform3DMakeScale(1, MIN(1, MAX(kLow / 2, level)), 1);
        }];
    });
}

@end
