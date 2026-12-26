//
//  LWModule.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWModule.h"

/// The metal that shows between the slot around the module and its display, and its key.
static const CGFloat LWMetal = 6;
/// All corners around the glass lie around the same center and follow from its corners and the distances.
static const CGFloat LWFaceCorner = LWGlassCorner + LWRecessWall + LWMetal;
/// From the module's edge to the glass, and from the glass to its dots.
static const CGFloat LWPad = LWSlotWall + LWMetal + LWRecessWall, LWGlassPad = 5.25;
/// The dots of the display beside a key, and of the one that fills a module without a key.
enum { LWGlassRows = 23, LWGlassColumns = 122, LWGlassHigh = 32, LWGlassWide = 154, LWTextColumn = 4 };
/// The upper edge of the fader's area.
static const CGFloat LWFaderTop = 71;

@implementation LWModuleLook

- (instancetype)initWithInk:(NSColor *)ink phosphor:(LWPhosphor)phosphor {
    if (!(self = [super init])) return nil;
    _ink = ink;
    _phosphor = phosphor;
    _plate = LWImage(CGSizeMake(LWModuleSize.width + 2 * LWFrameRoom, LWModuleSize.height + 2 * LWFrameRoom), ^(CGContextRef context) {
        CGRect hole = {{LWFrameRoom, LWFrameRoom}, LWModuleSize}, face = CGRectInset(hole, LWSlotWall, LWSlotWall);
        // The module lies in the same slot as a key.
        LWDrawSlot(context, face, LWFaceCorner);
        CGPathRef metal = LWRounded(face, LWFaceCorner);
        LWGradientDown(context, metal, @[LWHex(0x54575A, 1), LWHex(0x434548, 1)], nil);
        LWDrawGrain(context, metal);
        LWInnerShadow(context, metal, LWWhite(0.16), 0.5, 0.5, 0);
        LWInnerShadow(context, metal, LWBlack(0.35), -0.5, -0.5, 0);
    });
    return self;
}

@end

@implementation LWModule {
    LWModuleLook *_look;
    LWDotField *_field;
    LWLine *_first, *_second;
    NSString *_detail;
    BOOL _lit;
}

