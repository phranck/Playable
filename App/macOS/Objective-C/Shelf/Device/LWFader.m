//
//  LWFader.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWFader.h"

/// The round cap, and the slot it rides in.
static const CGFloat LWCapSize = 17, LWSlotHeight = 4;
/// The length of a tick. The scale stands on the slot, and the cap rides over it.
static const CGFloat LWTickHeight = 4;
/// The room around the cap for its shadow.
static const CGFloat LWCapRoom = 10;
/// How far beside its middle a hand still takes hold of the cap.
static const CGFloat LWReach = 12;
/// The time the motor takes from one end to the other. It runs at one speed.
static const CFTimeInterval LWMotorTime = 1.1;
/// The step of a key, in hundredths.
static const NSInteger LWFaderStep = 5;

/// The parts of the scale.
static const NSInteger LWScaleParts = 10;

/// The way of the cap's middle in an area of a width: the longest that keeps the cap within the slot and puts all ticks on whole pixels, equally far apart.
static CGFloat LWCapTravel(CGFloat width, CGFloat inset) {
    return floor((width - 2 * inset - LWCapSize) / LWScaleParts * 2) / 2 * LWScaleParts;
}

void LWDrawFaderSlot(CGContextRef context, CGRect area, CGFloat inset, NSColor *ink) {
    CGFloat middle = CGRectGetMidY(area), travel = LWCapTravel(area.size.width, inset), left = CGRectGetMidX(area) - travel / 2;
    for (NSInteger tick = 0; tick <= LWScaleParts; tick++) {
        CGFloat x = left + tick * travel / LWScaleParts - 0.5;
        LWFill(context, LWRounded(CGRectMake(x, middle - LWSlotHeight / 2 - LWTickHeight, 0.5, LWTickHeight), 0), [ink colorWithAlphaComponent:0.9]);
    }
    CGRect slot = CGRectMake(area.origin.x + inset, middle - LWSlotHeight / 2, area.size.width - 2 * inset, LWSlotHeight);
    // One point deep: a light edge below it, and the dark of its upper wall on the ground.
    LWFill(context, LWCapsule(CGRectOffset(slot, 0, 1)), LWWhite(0.2));
    LWFill(context, LWCapsule(slot), LWHex(0x050506, 1));
    CGContextSaveGState(context);
    CGContextAddPath(context, LWCapsule(slot));
    CGContextClip(context);
    LWFill(context, LWCapsule(CGRectOffset(slot, 0, 1)), LWHex(0x1D1E20, 1));
    CGContextRestoreGState(context);
}

/// A small round cap in matte white with a fine chamfer, and an orange line that marks the level. It stands above the plate, so its shadow falls softly to the lower right.
static void LWDrawCap(CGContextRef context) {
    CGRect rect = CGRectMake(LWCapRoom, LWCapRoom, LWCapSize, LWCapSize);
    CGPathRef cap = LWCapsule(rect);
    LWDropShadow(context, cap, LWBlack(0.4), 1.5, 3, 2.25);
    LWDropShadow(context, cap, LWBlack(0.45), 0.5, 0.75, 0.75);
    LWGradient(context, cap, @[LWHex(0xFFFFFF, 1), LWHex(0xC9CBCD, 1), LWHex(0x7C7F82, 1)], @[@0.1, @0.5, @0.9], rect.origin, CGPointMake(CGRectGetMaxX(rect), CGRectGetMaxY(rect)));
    LWFill(context, LWCapsule(CGRectInset(rect, 1, 1)), LWHex(0xEDECE8, 1));
    LWFill(context, LWRounded(CGRectMake(CGRectGetMidX(rect) - 0.5, rect.origin.y + 3, 1, LWCapSize - 6), 0), LWHex(0xDE5D2E, 1));
}

@implementation LWFader {
    CALayer *_cap;
    /// How far beside the cap's middle the hand holds it.
    CGFloat _grip;
    /// Where the hand is, and whether it moves the cap from mark to mark.
    CGPoint _hand;
    BOOL _snaps;
    /// The way of the cap's middle from one end to the other.
    CGFloat _travel;
}

+ (instancetype)faderAt:(CGRect)area inset:(CGFloat)inset name:(NSString *)name {
    LWFader *fader = [self new];
    fader.area = area;
    fader->_travel = LWCapTravel(area.size.width, inset);
    fader.accessibilityRole = NSAccessibilitySliderRole;
    fader.accessibilityLabel = name;
    fader.accessibilityOrientation = NSAccessibilityOrientationHorizontal;
    fader.accessibilityMinValue = @0;
    fader.accessibilityMaxValue = @100;
    fader->_cap = LWLayer(CGRectMake(0, 0, LWCapSize + 2 * LWCapRoom, LWCapSize + 2 * LWCapRoom));
    LWDrawLayer(fader->_cap, ^(CGContextRef context) { LWDrawCap(context); });
    [fader.layer addSublayer:fader->_cap];
    LWWithoutAnimation(^{ fader->_cap.position = CGPointMake([fader placeOf:0], area.size.height / 2); });
    return fader;
}

