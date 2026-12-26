//
//  LWControls.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWControls.h"

/// The length of a change of state, and its course.
static const CFTimeInterval LWStateDuration = 0.18;

/// Runs changes to layers with the panel's course.
static void LWAnimateState(void (^changes)(void)) {
    [CATransaction begin];
    CATransaction.animationDuration = NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion ? 0.08 : LWStateDuration;
    CATransaction.animationTimingFunction = [CAMediaTimingFunction functionWithControlPoints:0.3 :0.7 :0.4 :1];
    changes();
    [CATransaction commit];
}

#pragma mark - Surfaces

/// A tile of 64 pt with light and dark specks.
static CGImageRef LWGrainTile(void) {
    static CGImageRef tile;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        enum { side = 128 };
        NSMutableData *data = [NSMutableData dataWithLength:side * side * 4];
        uint8_t *pixels = data.mutableBytes;
        srand48(0x4E58);
        for (int index = 0; index < side * side; index++) {
            double strength = drand48() + drand48() - 1;
            uint8_t alpha = (uint8_t)lround(fabs(strength) * (strength > 0 ? 0.16 : 0.10) * 255), white = strength > 0 ? alpha : 0;
            memcpy(pixels + 4 * index, (uint8_t[4]){white, white, white, alpha}, 4);
        }
        CGDataProviderRef provider = CGDataProviderCreateWithCFData((__bridge CFDataRef)data);
        CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
        tile = CGImageCreate(side, side, 8, 32, side * 4, space, (CGBitmapInfo)kCGImageAlphaPremultipliedLast, provider, NULL, false, kCGRenderingIntentDefault);
        CGColorSpaceRelease(space);
        CGDataProviderRelease(provider);
    });
    return tile;
}

void LWDrawGrain(CGContextRef context, CGPathRef path) {
    CGContextSaveGState(context);
    CGContextAddPath(context, path);
    CGContextClip(context);
    CGContextSetAlpha(context, 0.85);
    CGContextSetInterpolationQuality(context, kCGInterpolationNone);
    CGContextDrawTiledImage(context, CGRectMake(0, 0, 64, 64), LWGrainTile());
    CGContextRestoreGState(context);
}

/// The size of the captions, and their letter spacing.
static const CGFloat LWCaptionSize = LWScaled(11), LWCaptionTracking = 0.06 * LWCaptionSize;

CALayer *LWCaption(NSString *text, NSColor *ink) {
    NSDictionary<NSAttributedStringKey, id> *style = @{NSFontAttributeName: LWCaptionFont(LWCaptionSize), NSKernAttributeName: @(LWCaptionTracking)};
    CGFloat width = 2 * ceil(([text sizeWithAttributes:style].width - LWCaptionTracking) / 2);
    CALayer *layer = LWLayer(CGRectMake(0, 0, width, LWCaptionBase + LWScaled(4)));
    LWDrawLayer(layer, ^(CGContextRef context) { LWText(context, text, LWCaptionFont(LWCaptionSize), LWCaptionTracking, ink, CGPointMake(width / 2, LWCaptionBase), LWTextCenter, 0); });
    return layer;
}

void LWPlaceCaption(CALayer *caption, CGFloat center, CGFloat baseline) {
    CGSize size = caption.bounds.size;
    caption.frame = CGRectMake(round((center - size.width / 2) * 2) / 2, baseline - LWCaptionBase, size.width, size.height);
}

#pragma mark - Lamp

@implementation LWLamp {
    CALayer *_glow;
}

+ (instancetype)lampAt:(CGPoint)center color:(uint32_t)color {
    LWLamp *lamp = [self layer];
    lamp.frame = CGRectMake(center.x - 20, center.y - 20, 40, 40);
    CGPathRef bulb = LWCircle(CGPointMake(20, 20), LWLampRadius);
    LWDrawLayer(lamp, ^(CGContextRef context) {
        LWFill(context, bulb, LWHex(0x262626, 1));
        LWInnerShadow(context, bulb, LWBlack(0.7), 0, 1, 0.5);
    });
    lamp->_glow = LWLayer(lamp.bounds);
    lamp->_glow.opacity = 0;
    [lamp addSublayer:lamp->_glow];
    lamp.color = color;
    return lamp;
}

- (void)setColor:(uint32_t)color {
    _color = color;
    [self drawGlow];
}

- (void)setBrightCore:(BOOL)brightCore {
    _brightCore = brightCore;
    [self drawGlow];
}

