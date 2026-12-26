//
//  LWReadout.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWReadout.h"
#import "LWSpectrumLevels.h"

/// How far marks and bars fall in a second. A mark sinks as in `LWSpectrumLevels`, from the moment nothing holds it up.
static const float LWPeakFall = 0.5f, LWBandFall = 2.6f;
/// The longest step the bars fall at once, after a pause of the clock, and the level below which nothing is left to show.
static const NSTimeInterval LWLongestStep = 0.1;
static const float LWSilence = 0.02f;
/// How many readings the stream hands over at once.
enum { LWReadingsAtOnce = 4 };

@implementation LWLevels {
    NSMutableArray<NSArray<NSNumber *> *> *_waiting;
    NSTimeInterval _last;
}

- (instancetype)init {
    if (!(self = [super init])) return nil;
    _waiting = [NSMutableArray array];
    _silent = YES;
    return self;
}

- (void)take:(NSArray<NSNumber *> *)reading { [_waiting addObject:[LWSpectrumLevels bands:reading groupedInto:LWBandCount]]; }

- (void)advanceTo:(NSTimeInterval)now sounding:(BOOL)sounding {
    float step = (float)MIN(MAX(now - _last, 0), LWLongestStep);
    _last = now;
    if (!sounding) [_waiting removeAllObjects];
    for (NSUInteger band = 0; band < LWBandCount; band++) {
        bands[band] = MAX(bands[band] - LWBandFall * step, 0);
        peaks[band] = MAX(peaks[band] - LWPeakFall * step, 0);
    }
    // One reading for each picture, or more of them where they would pile up.
    NSUInteger due = (_waiting.count + LWReadingsAtOnce - 1) / LWReadingsAtOnce;
    for (NSUInteger index = 0; index < due; index++) {
        NSArray<NSNumber *> *reading = _waiting[index];
        for (NSUInteger band = 0; band < MIN(reading.count, (NSUInteger)LWBandCount); band++) bands[band] = MAX(bands[band], MIN(reading[band].floatValue, 1));
    }
    [_waiting removeObjectsInRange:NSMakeRange(0, due)];
    _silent = YES;
    for (NSUInteger band = 0; band < LWBandCount; band++) {
        peaks[band] = MAX(peaks[band], bands[band]);
        if (peaks[band] >= LWSilence) _silent = NO;
    }
}

@end

/// How fast a long text runs, in dots a second, how long it rests at its beginning, and the gap before it comes again.
static const double LWRun = 22, LWRest = 2.5;
static const NSInteger LWGap = 30;

@implementation LWLine {
    CALayer *_text;
    NSInteger _length;
    LWFace _face;
    BOOL _down;
    NSString *_shown, *_light;
}

+ (instancetype)lineAtColumn:(NSInteger)column row:(NSInteger)row length:(NSInteger)length face:(LWFace)face down:(BOOL)down {
    LWLine *line = [self layer];
    NSInteger height = [LWDotPicture rowsOfFace:face];
    line.anchorPoint = CGPointZero;
    line.frame = down ? CGRectMake(column, row, height, length) : CGRectMake(column, row, length, height);
    line.masksToBounds = YES;
    line->_length = length;
    line->_face = face;
    line->_down = down;
    return line;
}

