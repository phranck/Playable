//
//  Created by Frank Gregor on 18/09/2026.
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWSpectrumView.h"
#import "LWSpectrumLevels.h"

// The gap between two bars, as a share of what one bar gets. A tenth reads as a row of bars rather than
// as a solid block, without any of them becoming a hair.
static const CGFloat kBarSpacingShare = 0.1;

// The narrowest room a bar is given before the row starts showing fewer of them. Sixteen bands in the
// width the player bar has come to six points each; in the strip beside the mini player they would come
// to three, which reads as a texture rather than as a row of bars.
static const CGFloat kMinimumBarSlot = 6.0;

// What a silent band still shows, in points, so the row stays a row rather than disappearing between
// two beats.
static const CGFloat kRestingHeight = 2.0;

// How thick a peak mark is. The same as a bar at rest, so the two read as the same kind of thing.
static const CGFloat kPeakMarkHeight = 2.0;

// How far a mark has to stand clear of its own bar before it is drawn at all. Without this it rides on
// the bar whilst the band is rising and reads as a thickened top edge.
static const CGFloat kPeakMarkClearance = 1.5;

// The bars carry the reading and the marks sit above them, so the marks are the firmer of the two.
static const CGFloat kBarOpacity = 0.7;
static const CGFloat kPeakMarkOpacity = 0.95;

@interface LWSpectrumView ()
/// Per-view history follows the number of bars this row has room for.
@property (nonatomic, strong) LWSpectrumLevels *levels;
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

    if (!self.levels) self.levels = LWSpectrumLevels.new;
    [self.levels updateWithBands:self.bandsThatFit atTime:NSDate.timeIntervalSinceReferenceDate];
    [self setNeedsDisplay:YES];
}

// MARK: - NSView

- (NSView *)hitTest:(NSPoint)point { return nil; }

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

    for (NSUInteger index = 0; index < count; index++) {
        let left = NSMinX(self.bounds) + (index * slot) + ((slot - width) / 2);
        let level = MIN(MAX(bands[index].doubleValue, 0.0), 1.0);

        let barHeight = MIN(MAX(level * height, kRestingHeight), height);

        // Rounded by half its width, so a bar at rest is a dot rather than a sliver.
        [barColor setFill];
        let bar = NSMakeRect(left, NSMinY(self.bounds), width, barHeight);
        [[NSBezierPath bezierPathWithRoundedRect:bar xRadius:radius yRadius:MIN(radius, barHeight / 2)] fill];

        let peak = (index < self.levels.peaks.count ? self.levels.peaks[index].doubleValue : 0.0);
        let markReach = MIN(peak * height, height - kPeakMarkHeight);
        if (markReach < barHeight + kPeakMarkClearance) {
            continue;
        }

        [markColor setFill];
        let mark = NSMakeRect(left, NSMinY(self.bounds) + markReach, width, kPeakMarkHeight);
        [[NSBezierPath bezierPathWithRoundedRect:mark xRadius:radius yRadius:kPeakMarkHeight / 2] fill];
    }
}

// MARK: - API

+ (NSArray<NSNumber *> *)bands:(NSArray<NSNumber *> *)bands groupedInto:(NSUInteger)count {
    return [LWSpectrumLevels bands:bands groupedInto:count];
}

// MARK: - Private

// The readings this row has room to draw, which is all of them wherever there is room.
- (NSArray<NSNumber *> *)bandsThatFit {
    let room = (NSUInteger)floor(NSWidth(self.bounds) / kMinimumBarSlot);

    return [LWSpectrumView bands:self.bands groupedInto:room];
}

@end
