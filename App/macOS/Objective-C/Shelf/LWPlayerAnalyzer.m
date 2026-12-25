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
/// Lettering has a contrast of 4.5 to 1 on its ground. At this opacity a bar keeps 3 to 1 on every one of these grounds.
static const CGFloat kBarOpacity = 0.8, kMarkOpacity = 0.95;
/// How much further than its room a bar from the middle would reach. Quiet passages stay visible that way.
static const CGFloat kMiddleReach = 1.3;
/// How long readings are gathered that arrive together.
static const NSTimeInterval kGatherTime = 0.004;
static const NSTimeInterval kSinkTime = 0.25;
/// The width of a hidden mark. Every path needs the same parts, or Core Animation could not lead one into the next.
static const CGFloat kHidden = 0.01;

/// Leads a shape through others, from what is seen now.
static void Move(CAShapeLayer *shape, NSArray *paths, NSTimeInterval duration) {
    let seen = (__bridge id)(shape.presentationLayer ?: shape).path;
    shape.path = (__bridge CGPathRef)paths.lastObject;
    [shape removeAnimationForKey:@"path"];
    if (!seen || duration <= 0) return;

    let move = [CAKeyframeAnimation animationWithKeyPath:@"path"];
    move.values = [@[seen] arrayByAddingObjectsFromArray:paths];
    move.duration = duration;
    [shape addAnimation:move forKey:@"path"];
}

/// Adds a rectangle with round ends.
static void AddPill(CGMutablePathRef path, CGRect rect) {
    let radius = MIN(rect.size.width, rect.size.height) / 2;
    CGPathAddRoundedRect(path, NULL, rect, radius, radius);
}

@implementation LWPlayerAnalyzer {
    /// All bars are one shape and all marks another. Two motions are far less work than one for each of them.
    CALayer *_row;
    CAShapeLayer *_bars, *_marks;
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
    _readingTime = 1024.0 / 44100;
    _shown = @[];
    _waiting = NSMutableArray.new;
    _levels = LWSpectrumLevels.new;
    _row = CALayer.layer;
    [self.layer addSublayer:_row];
    _bars = CAShapeLayer.layer;
    [_row addSublayer:_bars];
    _marks = CAShapeLayer.layer;
    [_row addSublayer:_marks];
    [self color];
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
    _bars.fillColor = [self.ink colorWithAlphaComponent:kBarOpacity].CGColor;
    _marks.fillColor = [self.ink colorWithAlphaComponent:kMarkOpacity].CGColor;
}

- (void)setReadingTime:(NSTimeInterval)time {
    if (time > 0) _readingTime = time;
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

/// Shows the levels in a new size or style at once.
- (void)arrange {
    if (_shown.count > self.room) _shown = [LWSpectrumLevels bands:_shown groupedInto:self.room];
    LWShelfAtOnce(^{ self->_row.frame = self->_bars.frame = self->_marks.frame = self.bounds; });
    [self play:@[_shown] peaks:@[_levels.peaks] in:0];
}

// MARK: - The sound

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
    // Without room nobody sees them. Kept, they would hold up every later reading.
    if (!self.room) [_waiting removeAllObjects];
    if (!_waiting.count) return;

    let readings = [NSMutableArray<NSArray<NSNumber *> *> new], peaks = [NSMutableArray<NSArray<NSNumber *> *> new];
    for (NSArray<NSNumber *> *bands in _waiting) {
        let reading = [LWSpectrumLevels bands:bands groupedInto:self.room];
        _heard += self.readingTime;
        [_levels updateWithBands:reading atTime:_heard];
        [readings addObject:reading];
        [peaks addObject:_levels.peaks.copy];
    }
    [_waiting removeAllObjects];
    _shown = readings.lastObject;
    [self play:readings peaks:peaks in:readings.count * self.readingTime];
}

/// Leads bars and marks through readings with one level for each bar. A missing level is silence.
- (void)play:(NSArray<NSArray<NSNumber *> *> *)readings peaks:(NSArray<NSArray<NSNumber *> *> *)peaks in:(NSTimeInterval)duration {
    let count = readings.lastObject.count ?: self.room;
    let isDivided = count == _heights.count;
    let bars = NSMutableArray.new, marks = NSMutableArray.new;
    for (NSUInteger step = 0; step < readings.count; step++) {
        [self measure:readings[step] peaks:peaks[step] count:count];
        [bars addObject:self.pathOfBars];
        [marks addObject:self.pathOfMarks];
    }
    LWShelfAtOnce(^{
        Move(self->_bars, bars, isDivided ? duration : 0);
        Move(self->_marks, marks, isDivided ? duration : 0);
    });
}

/// Turns levels into heights in points.
- (void)measure:(NSArray<NSNumber *> *)levels peaks:(NSArray<NSNumber *> *)peaks count:(NSUInteger)count {
    let heights = [NSMutableArray<NSNumber *> new], places = [NSMutableArray<NSNumber *> new];
    let most = NSHeight(self.bounds);
    for (NSUInteger i = 0; i < count; i++) {
        let height = [self heightOf:i < levels.count ? levels[i].doubleValue : 0];
        let place = MIN(i < peaks.count ? peaks[i].doubleValue * most : 0, most - kMark);
        [heights addObject:@(height)];
        [places addObject:@(!self.isFromTheMiddle && place >= height + kMarkGap ? place : 0)];
    }
    _heights = heights;
    _peaks = places;
}

/// Where a bar stands from left to right, on whole pixels.
- (CGRect)columnOf:(NSUInteger)index {
    let slot = NSWidth(self.bounds) / _heights.count, scale = self.window.backingScaleFactor ?: 2;
    let width = MAX(1, round(slot * kBarShare * scale) / scale);
    return CGRectMake(round((index * slot + (slot - width) / 2) * scale) / scale, 0, width, NSHeight(self.bounds));
}

- (id)pathOfBars {
    let path = CGPathCreateMutable();
    for (NSUInteger i = 0; i < _heights.count; i++) {
        var bar = [self columnOf:i];
        let free = bar.size.height - _heights[i].doubleValue;
        bar.origin.y = self.isFromTheMiddle ? free / 2 : free;
        bar.size.height -= free;
        AddPill(path, bar);
    }
    return (__bridge_transfer id)path;
}

- (id)pathOfMarks {
    let path = CGPathCreateMutable();
    for (NSUInteger i = 0; i < _peaks.count; i++) {
        var mark = [self columnOf:i];
        let place = _peaks[i].doubleValue;
        mark.origin.y = mark.size.height - kMark - (place > 0 ? place : _heights[i].doubleValue);
        mark.size.height = kMark;
        if (place <= 0) mark = CGRectMake(CGRectGetMidX(mark), mark.origin.y, kHidden, kMark);
        // Round ends would not be seen at this height, but cost most of the work for the marks.
        CGPathAddRect(path, NULL, mark);
    }
    return (__bridge_transfer id)path;
}

@end