- (void)show:(NSString *)text tone:(LWTone)tone phosphor:(LWPhosphor)phosphor alignment:(LWTextAlignment)alignment still:(BOOL)still {
    NSString *key = [NSString stringWithFormat:@"%@|%ld|%d", text, (long)alignment, still], *light = [NSString stringWithFormat:@"%ld|%ld", (long)tone, (long)phosphor];
    BOOL same = [key isEqualToString:_shown];
    if (same && [light isEqualToString:_light]) return;
    _shown = key;
    _light = light;
    NSInteger columns = [LWDotPicture columnsOfText:text face:_face], height = [LWDotPicture rowsOfFace:_face];
    BOOL runs = columns > _length && !still;
    if (columns > _length && still) {
        text = [LWDotPicture cutText:text toColumns:_length face:_face];
        columns = [LWDotPicture columnsOfText:text face:_face];
    }
    NSInteger loop = columns + LWGap, width = runs ? loop + columns : MAX(columns, 1);
    LWDotPicture *picture = [[LWDotPicture alloc] initWithColumns:width rows:height phosphor:phosphor];
    [picture write:text column:0 row:0 face:_face tone:tone];
    if (runs) [picture write:text column:loop row:0 face:_face tone:tone];
    if (_down) picture = picture.turned;
    // The same text in another light runs on where it is.
    if (same) { LWWithoutAnimation(^{ self->_text.contents = picture.image; }); return; }
    LWWithoutAnimation(^{
        [self->_text removeFromSuperlayer];
        NSInteger start = runs || alignment == LWTextLeft ? 0 : alignment == LWTextRight ? self->_length - columns : (self->_length - columns) / 2;
        self->_text = [LWDotField pictureLayerAtColumn:self->_down ? 0 : start row:self->_down ? start : 0 columns:picture.columns rows:picture.rows];
        self->_text.contents = picture.image;
        [self addSublayer:self->_text];
    });
    if (!runs) return;
    // Whole dots only, or the lattice would cut the letters: one value for each step, first resting. Hebrew and Arabic are read from
    // the right end, so they run the other way.
    BOOL back = LWRunsFromTheRight(text);
    NSMutableArray *values = [NSMutableArray array], *times = [NSMutableArray array];
    double length = LWRest + loop / LWRun;
    for (NSInteger step = 0; step <= loop; step++) {
        [values addObject:@(back ? step - loop - columns + _length : -step)];
        [times addObject:@(step ? (LWRest + (step - 1) / LWRun) / length : 0)];
    }
    [times addObject:@1];
    CAKeyframeAnimation *run = [CAKeyframeAnimation animationWithKeyPath:_down ? @"position.y" : @"position.x"];
    run.values = values;
    run.keyTimes = times;
    run.calculationMode = kCAAnimationDiscrete;
    run.duration = length;
    run.repeatCount = HUGE_VALF;
    run.removedOnCompletion = NO;
    [_text addAnimation:run forKey:@"run"];
}

@end

/// How the bars look, as Podlive's `LWSpectrumView` draws them: how far a bar from the middle reaches beyond its half, how
/// strong bars and marks are, and how many dots a mark has to stand clear of its bar.
static const float LWMiddleReach = 1.3f, LWBarStrength = 0.7f, LWMarkStrength = 0.95f;
enum { LWMarkClearance = 1 };

/// The strength at the outer end of a bar. Because unlit dots shine a little as well, this gives 60 % of the light at its root.
static const float LWBarEnd = 0.32f;

/// Lights one row of a bar, `step` rows away from its root. The light fades evenly towards the outer end.
static void LWLightBar(LWDotPicture *picture, NSInteger column, NSInteger row, NSInteger step, NSInteger reach) {
    float share = reach > 1 ? (float)step / (reach - 1) : 0;
    [picture lightColumn:column row:row width:3 height:1 tone:LWToneBright strength:LWBarStrength + (LWBarEnd - LWBarStrength) * share];
}

/// Marks stand over bars from the floor only. Over bars that grow both ways there are none, as in Podlive.
void LWDrawBars(LWDotPicture *picture, LWLevels *levels, NSInteger bars, NSInteger left, NSInteger top, NSInteger rows, BOOL fromTheMiddle) {
    NSInteger share = LWBandCount / bars, bottom = top + rows;
    for (NSInteger bar = 0; bar < bars; bar++) {
        float level = 0, peak = 0;
        for (NSInteger band = bar * share; band < (bar + 1) * share; band++) {
            level = MAX(level, levels->bands[band]);
            peak = MAX(peak, levels->peaks[band]);
        }
        NSInteger column = left + bar * 4;
        if (fromTheMiddle) {
            NSInteger half = rows / 2, reach = MIN(MAX(lroundf(level * LWMiddleReach * half), 1), half);
            for (NSInteger step = 0; step < reach; step++) {
                LWLightBar(picture, column, top + half - 1 - step, step, reach);
                LWLightBar(picture, column, top + half + step, step, reach);
            }
            continue;
        }
        NSInteger reach = MIN(MAX(lroundf(level * rows), 1), rows), mark = MIN(lroundf(peak * rows), rows - 1);
        for (NSInteger step = 0; step < reach; step++) LWLightBar(picture, column, bottom - 1 - step, step, reach);
        if (mark >= reach + LWMarkClearance) [picture lightColumn:column row:bottom - mark - 1 width:3 height:1 tone:LWToneBright strength:LWMarkStrength];
    }
}

