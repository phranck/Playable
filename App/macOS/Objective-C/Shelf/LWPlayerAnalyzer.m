//
//  LWPlayerAnalyzer.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWPlayerAnalyzer.h"
#import "LWShelfMotion.h"
#import "LWSpectrumLevels.h"
#import "Macros.h"

/// As many bars as the stream has bands, and the least room for one of them.
static const NSUInteger kMostBars = 64;
static const CGFloat kLeastSlot = 6;
/// How much of its room a bar fills.
static const CGFloat kBarShare = 0.75;
/// The height of a silent bar and of a mark, and how far a mark stays away from its bar.
static const CGFloat kRest = 2, kMark = 2, kMarkGap = 1.5;
static const CGFloat kBarOpacity = 0.7, kMarkOpacity = 0.95;
/// How much further than its room a bar from the middle would reach. Quiet passages stay visible that way.
static const CGFloat kMiddleReach = 1.3;
/// The time between two readings: 1,024 samples at 44,100 a second.
static const NSTimeInterval kReadingTime = 1024.0 / 44100;
/// How long readings are gathered that arrive together.
static const NSTimeInterval kGatherTime = 0.004;
static const NSTimeInterval kSinkTime = 0.25;
/// A way in points nobody sees.
static const CGFloat kStill = 0.1;

/// Leads a value of a layer through others, from what is seen now.
static void Move(CALayer *layer, NSString *key, NSArray<NSNumber *> *values, NSTimeInterval duration) {
    NSNumber *seen = [layer.presentationLayer ?: layer valueForKeyPath:key];
    [layer setValue:values.lastObject forKeyPath:key];
    var isStill = YES;
    for (NSNumber *value in values) isStill = isStill && (duration <= 0 || fabs(value.doubleValue - seen.doubleValue) < kStill);
    if (isStill) return [layer removeAnimationForKey:key];

    let move = [CAKeyframeAnimation animationWithKeyPath:key];
    move.values = [@[seen] arrayByAddingObjectsFromArray:values];
    move.duration = duration;
    [layer addAnimation:move forKey:key];
}

@implementation LWPlayerAnalyzer {
    CALayer *_row;
    NSArray<CALayer *> *_bars, *_marks;
    LWSpectrumLevels *_levels;
    /// What the bars show, one for each. Empty at rest.
    NSArray<NSNumber *> *_shown;
    NSMutableArray<NSArray<NSNumber *> *> *_waiting;
    /// The time in the sound up to which the marks fell, in seconds.
    NSTimeInterval _heard;
}

- (instancetype)initWithFrame:(NSRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;

    _ink = NSColor.whiteColor;
    _shown = @[];
    _bars = _marks = @[];
    _waiting = NSMutableArray.new;
    _levels = LWSpectrumLevels.new;
    _row = CALayer.layer;
    [self.layer addSublayer:_row];
    self.layer.cornerRadius = 8;
    self.accessibilityLabel = NSLocalizedString(@"Change Sound Bar Style", @"VoiceOver label of the analyzer in the player");
    [self tellStyle];
    [self arrange];
    return self;
}

- (void)setFrameSize:(NSSize)size {
    let isNew = !NSEqualSizes(size, self.frame.size);
    [super setFrameSize:size];
    if (isNew && _row) [self arrange];
}

- (void)viewDidChangeBackingProperties {
    [super viewDidChangeBackingProperties];
    [self arrange];
}

- (void)setInk:(NSColor *)ink {
    _ink = ink;
    LWShelfAtOnce(^{ [self color]; });
}

- (void)color {
    for (CALayer *bar in _bars) bar.backgroundColor = [self.ink colorWithAlphaComponent:kBarOpacity].CGColor;
    for (CALayer *mark in _marks) mark.backgroundColor = [self.ink colorWithAlphaComponent:kMarkOpacity].CGColor;
}

- (void)setStyle:(LWSpectrumStyle)style {
    if (style == _style) return;

    _style = style;
    LWShelfDissolve(_row, LWShelfFadeTime);
    [self arrange];
    [self tellStyle];
    NSAccessibilityPostNotification(self, NSAccessibilityValueChangedNotification);
}

- (BOOL)isFromTheMiddle { return self.style == LWSpectrumStyleFromTheMiddle; }

- (void)tellStyle {
    self.accessibilityValue = self.isFromTheMiddle ? NSLocalizedString(@"From the Middle", @"VoiceOver value of the analyzer in the player")
                                                   : NSLocalizedString(@"From the Bottom", @"VoiceOver value of the analyzer in the player");
}

// MARK: - Places

/// How many bars have enough room.
- (NSUInteger)room { return MIN(kMostBars, (NSUInteger)(NSWidth(self.bounds) / kLeastSlot)); }