/// Where the cap's middle stands at a level, and the level at a place.
- (CGFloat)placeOf:(double)level { return self.area.size.width / 2 + (level - 0.5) * _travel; }
/// The level at a place, in whole hundredths or at the nearest mark.
- (double)levelAt:(CGFloat)place {
    double steps = _snaps ? LWScaleParts : 100;
    return round(((place - self.area.size.width / 2) / _travel + 0.5) * steps) / steps;
}

- (BOOL)snaps { return _snaps; }
/// A held cap jumps to its mark at once. It leaves it with the next move of the hand only, so ⌘ may be let go before the mouse.
- (void)setSnaps:(BOOL)snaps {
    if (snaps == _snaps) return;
    _snaps = snaps;
    if (snaps && _held) [self dragTo:_hand];
}

/// Where the cap is seen right now, on its way or at rest.
- (CGFloat)seen { return (_cap.presentationLayer ?: _cap).position.x; }

- (void)goTo:(double)level motor:(BOOL)motor {
    if (_held || level == _level) return;
    CGFloat from = [self seen], to = [self placeOf:level];
    _level = level;
    [_cap removeAnimationForKey:@"motor"];
    LWWithoutAnimation(^{ self->_cap.position = CGPointMake(to, self->_cap.position.y); });
    NSAccessibilityPostNotification(self, NSAccessibilityValueChangedNotification);
    if (!motor || NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion) return;
    CABasicAnimation *drive = [CABasicAnimation animationWithKeyPath:@"position.x"];
    drive.fromValue = @(from);
    drive.toValue = @(to);
    drive.duration = fabs(to - from) / _travel * LWMotorTime;
    [_cap addAnimation:drive forKey:@"motor"];
}

/// Takes a level from outside the motor and tells it.
- (void)take:(double)level {
    BOOL held = _held;
    _held = NO;
    [self goTo:MIN(MAX(level, 0), 1) motor:NO];
    _held = held;
    if (self.changed) self.changed(_level);
}

/// Changes the level by hundredths.
- (void)turnBy:(NSInteger)hundredths { if (self.enabled && !_held) [self take:(lround(_level * 100) + hundredths) / 100.0]; }

- (void)pressAt:(CGPoint)point {
    CGFloat place = point.x - self.area.origin.x, seen = [self seen];
    _held = YES;
    _grip = fabs(place - seen) <= LWReach ? place - seen : 0;
    // A cap caught on its way stops where it is.
    [_cap removeAnimationForKey:@"motor"];
    [self dragTo:point];
}

- (void)dragTo:(CGPoint)point {
    _hand = point;
    [self take:[self levelAt:point.x - self.area.origin.x - _grip]];
}

/// What came from elsewhere meanwhile gives way to the hand.
- (void)releaseAt:(CGPoint)point {
    (void)point;
    if (!_held) return;
    _held = NO;
    if (self.changed) self.changed(_level);
}

- (BOOL)takeKey:(unichar)key {
    switch (key) {
        case NSRightArrowFunctionKey: case NSUpArrowFunctionKey: return [self step:1];
        case NSLeftArrowFunctionKey: case NSDownArrowFunctionKey: return [self step:-1];
        case NSHomeFunctionKey: [self turnBy:-100]; return YES;
        case NSEndFunctionKey: [self turnBy:100]; return YES;
        default: return NO;
    }
}

/// Goes to the next multiple of a step, so the numbers stay even.
- (BOOL)step:(NSInteger)direction {
    if (!self.enabled || _held) return NO;
    [self take:(double)(lround(_level * 100 / LWFaderStep) + direction) * LWFaderStep / 100];
    return YES;
}

- (BOOL)accessibilityPerformIncrement { return [self step:1]; }
- (BOOL)accessibilityPerformDecrement { return [self step:-1]; }
- (id)accessibilityValue { return @(lround(_level * 100)); }
- (NSString *)accessibilityValueDescription {
    if (self.unknown) return NSLocalizedString(@"Volume unknown", @"Player, of a speaker that does not say how loud it is, at most 17 letters");
    return [NSString stringWithFormat:@"%ld %%", lround(_level * 100)];
}

@end