void LWGlowOver(CALayer *display) {
    if (NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion) return;
    CATransition *passage = [CATransition animation];
    passage.duration = LWGlowDuration;
    [display addAnimation:passage forKey:@"glow"];
}

CALayer *LWStretched(CGFloat side, void (^draw)(CGContextRef, CGRect)) {
    CGRect bounds = CGRectMake(0, 0, side, side);
    CALayer *layer = LWLayer(bounds);
    LWDrawLayer(layer, ^(CGContextRef context) { draw(context, bounds); });
    layer.contentsCenter = CGRectMake(0.5 - 1 / side, 0.5 - 1 / side, 2 / side, 2 / side);
    return layer;
}

/// The metal of a wall from its side in the shade to its side in the light.
static NSArray<NSColor *> *LWWallColors(void) {
    return @[LWHex(0x2A2C2E, 1), LWHex(0x4C4F52, 1), LWHex(0x6E7276, 1), LWHex(0x8E9296, 1)];
}

void LWDrawRecess(CGContextRef context, CGRect display, CGFloat corner) {
    CGRect rect = CGRectInset(display, -LWRecessWall, -LWRecessWall);
    CGPathRef edge = LWRounded(rect, corner + LWRecessWall);
    LWGradient(context, edge, LWWallColors(), @[@0.1, @0.4, @0.62, @0.95], rect.origin, CGPointMake(CGRectGetMaxX(rect), CGRectGetMaxY(rect)));
    LWInnerShadow(context, edge, LWBlack(0.45), 0.5, 0.5, 0.85);
}

void LWDrawRaisedEdge(CGContextRef context, CGRect plate, CGFloat corner, CGFloat wall) {
    CGRect face = CGRectInset(plate, wall, wall);
    CGPathRef edge = LWRounded(plate, corner);
    void (^clipBeside)(CGRect) = ^(CGRect inside) {
        CGContextAddRect(context, CGRectInset(plate, -1, -1));
        CGContextAddPath(context, LWRounded(inside, corner - wall));
        CGContextEOClip(context);
    };
    // The line of light lies on the face, along the lit wall.
    CGContextSaveGState(context);
    clipBeside(CGRectOffset(face, 0.75, 1));
    LWFill(context, LWRounded(face, corner - wall), LWWhite(LWGlint));
    CGContextRestoreGState(context);
    CGContextSaveGState(context);
    clipBeside(face);
    LWGradient(context, edge, LWWallColors().reverseObjectEnumerator.allObjects, @[@0.05, @0.38, @0.6, @0.9], plate.origin, CGPointMake(CGRectGetMaxX(plate), CGRectGetMaxY(plate)));
    LWInnerShadow(context, edge, LWBlack(0.45), -0.75, -1, 1.5);
    CGContextRestoreGState(context);
}

CALayer *LWDisplayShade(CGFloat corner) {
    return LWStretched(64, ^(CGContextRef context, CGRect bounds) {
        CGPathRef glass = LWRounded(bounds, corner);
        LWInnerShadow(context, glass, LWBlack(0.75), 3, 5, 7);
        LWInnerShadow(context, glass, LWBlack(0.6), 1, 2, 2);
    });
}

CALayer *LWDisplayFrame(CGFloat corner) {
    return LWStretched(48, ^(CGContextRef context, CGRect bounds) {
        CGRect display = CGRectInset(bounds, LWFrameRoom, LWFrameRoom);
        LWDrawRecess(context, display, corner);
        LWDrawDisplayFrame(context, display, corner);
    });
}