/// Draws the light anew, for another color.
- (void)drawGlow {
    CGPoint middle = {20, 20};
    LWDrawLayer(_glow, ^(CGContextRef context) {
        CGPathRef bulb = LWCircle(middle, LWLampRadius);
        LWDropShadow(context, bulb, LWHex(self->_color, 0.2), 0, 0, 6);
        LWDropShadow(context, bulb, LWHex(self->_color, 0.5), 0, 0, 2);
        LWFill(context, bulb, LWHex(0x262626, 1));
        LWFill(context, LWCircle(middle, LWLampRadius - 1), LWHex(self->_color, 1));
        if (self->_brightCore) LWRadial(context, LWCircle(middle, LWLampRadius - 1), @[LWWhite(0.8), LWWhite(0.55), LWWhite(0)], @[@0, @0.4, @1], middle, LWLampRadius - 1);
    });
}

- (void)setLit:(BOOL)lit {
    if (_lit == lit) return;
    _lit = lit;
    LWAnimateState(^{ self->_glow.opacity = lit; });
    [self showBlinking];
}

- (void)setBlinks:(BOOL)blinks {
    if (_blinks == blinks) return;
    _blinks = blinks;
    [self showBlinking];
}

- (void)showBlinking {
    [_glow removeAnimationForKey:@"blink"];
    if (!_lit || !_blinks || NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion) return;
    CAKeyframeAnimation *blink = [CAKeyframeAnimation animationWithKeyPath:@"opacity"];
    blink.values = @[@1, @1, @0, @0, @1];
    blink.keyTimes = _calm ? @[@0, @0.5, @0.68, @0.8, @1] : @[@0, @0.5, @0.56, @0.94, @1];
    if (_calm) {
        CAMediaTimingFunction *soft = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
        blink.timingFunctions = @[soft, soft, soft, soft];
    }
    blink.duration = _calm ? 3 : 1;
    blink.repeatCount = HUGE_VALF;
    blink.removedOnCompletion = NO;
    [_glow addAnimation:blink forKey:@"blink"];
}

@end

#pragma mark - Control

@implementation LWControl

- (instancetype)init {
    if ((self = [super init])) {
        _layer = [CALayer layer];
        _enabled = YES;
    }
    return self;
}

- (void)setArea:(CGRect)area {
    _area = area;
    _layer.frame = CGRectOffset(area, -_origin.x, -_origin.y);
}

- (NSRect)accessibilityFrame {
    return self.screenFrame ? self.screenFrame(_area) : NSZeroRect;
}

- (id)accessibilityParent { return self.parent; }
- (BOOL)isAccessibilityEnabled { return self.enabled; }
- (void)pressAt:(CGPoint)point { (void)point; }
- (void)dragTo:(CGPoint)point { (void)point; }
- (void)releaseAt:(CGPoint)point { (void)point; }
- (BOOL)takeKey:(unichar)key { (void)key; return NO; }

@end

@implementation LWRegion

- (id)accessibilityValue { return self.told ? self.told() : [super accessibilityValue]; }

- (void)pressAt:(CGPoint)point { if (self.pressed) self.pressed([self local:point]); }
- (void)dragTo:(CGPoint)point { if (self.dragged) self.dragged([self local:point]); }
- (void)releaseAt:(CGPoint)point { if (self.released) self.released([self local:point]); }
/// A point of the device from the top left of the area.
- (CGPoint)local:(CGPoint)point { return CGPointMake(point.x - self.area.origin.x, point.y - self.area.origin.y); }

- (BOOL)accessibilityPerformPress {
    if (!self.enabled || !self.chosen) return NO;
    self.chosen();
    return YES;
}

- (BOOL)accessibilityPerformIncrement { return [self step:1]; }
- (BOOL)accessibilityPerformDecrement { return [self step:-1]; }

/// Goes one step up or down. Returns whether there was one.
- (BOOL)step:(NSInteger)direction {
    if (!self.enabled || !self.stepped) return NO;
    self.stepped(direction);
    return YES;
}

@end

#pragma mark - Key

/// How much lighter the gray keys are than the shades they are drawn from.
static const CGFloat LWKeyLightness = 1.12;

/// A shade of the key in the color of a finish: the gray is lifted as a whole, the accent keeps the key's gradients, scaled around the face's upper shade.
static NSColor *LWKeyShade(LWKeyFinish finish, uint32_t gray) {
    CGFloat level = gray & 0xFF, reference = 0x9D;
    if (finish != LWKeyYellow) return LWMix(0x000000, 0xFFFFFF, level * LWKeyLightness / 0xFF);
    return level <= reference ? LWMix(0x000000, LWYellowShade, level / reference) : LWMix(LWYellowShade, 0xFFFFFF, (level - reference) / (0xFF - reference));
}

