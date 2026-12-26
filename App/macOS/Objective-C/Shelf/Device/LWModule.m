//
//  LWModule.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWModule.h"

/// The dots of the display beside a key, and of the one that fills a module without a key. The text begins at a column and ends as far from the edge.
enum { LWGlassRows = 20, LWGlassColumns = 108, LWGlassHigh = 28, LWGlassWide = 137, LWTextColumn = 3 };

@implementation LWModuleLook

- (instancetype)initWithInk:(NSColor *)ink phosphor:(LWPhosphor)phosphor {
    if (!(self = [super init])) return nil;
    _ink = ink;
    _phosphor = phosphor;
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

    NSInteger columns = keyName ? LWGlassColumns : LWGlassWide, rows = keyName ? LWGlassRows : LWGlassHigh;
    CGSize dots = [LWDotField sizeWithColumns:columns rows:rows];
    // Without a key the glass fills the module, up to its recess.
    CGRect glass = keyName ? (CGRect){{LWRecessWall, LWRecessWall}, [LWDotField displaySizeWithColumns:columns rows:rows]} : CGRectInset(_layer.bounds, LWRecessWall, LWRecessWall);
    CALayer *frame = LWDisplayFrame(LWGlassCorner), *shade = LWDisplayShade(LWGlassCorner);
    _field = [LWDotField fieldWithColumns:columns rows:rows];
    _field.phosphor = look.phosphor;
    LWWithoutAnimation(^{
        frame.frame = CGRectInset(glass, -LWFrameRoom, -LWFrameRoom);
        shade.frame = glass;
        self->_field.position = CGPointMake(floor(CGRectGetMidX(glass) - dots.width / 2), floor(CGRectGetMidY(glass) - dots.height / 2));
    });
    for (CALayer *part in @[frame, _field, shade]) [_layer addSublayer:part];
    NSInteger first = 1 + (rows - LWGlassRows) / 2;
    _first = [LWLine lineAtColumn:LWTextColumn row:first length:columns - 2 * LWTextColumn face:LWFaceSmall down:NO];
    _second = [LWLine lineAtColumn:LWTextColumn row:first + 10 length:columns - 2 * LWTextColumn face:LWFaceSmall down:NO];
    for (CALayer *part in @[_first, _second]) [_field.dots addSublayer:part];

    // The area of the fader begins where the recess of the display ends.
    CGFloat faderTop = CGRectGetMaxY(glass) + LWRecessWall;
    _text = [LWRegion new];
    _text.accessibilityRole = NSAccessibilityStaticTextRole;
    _text.area = glass;
    NSMutableArray<LWControl *> *controls = [NSMutableArray arrayWithObject:_text];
    if (keyName) {
        CGSize size = LWKey.deckSize;
        // Its slot ends where the recess of the display ends, and at the right edge of the module.
        CGRect area = {{LWModuleSize.width - LWSlotWall - size.width, CGRectGetMaxY(glass) + LWRecessWall - LWSlotWall - size.height}, size};
        CALayer *slot = LWKeyBank(1);
        slot.frame = CGRectOffset(slot.bounds, area.origin.x - LWSlotWall, area.origin.y - LWSlotWall);
        _key = [LWKey keyAt:area finish:finish name:keyName];
        // The lamp's upper edge lies on the line where the recess of the display begins.
        _key.lamp = [LWLamp lampAt:CGPointMake(CGRectGetMidX(area), LWLampRadius) color:lamp];
        _key.lamp.brightCore = YES;
        for (CALayer *part in @[slot, _key.layer, _key.lamp]) [_layer addSublayer:part];
        if (caption) {
            _key.caption = LWCaption(caption, look.ink);
            LWPlaceCaption(_key.caption, CGRectGetMidX(area), floor(faderTop + LWFaderHeight / 2) + 4);
            [_layer addSublayer:_key.caption];
        }
        [controls addObject:_key];
    }
    if (fader) {
        CGRect area = CGRectMake(LWRecessWall, faderTop, glass.size.width, LWFaderHeight);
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