/// Gives every bar its place and the height of its level. Nothing moves here.
- (void)arrange {
    if (_shown.count > self.room) _shown = [LWSpectrumLevels bands:_shown groupedInto:self.room];
    let count = _shown.count ?: self.room;
    LWShelfAtOnce(^{
        self->_row.frame = self.bounds;
        if (count != self->_bars.count) [self divideInto:count];
        let slot = NSWidth(self.bounds) / MAX(1U, count), scale = self.window.backingScaleFactor ?: 2;
        let width = MAX(1, round(slot * kBarShare * scale) / scale);
        for (NSUInteger i = 0; i < count; i++) {
            let left = round((i * slot + (slot - width) / 2) * scale) / scale;
            let bar = self->_bars[i], mark = self->_marks[i];
            bar.anchorPoint = CGPointMake(0, self.isFromTheMiddle ? 0.5 : 1);
            bar.position = CGPointMake(left, NSHeight(self.bounds) * (self.isFromTheMiddle ? 0.5 : 1));
            bar.bounds = CGRectMake(0, 0, width, NSHeight(bar.bounds));
            bar.cornerRadius = width / 2;
            mark.anchorPoint = CGPointZero;
            mark.position = CGPointMake(left, mark.position.y);
            mark.bounds = CGRectMake(0, 0, width, kMark);
            mark.cornerRadius = kMark / 2;
        }
    });
    [self play:@[_shown] peaks:@[_levels.peaks] in:0];
}

- (void)divideInto:(NSUInteger)count {
    let bars = [NSMutableArray<CALayer *> new], marks = [NSMutableArray<CALayer *> new];
    for (NSUInteger i = 0; i < count; i++) {
        [bars addObject:CALayer.layer];
        [marks addObject:CALayer.layer];
    }
    _bars = bars;
    _marks = marks;
    _row.sublayers = [bars arrayByAddingObjectsFromArray:marks];
    [self color];
}

// MARK: - The sound

- (NSArray<NSNumber *> *)heights {
    let heights = [NSMutableArray<NSNumber *> new];
    for (CALayer *bar in _bars) [heights addObject:@(bar.bounds.size.height)];
    return heights;
}

- (NSArray<NSNumber *> *)peaks {
    let peaks = [NSMutableArray<NSNumber *> new];
    for (CALayer *mark in _marks) [peaks addObject:@(mark.opacity > 0 ? NSHeight(self.bounds) - kMark - mark.position.y : 0)];
    return peaks;
}

- (CGFloat)heightOf:(CGFloat)level {
    let most = NSHeight(self.bounds);
    return MIN(most, MAX(kRest, level * most * (self.isFromTheMiddle ? kMiddleReach : 1)));
}

- (void)showLevels:(NSArray<NSNumber *> *)bands {
    if (!bands) {
        [_waiting removeAllObjects];
        [_levels updateWithBands:@[] atTime:0];
        _shown = @[];
        _heard = 0;
        return [self play:@[_shown] peaks:@[_shown] in:kSinkTime];
    }

    [_waiting addObject:bands];
    if (_waiting.count > 1) return;
    @weakify(self);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kGatherTime * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        @strongify(self);
        [self playWaiting];
    });
}

- (void)playWaiting {
    if (!_waiting.count || !self.room) return;

    let readings = [NSMutableArray<NSArray<NSNumber *> *> new], peaks = [NSMutableArray<NSArray<NSNumber *> *> new];
    for (NSArray<NSNumber *> *bands in _waiting) {
        let reading = [LWSpectrumLevels bands:bands groupedInto:self.room];
        _heard += kReadingTime;
        [_levels updateWithBands:reading atTime:_heard];
        [readings addObject:reading];
        [peaks addObject:_levels.peaks.copy];
    }
    [_waiting removeAllObjects];
    _shown = readings.lastObject;
    if (_shown.count != _bars.count) [self arrange];
    [self play:readings peaks:peaks in:readings.count * kReadingTime];
}

/// Leads bars and marks through readings with one level for each bar. A missing level is silence.
- (void)play:(NSArray<NSArray<NSNumber *> *> *)readings peaks:(NSArray<NSArray<NSNumber *> *> *)peaks in:(NSTimeInterval)duration {
    let most = NSHeight(self.bounds);
    LWShelfAtOnce(^{
        for (NSUInteger i = 0; i < self->_bars.count; i++) {
            let heights = [NSMutableArray<NSNumber *> new], places = [NSMutableArray<NSNumber *> new], opacities = [NSMutableArray<NSNumber *> new];
            for (NSUInteger step = 0; step < readings.count; step++) {
                let level = i < readings[step].count ? readings[step][i].doubleValue : 0;
                let peak = i < peaks[step].count ? peaks[step][i].doubleValue : 0;
                let height = [self heightOf:level], mark = MIN(peak * most, most - kMark);
                [heights addObject:@(height)];
                [places addObject:@(most - kMark - MAX(0, mark))];
                [opacities addObject:@(!self.isFromTheMiddle && mark >= height + kMarkGap)];
            }
            Move(self->_bars[i], @"bounds.size.height", heights, duration);
            Move(self->_marks[i], @"position.y", places, duration);
            Move(self->_marks[i], @"opacity", opacities, duration);
        }
    });
}

@end