- (instancetype)initWithLook:(LWModuleLook *)look name:(NSString *)name caption:(NSString *)caption keyName:(NSString *)keyName finish:(LWKeyFinish)finish fader:(BOOL)fader lamp:(uint32_t)lamp {
    if (!(self = [super init])) return nil;
    _look = look;
    _layer = LWLayer((CGRect){CGPointZero, LWModuleSize});
    CALayer *plate = LWLayer(CGRectInset(_layer.bounds, -LWFrameRoom, -LWFrameRoom));
    plate.contents = look.plate;
    [_layer addSublayer:plate];

    NSInteger columns = keyName ? LWGlassColumns : LWGlassWide, rows = keyName ? LWGlassRows : LWGlassHigh;
    CGSize dots = [LWDotField sizeWithColumns:columns rows:rows];
    // Without a key the glass fills the module, as far from its edge on all four sides.
    CGRect glass = keyName ? CGRectMake(LWPad, LWPad, dots.width + 2 * LWGlassPad, dots.height + 2 * LWGlassPad) : CGRectInset(_layer.bounds, LWPad, LWPad);
    CALayer *frame = LWDisplayFrame(LWGlassCorner), *shade = LWDisplayShade(LWGlassCorner);
    _field = [LWDotField fieldWithColumns:columns rows:rows];
    _field.phosphor = look.phosphor;
    LWWithoutAnimation(^{
        frame.frame = CGRectInset(glass, -LWFrameRoom, -LWFrameRoom);
        shade.frame = glass;
        self->_field.position = CGPointMake(CGRectGetMidX(glass) - dots.width / 2, CGRectGetMidY(glass) - dots.height / 2);
    });
    for (CALayer *part in @[frame, _field, shade]) [_layer addSublayer:part];
    NSInteger first = 3 + (rows - LWGlassRows) / 2;
    _first = [LWLine lineAtColumn:LWTextColumn row:first length:columns - LWTextColumn - 4 face:LWFaceSmall down:NO];
    _second = [LWLine lineAtColumn:LWTextColumn row:first + 10 length:columns - LWTextColumn - 4 face:LWFaceSmall down:NO];
    for (CALayer *part in @[_first, _second]) [_field.dots addSublayer:part];

    _text = [LWRegion new];
    _text.accessibilityRole = NSAccessibilityStaticTextRole;
    _text.area = glass;
    NSMutableArray<LWControl *> *controls = [NSMutableArray arrayWithObject:_text];
    if (keyName) {
        CGSize size = LWKey.deckSize;
        // Its slot ends where the recess of the display ends, and leaves as much metal at the edge as that on the other side.
        CGRect area = {{LWModuleSize.width - LWSlotWall - LWMetal - LWSlotWall - size.width, CGRectGetMaxY(glass) + LWRecessWall - LWSlotWall - size.height}, size};
        CALayer *slot = LWKeyBank(1);
        slot.frame = CGRectOffset(slot.bounds, area.origin.x - LWSlotWall, area.origin.y - LWSlotWall);
        _key = [LWKey keyAt:area finish:finish name:keyName];
        // The lamp's upper edge lies on the line where the recess of the display begins.
        _key.lamp = [LWLamp lampAt:CGPointMake(CGRectGetMidX(area), LWPad - LWRecessWall + 4) color:lamp];
        _key.lamp.brightCore = YES;
        _key.caption = LWCaption(caption, look.ink);
        LWPlaceCaption(_key.caption, CGRectGetMidX(area), LWFaderTop + LWFaderHeight / 2 + 4);
        for (CALayer *part in @[slot, _key.layer, _key.lamp, _key.caption]) [_layer addSublayer:part];
        [controls addObject:_key];
    }
    if (fader) {
        CGRect area = CGRectMake(LWPad, LWFaderTop, glass.size.width, LWFaderHeight);
        // The slot is as long as the straight part of the recess above. The recess lies its wall outside of the glass, and its corners are larger by that wall.
        const CGFloat inset = (LWGlassCorner + LWRecessWall) - LWRecessWall;
        CALayer *slot = LWLayer(area);
        LWDrawLayer(slot, ^(CGContextRef context) { LWDrawFaderSlot(context, (CGRect){CGPointZero, area.size}, inset, look.ink); });
        _fader = [LWFader faderAt:area inset:inset name:name];
        [_layer addSublayer:slot];
        [_layer addSublayer:_fader.layer];
        [controls addObject:_fader];
    }
    _controls = controls;
    return self;
}

/// The controls go along, because they tell their places on the device.
- (void)setPlace:(CGPoint)place {
    CGPoint step = {place.x - _place.x, place.y - _place.y};
    _place = place;
    _layer.frame = (CGRect){place, LWModuleSize};
    for (LWControl *control in _controls) {
        control.origin = place;
        control.area = CGRectOffset(control.area, step.x, step.y);
    }
}

- (void)recolor {
    LWGlowOver(_field);
    _field.phosphor = _look.phosphor;
    [self showName:_text.accessibilityLabel detail:_detail reason:_text.hint lit:_lit];
}

- (void)showName:(NSString *)name detail:(NSString *)detail reason:(NSString *)reason lit:(BOOL)lit {
    _detail = detail;
    _lit = lit;
    BOOL strong = NSWorkspace.sharedWorkspace.accessibilityDisplayShouldIncreaseContrast, still = NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion;
    LWTone quiet = strong ? LWToneNormal : LWToneDim;
    [_first show:name tone:lit ? LWToneBright : quiet phosphor:_look.phosphor alignment:LWTextLeft still:still];
    [_second show:detail tone:lit ? LWToneNormal : quiet phosphor:_look.phosphor alignment:LWTextLeft still:still];
    _text.accessibilityLabel = name;
    _text.accessibilityValue = reason ?: detail;
    _text.hint = reason;
}

- (void)showOn:(BOOL)on busy:(BOOL)busy {
    _key.latched = on;
    if (_key.lamp.blinks != busy) {
        // A lamp takes up or ends its blinking only when it is switched on.
        _key.lamp.lit = NO;
        _key.lamp.blinks = busy;
    }
    _key.lamp.lit = on || busy;
    _key.accessibilityValue = busy ? NSLocalizedString(@"One moment", @"Player, VoiceOver value of a speaker that is being switched") : on ? NSLocalizedString(@"On", @"Player, VoiceOver value of a key") : NSLocalizedString(@"Off", @"Player, VoiceOver value of a key");
}

@end