/// The corners of a deck key.
static const CGFloat LWKeyCorner = 5.32 * LWDeviceScale;

/// Draws the face of a deck key with its round dish.
static void LWDrawDeckKey(CGContextRef context, CGRect rect, LWKeyFinish finish) {
    CGPathRef face = LWRounded(rect, LWKeyCorner);
    LWGradientDown(context, face, @[LWKeyShade(finish, 0x9D9D9D), LWKeyShade(finish, 0x909090)], nil);
    LWInnerShadow(context, face, LWWhite(0.3), 0, 1, 0);
    LWInnerShadow(context, face, LWWhite(0.08), 0, -1, 0);
    LWInnerShadow(context, face, LWWhite(0.06), 1, 0, 0);
    LWInnerShadow(context, face, LWWhite(0.08), -1, 0, 0);
    static const uint32_t shades[] = {0x828282, 0x868686, 0x8B8B8B, 0x8F8F8F, 0x959595, 0x9B9B9B, 0xA3A3A3, 0xAAAAAA, 0xB0B0B0, 0xB5B5B5, 0xBABABA};
    NSMutableArray *colors = [NSMutableArray array];
    for (size_t index = 0; index < sizeof shades / sizeof *shades; index++) [colors addObject:LWKeyShade(finish, shades[index])];
    CGFloat diameter = 34.8 * LWDeviceScale, angle = 200 * M_PI / 180, reach = (fabs(sin(angle)) + fabs(cos(angle))) / 2 * diameter;
    CGPoint center = {CGRectGetMidX(rect), CGRectGetMidY(rect)};
    CGPathRef dish = LWCircle(center, diameter / 2);
    LWGradient(context, dish, colors, nil, CGPointMake(center.x - sin(angle) * reach, center.y + cos(angle) * reach),
               CGPointMake(center.x + sin(angle) * reach, center.y - cos(angle) * reach));
    LWRadial(context, dish, @[LWWhite(0.3), LWWhite(0.182), LWWhite(0.098), LWWhite(0.04), LWWhite(0.013), LWWhite(0)], @[@0, @0.333, @0.5, @0.667, @0.833, @1],
             CGPointMake(center.x + (0.269 - 0.5) * diameter, center.y + (0.885 - 0.5) * diameter), diameter * 0.606);
}

void LWDrawSlot(CGContextRef context, CGRect keys, CGFloat corner) {
    CGRect rect = CGRectInset(keys, -LWSlotWall, -LWSlotWall);
    CGPathRef frame = LWRounded(rect, corner + LWSlotWall);
    // The plate's edge around it is recessed: dark towards the light at the upper left, bright on the other side.
    LWFill(context, LWRounded(CGRectOffset(rect, -0.75, -1), corner + LWSlotWall), LWBlack(0.4));
    LWFill(context, LWRounded(CGRectOffset(rect, 0.75, 1), corner + LWSlotWall), LWWhite(0.3));
    LWGradientDown(context, frame, @[LWHex(0x1B1B1B, 1), LWHex(0x060606, 1)], nil);
    LWInnerShadow(context, frame, LWBlack(0.8), 0, 1, 1);
}

CALayer *LWKeyBank(NSInteger count) {
    CGSize keys = {(count - 1) * LWBankStep + LWKey.deckSize.width, LWKey.deckSize.height};
    CALayer *bank = LWLayer(CGRectMake(0, 0, keys.width + 2 * LWSlotWall, keys.height + 2 * LWSlotWall));
    // Around the slot there is room for its recessed edge.
    const CGFloat room = 2;
    CALayer *slot = LWLayer(CGRectInset(bank.bounds, -room, -room));
    LWDrawLayer(slot, ^(CGContextRef context) { LWDrawSlot(context, (CGRect){{room + LWSlotWall, room + LWSlotWall}, keys}, LWKeyCorner); });
    [bank addSublayer:slot];
    return bank;
}

/// Darkens a key that is down. The light comes from the upper left, so the plate or the key beside it casts its shadow from above and from the left.
static CALayer *LWPressedShade(CGRect bounds, CGPathRef face) {
    CALayer *shade = LWLayer(bounds);
    LWDrawLayer(shade, ^(CGContextRef context) {
        LWFill(context, face, LWBlack(0.18));
        LWInnerShadow(context, face, LWBlack(0.55), 2.5, 3, 3);
    });
    shade.opacity = 0;
    return shade;
}

@implementation LWKey {
    CALayer *_cap, *_shade;
    BOOL _pressed;
}

+ (CGSize)deckSize { return CGSizeMake(LWBankStep - LWSlotWall, 2 * LWScaled(20.25)); }

