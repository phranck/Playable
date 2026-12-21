//
//  Created by Frank Gregor on 18/09/2026.
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWSpectrumView.h"

// The gap between two bars, as a share of what one bar gets. A tenth reads as a row of bars rather than
// as a solid block, without any of them becoming a hair.
static const CGFloat kBarSpacingShare = 0.1;

// How much further a band drawn from the middle reaches than half the row. Its two halves add up to
// more than the row is tall, so a loud passage fills it and is then held at its edges, which is what
// makes the quiet passages in between visible at all.
static const CGFloat kMiddleReachShare = 1.3;

// The narrowest room a bar is given before the row starts showing fewer of them. Sixteen bands in the
// width the player bar has come to six points each; in the strip beside the mini player they would come
// to three, which reads as a texture rather than as a row of bars.
static const CGFloat kMinimumBarSlot = 6.0;

// What a silent band still shows, in points, so the row stays a row rather than disappearing between
// two beats.
static const CGFloat kRestingHeight = 2.0;

// How far a peak mark sinks per second once nothing holds it up, as a share of the height. Slow enough
// that the mark still hangs over the beat that put it there when the eye goes looking for it.
static const CGFloat kPeakFallPerSecond = 0.5;

// How thick a peak mark is. The same as a bar at rest, so the two read as the same kind of thing.
static const CGFloat kPeakMarkHeight = 2.0;

// How far a mark has to stand clear of its own bar before it is drawn at all. Without this it rides on
// the bar whilst the band is rising and reads as a thickened top edge.
static const CGFloat kPeakMarkClearance = 1.5;

// The bars carry the reading and the marks sit above them, so the marks are the firmer of the two.
static const CGFloat kBarOpacity = 0.7;
static const CGFloat kPeakMarkOpacity = 0.95;

@interface LWSpectrumView ()
@property (nonatomic, strong) NSMutableArray<NSNumber *> *peaks;
@property (nonatomic, assign) NSTimeInterval lastPeakUpdate;
@end

@implementation LWSpectrumView

- (void)setTintColor:(NSColor *)tintColor {
    _tintColor = tintColor;

    [self setNeedsDisplay:YES];
}

- (void)setBarWidth:(CGFloat)barWidth {
    _barWidth = barWidth;

    [self setNeedsDisplay:YES];
}

- (void)setBands:(NSArray<NSNumber *> *)bands {
    _bands = [bands copy];

    [self updatePeaks];
    [self setNeedsDisplay:YES];
}

// MARK: - NSView

// Decoration whilst nobody wants its clicks, so one goes to whatever lies under it. Where a handler is
// set, the row takes them.
- (NSView *)hitTest:(NSPoint)point {
    return (self.clickHandler ? [super hitTest:point] : nil);
}

- (void)mouseDown:(NSEvent *)event {
}

- (void)mouseUp:(NSEvent *)event {
    if (self.clickHandler) {
        self.clickHandler();
    }
}

- (void)setStyle:(LWSpectrumStyle)style {
    _style = style;

    [self setNeedsDisplay:YES];
}

- (void)drawRect:(NSRect)dirtyRect {
    let bands = [self bandsThatFit];
    let count = bands.count;
    if (count == 0) {
        return;
    }

    let slot = NSWidth(self.bounds) / count;

    // A bar of its own width stands in the middle of its slot, so the row keeps its spread whilst the
    // bars themselves are as thin as they were asked to be.
    let width = (self.barWidth > 0.0 ? MIN(self.barWidth, slot) : slot * (1.0 - kBarSpacingShare));
    let radius = width / 2;
    let height = NSHeight(self.bounds);

    let ink = (self.tintColor ?: NSColor.controlTextColor);
    let barColor = [ink colorWithAlphaComponent:kBarOpacity];
    let markColor = [ink colorWithAlphaComponent:kPeakMarkOpacity];

    // From the middle a band reaches half as far in each direction, so a full deflection still fills the
    // row and the two ways of drawing it can be held against one another.
    let fromTheMiddle = (self.style == LWSpectrumStyleFromTheMiddle);
    let reach = (fromTheMiddle ? (height / 2) * kMiddleReachShare : height);
    let furthest = (fromTheMiddle ? height / 2 : height);

    for (NSUInteger index = 0; index < count; index++) {
        let left = NSMinX(self.bounds) + (index * slot) + ((slot - width) / 2);
        let level = MIN(MAX(bands[index].doubleValue, 0.0), 1.0);

        // Half a bar out of the middle, or a whole one off the floor, and never past the edge of the row.
        let barReach = MIN(MAX(level * reach, kRestingHeight / (fromTheMiddle ? 2 : 1)), furthest);
        let barHeight = (fromTheMiddle ? barReach * 2 : barReach);
        let barBottom = (fromTheMiddle ? NSMidY(self.bounds) - barReach : NSMinY(self.bounds));

        // Rounded by half its width, so a bar at rest is a dot rather than a sliver.
        [barColor setFill];
        let bar = NSMakeRect(left, barBottom, width, barHeight);
        [[NSBezierPath bezierPathWithRoundedRect:bar xRadius:radius yRadius:MIN(radius, barHeight / 2)] fill];

        // Only where the bands stand on the floor. A mark hanging over a band that reaches both ways has
        // to be drawn twice to make sense, and two marks over a short bar are more marks than bar.
        if (fromTheMiddle) {
            continue;
        }

        let peak = (index < self.peaks.count ? self.peaks[index].doubleValue : 0.0);
        let markReach = MIN(peak * reach, furthest - kPeakMarkHeight);
        if (markReach < barReach + kPeakMarkClearance) {
            continue;
        }

        [markColor setFill];
        let mark = NSMakeRect(left, NSMinY(self.bounds) + markReach, width, kPeakMarkHeight);
        [[NSBezierPath bezierPathWithRoundedRect:mark xRadius:radius yRadius:kPeakMarkHeight / 2] fill];
    }
}

// MARK: - API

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

// MARK: - Private

// The readings this row has room to draw, which is all of them wherever there is room.
- (NSArray<NSNumber *> *)bandsThatFit {
    let room = (NSUInteger)floor(NSWidth(self.bounds) / kMinimumBarSlot);

    return [LWSpectrumView bands:self.bands groupedInto:room];
}

// How long a mark hangs is a matter of what reads well rather than of what the sound is doing, so it is
// worked out here and not where the levels are measured. The fall goes by the clock rather than by the
// reading, because how often readings arrive follows from the size of the buffer the audio engine hands
// over, which is nothing to do with how a falling mark should look.
- (void)updatePeaks {
    let now = NSDate.timeIntervalSinceReferenceDate;
    let elapsed = (self.lastPeakUpdate > 0.0 ? now - self.lastPeakUpdate : 0.0);
    self.lastPeakUpdate = now;

    // Held against what is drawn rather than against what arrives, because a row showing eight bars of
    // sixteen readings has eight marks to let fall.
    let bands = [self bandsThatFit];

    if (self.peaks.count != bands.count) {
        self.peaks = [NSMutableArray arrayWithCapacity:bands.count];
        for (NSUInteger index = 0; index < bands.count; index++) {
            [self.peaks addObject:@(0.0)];
        }
    }

    let fall = kPeakFallPerSecond * elapsed;
    for (NSUInteger index = 0; index < bands.count; index++) {
        let level = MIN(MAX(bands[index].doubleValue, 0.0), 1.0);
        self.peaks[index] = @(MAX(level, self.peaks[index].doubleValue - fall));
    }
}

@end
