//
//  LWPlayerSlot.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWPlayerSlot.h"
#import "LWDevice.h"
#import "Macros.h"

@implementation LWPlayerSlot {
    CALayer *_hole;
    /// What the shelf gave to the player, from its top left.
    CGRect _room;
}

- (instancetype)initWithFrame:(NSRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;

    self.wantsLayer = YES;
    // Its shade falls from the rail and from above.
    _hole = LWLayer(CGRectMake(0, 0, 1, 1));
    _hole.anchorPoint = CGPointZero;
    _hole.contents = LWImage(CGSizeMake(64, 64), ^(CGContextRef context) {
        CGPathRef all = LWRounded(CGRectMake(0, 0, 64, 64), 0);
        LWFill(context, all, LWHex(0x181B1E, 1));
        LWInnerShadow(context, all, LWBlack(0.7), 2, 3, 4);
    });
    _hole.contentsCenter = CGRectMake(0.48, 0.48, 0.04, 0.04);
    _hole.zPosition = -1;
    [self.layer addSublayer:_hole];
    return self;
}

- (CGRect)placeForWidth:(CGFloat)width {
    let size = self.bounds.size;
    return CGRectMake(size.width - width - LWSlotGap, LWSlotGap, width, size.height - 2 * LWSlotGap);
}

- (void)takeRoom:(CGRect)room animated:(BOOL)isAnimated {
    _room = room;
    let size = self.superview.bounds.size;
    LWWithoutAnimation(^{
        self.frame = self.superview.bounds;
        self->_hole.bounds = CGRectMake(0, 0, size.width, size.height);
    });
    LWMove(isAnimated ? LWMoveDuration : 0, ^{ self->_hole.position = CGPointMake(CGRectGetMinX(room), 0); });
    if (self.roomDidChange) self.roomDidChange(room, isAnimated);
}

- (void)viewDidMoveToWindow {
    [super viewDidMoveToWindow];
    if (self.windowDidChange) self.windowDidChange();
}

/// Nothing in the hole belongs to the shelf below.
- (NSView *)hitTest:(NSPoint)point {
    let hit = [super hitTest:point];
    return hit != self || CGRectContainsPoint(_room, point) ? hit : nil;
}
- (void)mouseDown:(NSEvent *)event {}

- (BOOL)isOpen { return self.levels.isOpen; }
- (BOOL)pressesFocus { return self.levels.pressesFocus; }
- (BOOL)closeOneLevel { return [self.levels closeOneLevel]; }

@end
