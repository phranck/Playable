//
//  LWPlayerBand.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWPlayerBand.h"
#import "LWEpisode.h"
#import "LWShelfControl.h"
#import "LWShelfMotion.h"
#import "LWShelfPlayerWords.h"
#import "Macros.h"
#import "NSView+WindowDrag.h"

const CGFloat LWPlayerBandThickness = 12;

static const CGFloat kGap = 3;
/// A part shorter than this joins the one before it.
static const CGFloat kLeastPart = 5;
static const CGFloat kRest = 0.26, kRestMissing = 0.3;
/// The longest way in points that is not worth a motion.
static const CGFloat kStill = 3;
static const NSTimeInterval kJumpTime = 0.25;

@implementation LWPlayerBand {
    LWShelfPlayer *_player;
    BOOL _isVertical;
    CALayer *_bar, *_fill;
    CAShapeLayer *_mask;
    CGSize _maskedSize;
    /// The place under the pointer during a drag, or a negative number.
    double _dragged;
}

- (instancetype)initWithPlayer:(LWShelfPlayer *)player vertical:(BOOL)isVertical {
    if (!(self = [super initWithFrame:NSZeroRect])) return nil;

    _player = player;
    _isVertical = isVertical;
    _ink = NSColor.whiteColor;
    _parts = @[@0];
    _dragged = -1;
    self.layer.cornerRadius = LWPlayerBandThickness;
    self.accessibilityRole = NSAccessibilitySliderRole;
    self.accessibilityLabel = NSLocalizedString(@"Progress", @"VoiceOver label of the band in the player");
    self.accessibilityOrientation = isVertical ? NSAccessibilityOrientationVertical : NSAccessibilityOrientationHorizontal;
    self.accessibilityMinValue = @0;

    _bar = CALayer.layer;
    _fill = CALayer.layer;
    _fill.anchorPoint = CGPointZero;
    [_bar addSublayer:_fill];
    // The parts are cut out of one band, so whatever is heard only has to move behind them.
    _mask = CAShapeLayer.layer;
    _bar.mask = _mask;
    [self.layer addSublayer:_bar];
    return self;
}

- (void)setInk:(NSColor *)ink {
    _ink = ink;
    [self color];
}

- (void)color {
    let isSilent = _player.state.sound != LWShelfPlayerSoundPlaying && _player.state.sound != LWShelfPlayerSoundPaused;
    LWShelfAtOnce(^{
        self->_bar.backgroundColor = [self.ink colorWithAlphaComponent:isSilent ? kRestMissing : kRest].CGColor;
        self->_fill.backgroundColor = self.ink.CGColor;
    });
}

// MARK: - What it shows

- (BOOL)canJump { return _player.episode && _player.length > 0; }

- (double)heard {
    if (_dragged >= 0) return _dragged;
    if (self.canJump) return MIN(1, MAX(0, _player.heardTime / _player.length));
    if (_player.episode) return 0;
    let sound = _player.state.sound;
    return sound == LWShelfPlayerSoundPlaying || sound == LWShelfPlayerSoundPaused;
}

- (CGFloat)way { return _isVertical ? NSHeight(self.bounds) : NSWidth(self.bounds); }

- (void)refresh {
    self.accessibilityElement = self.canJump;
    self.accessibilityMaxValue = @(_player.length);
    [self color];
    [self divide];
    [self moveFill];
}

- (void)divide {
    let parts = [NSMutableArray<NSNumber *> arrayWithObject:@0];
    let way = self.way;
    if (self.canJump && way > 0) for (LWEpisodeChapter *chapter in _player.chapters) {
        let start = chapter.start / _player.length;
        if ((start - parts.lastObject.doubleValue) * way >= kLeastPart + kGap && (1 - start) * way >= kLeastPart) [parts addObject:@(start)];
    }
    if ([parts isEqualToArray:_parts] && CGSizeEqualToSize(_maskedSize, self.bounds.size)) return;

    _parts = parts;
    _maskedSize = self.bounds.size;
    let bar = _isVertical ? CGRectMake(round((NSWidth(self.bounds) - LWPlayerBandThickness) / 2), 0, LWPlayerBandThickness, way)
                          : CGRectMake(0, round((NSHeight(self.bounds) - LWPlayerBandThickness) / 2), way, LWPlayerBandThickness);
    let path = CGPathCreateMutable();
    for (NSUInteger i = 0; i < parts.count; i++) {
        let from = parts[i].doubleValue * way + (i ? kGap / 2 : 0);
        let to = i + 1 < parts.count ? parts[i + 1].doubleValue * way - kGap / 2 : way;
        CGPathAddRect(path, NULL, _isVertical ? CGRectMake(0, from, LWPlayerBandThickness, to - from) : CGRectMake(from, 0, to - from, LWPlayerBandThickness));
    }
    LWShelfAtOnce(^{
        self->_bar.frame = bar;
        self->_bar.cornerRadius = LWPlayerBandThickness / 2;
        self->_bar.masksToBounds = YES;
        self->_mask.frame = self->_bar.bounds;
        self->_mask.path = path;
        self->_fill.bounds = self->_bar.bounds;
    });
    CGPathRelease(path);
}

