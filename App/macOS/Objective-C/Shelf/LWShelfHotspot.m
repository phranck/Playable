//
//  LWShelfHotspot.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWShelfHotspot.h"
#import "Macros.h"

/// How far the pointer may wander before a click becomes a drag, in points.
static const CGFloat kClickTolerance = 3;

@interface LWShelfHotspot ()
@property (nonatomic, getter=isOver) BOOL over;
@property (nonatomic) BOOL isDown;
/// The event a drag of the window starts from.
@property (nonatomic, strong, nullable) NSEvent *downEvent;
@end

@implementation LWShelfHotspot

- (instancetype)initWithFrame:(NSRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;

    self.accessibilityElement = YES;
    self.accessibilityRole = NSAccessibilityButtonRole;
    [self addTrackingArea:[[NSTrackingArea alloc] initWithRect:NSZeroRect
                                                       options:NSTrackingMouseEnteredAndExited | NSTrackingActiveInActiveApp | NSTrackingInVisibleRect
                                                         owner:self
                                                      userInfo:nil]];
    return self;
}

- (BOOL)isFlipped { return YES; }
- (BOOL)acceptsFirstMouse:(NSEvent *)event { return YES; }
- (BOOL)mouseDownCanMoveWindow { return NO; }

- (BOOL)accessibilityPerformPress {
    if (self.action) self.action();
    return self.action != nil;
}

- (void)pointerIsOver:(BOOL)over down:(BOOL)down {
    self.over = over;
    self.isDown = down;
    if (self.look) self.look(over, over && down);
}

- (void)refreshPointer {
    let isInWindow = self.window && NSApp.isActive;
    let point = [self convertPoint:self.window.mouseLocationOutsideOfEventStream fromView:nil];
    [self pointerIsOver:isInWindow && NSPointInRect(point, self.bounds) down:self.isDown];
}

- (BOOL)holds:(NSEvent *)event {
    return NSPointInRect([self convertPoint:event.locationInWindow fromView:nil], self.bounds);
}

- (void)mouseEntered:(NSEvent *)event { [self pointerIsOver:YES down:self.isDown]; }
- (void)mouseExited:(NSEvent *)event { [self pointerIsOver:NO down:self.isDown]; }

- (void)mouseDown:(NSEvent *)event {
    self.downEvent = event;
    [self pointerIsOver:YES down:YES];
}

- (void)mouseDragged:(NSEvent *)event {
    if (!self.isDown) return;

    let start = self.downEvent.locationInWindow, now = event.locationInWindow;
    if (self.movesWindow && hypot(now.x - start.x, now.y - start.y) > kClickTolerance) {
        [self pointerIsOver:YES down:NO];
        [self.window performWindowDragWithEvent:self.downEvent];
        return;
    }
    [self pointerIsOver:[self holds:event] down:YES];
}

- (void)mouseUp:(NSEvent *)event {
    let isClick = self.isDown && [self holds:event];
    [self pointerIsOver:[self holds:event] down:NO];
    if (isClick && self.action) self.action();
}

@end