+ (instancetype)keyAt:(CGRect)area finish:(LWKeyFinish)finish name:(NSString *)name {
    LWKey *key = [self new];
    key->_finish = finish;
    key.area = area;
    key.accessibilityRole = NSAccessibilityButtonRole;
    key.accessibilityLabel = name;
    CGRect bounds = {CGPointZero, area.size};
    key->_cap = LWLayer(bounds);
    LWDrawLayer(key->_cap, ^(CGContextRef context) { LWDrawDeckKey(context, bounds, finish); });
    key->_shade = LWPressedShade(bounds, LWRounded(bounds, LWKeyCorner));
    for (CALayer *part in @[key->_cap, key->_shade]) [key.layer addSublayer:part];
    return key;
}

/// Shows the key where it stands. Down, it lies in the shade of its frame.
- (void)showState {
    BOOL down = _pressed || self.latched;
    LWAnimateState(^{ self->_shade.opacity = down; });
}

- (void)setLatched:(BOOL)latched {
    self.lamp.lit = latched;
    if (_latched == latched) return;
    _latched = latched;
    [self showState];
}

- (void)pressAt:(CGPoint)point {
    [self dragTo:point];
    if (_pressed && self.actsAtOnce && self.action) self.action();
}

- (void)dragTo:(CGPoint)point {
    BOOL inside = CGRectContainsPoint(self.area, point);
    if (inside == _pressed) return;
    _pressed = inside;
    [self showState];
}

- (void)releaseAt:(CGPoint)point {
    BOOL hit = _pressed && CGRectContainsPoint(self.area, point);
    _pressed = NO;
    if (hit && !self.actsAtOnce && self.action) self.action();
    [self showState];
}

- (BOOL)accessibilityPerformPress {
    if (!self.enabled || !self.action) return NO;
    self.action();
    return YES;
}

@end

#pragma mark - Rocker switch

/// The size of the cap.
static const CGFloat LWRockerCap = 2 * LWScaled(22);

/// The face of the round switch in one of its positions. The half that is tipped towards the light from above is the bright one.
static CALayer *LWRockerFace(CGRect bounds, uint32_t top, uint32_t bottom, uint32_t upperEdge, uint32_t lowerEdge) {
    CGPathRef cap = LWCircle(CGPointMake(CGRectGetMidX(bounds), CGRectGetMidY(bounds)), LWRockerCap / 2);
    CALayer *face = LWLayer(bounds);
    LWDrawLayer(face, ^(CGContextRef context) {
        LWGradientDown(context, cap, @[LWHex(top, 1), LWHex(bottom, 1)], nil);
        LWInnerShadow(context, cap, LWHex(upperEdge, 1), 0, 2, 0);
        LWInnerShadow(context, cap, LWHex(lowerEdge, 1), 0, -2, 0);
    });
    return face;
}

@implementation LWRockerButton {
    CALayer *_other;
    BOOL _pressed;
}

+ (instancetype)buttonAt:(CGPoint)origin name:(NSString *)name {
    LWRockerButton *button = [self new];
    button.area = (CGRect){origin, {LWPushSize, LWPushSize}};
    button.accessibilityRole = NSAccessibilityButtonRole;
    button.accessibilityLabel = name;
    CGRect bounds = CGRectMake(0, 0, LWPushSize, LWPushSize);
    CALayer *slot = LWLayer(bounds);
    LWDrawLayer(slot, ^(CGContextRef context) {
        LWDrawSlot(context, CGRectInset(bounds, (LWPushSize - LWRockerCap) / 2, (LWPushSize - LWRockerCap) / 2), LWRockerCap / 2);
    });
    button->_other = LWRockerFace(bounds, 0xE6E6E6, 0x666666, 0xFAFAFA, 0x484848);
    button->_other.opacity = 0;
    for (CALayer *part in @[slot, LWRockerFace(bounds, 0x666666, 0xE6E6E6, 0xEBEBEB, 0x747474), button->_other]) [button.layer addSublayer:part];
    return button;
}

- (void)setTipped:(BOOL)tipped {
    if (_tipped == tipped) return;
    _tipped = tipped;
    LWAnimateState(^{ self->_other.opacity = tipped; });
}

- (void)pressAt:(CGPoint)point { [self dragTo:point]; }
- (void)dragTo:(CGPoint)point { _pressed = CGRectContainsPoint(self.area, point); }

- (void)releaseAt:(CGPoint)point {
    (void)point;
    BOOL hit = _pressed;
    _pressed = NO;
    if (hit && self.action) self.action();
}

- (BOOL)accessibilityPerformPress {
    if (self.action) self.action();
    return self.action != nil;
}

@end