/// The filling always has its full length and is pushed out of the band as far as nothing was heard yet.
- (void)moveFill {
    let hidden = (self.heard - 1) * self.way;
    let place = _isVertical ? CGPointMake(0, hidden) : CGPointMake(hidden, 0);
    let seen = (_fill.presentationLayer ?: _fill).position;
    if (CGPointEqualToPoint(place, _fill.position)) return;

    LWShelfAtOnce(^{ self->_fill.position = place; });
    let isJump = hypot(seen.x - place.x, seen.y - place.y) > kStill && _dragged < 0;
    if (!isJump || !self.window || NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion) return [_fill removeAnimationForKey:@"position"];

    let move = [CABasicAnimation animationWithKeyPath:@"position"];
    move.fromValue = [NSValue valueWithPoint:seen];
    move.duration = kJumpTime;
    move.timingFunction = LWShelfCurve();
    [_fill addAnimation:move forKey:@"position"];
}

- (void)setFrameSize:(NSSize)size {
    [super setFrameSize:size];
    if (!_fill) return;
    [self divide];
    // It takes its new length together with the player and does not move by itself.
    let hidden = (self.heard - 1) * self.way;
    LWShelfAtOnce(^{ self->_fill.position = self->_isVertical ? CGPointMake(0, hidden) : CGPointMake(hidden, 0); });
}

// MARK: - The hand

- (NSView *)hitTest:(NSPoint)point { return self.canJump ? [super hitTest:point] : nil; }
- (BOOL)acceptsFirstResponder { return self.canJump && super.acceptsFirstResponder; }

- (void)takeEvent:(NSEvent *)event {
    let point = [self convertPoint:event.locationInWindow fromView:nil];
    let way = self.way;
    if (way > 0) _dragged = MIN(1, MAX(0, (_isVertical ? point.y : point.x) / way));
    [self moveFill];
}

- (BOOL)keepsDragOfPress:(NSEvent *)press { return self.canJump; }
- (void)mouseDown:(NSEvent *)event { if (self.canJump) [self takeEvent:event]; }
- (void)mouseDragged:(NSEvent *)event { if (_dragged >= 0) [self takeEvent:event]; }

- (void)mouseUp:(NSEvent *)event {
    if (_dragged < 0) return;

    let target = _dragged * _player.length;
    _dragged = -1;
    if (self.canJump) [_player jumpTo:target];
    [self refresh];
}

- (void)keyDown:(NSEvent *)event {
    let step = [LWShelfControl stepOfEvent:event];
    if (step && self.canJump) [self step:step];
    else [super keyDown:event];
}

- (BOOL)step:(NSInteger)direction {
    if (!self.canJump) return NO;
    if (direction > 0) [_player skipAhead];
    else [_player skipBack];
    return YES;
}

// MARK: - VoiceOver

- (BOOL)accessibilityPerformPress { return NO; }
- (BOOL)accessibilityPerformIncrement { return [self step:1]; }
- (BOOL)accessibilityPerformDecrement { return [self step:-1]; }
- (id)accessibilityValue { return @(_player.heardTime); }
- (NSString *)accessibilityValueDescription { return [LWShelfPlayerWords progressOfPlayer:_player]; }
- (void)setAccessibilityValue:(id)value { if (self.canJump && [value isKindOfClass:NSNumber.class]) [_player jumpTo:[value doubleValue]]; }

@end
