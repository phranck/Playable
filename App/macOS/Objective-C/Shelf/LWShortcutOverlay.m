//
//  LWShortcutOverlay.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWShortcutOverlay.h"
#import "LWShelfMotion.h"
#import "Macros.h"

static const NSEventModifierFlags kModifiers = NSEventModifierFlagCommand | NSEventModifierFlagShift | NSEventModifierFlagOption | NSEventModifierFlagControl;
static const NSTimeInterval kWait = 0.5, kWaitAfterKey = 0.9, kStep = 1.0 / 60;

@implementation LWShortcutOverlay {
    CALayer *_layer;
    NSArray<LWShortcutSpot *> *(^_spots)(void);
    NSMutableDictionary<NSString *, LWShortcutBadge *> *_badges;
    /// Waits for the badges, and moves them once they are there.
    NSTimer *_timer;
    /// Since when nothing but the command key may have been pressed.
    NSTimeInterval _start;
    BOOL _isHeld;
}

- (instancetype)initWithLayer:(CALayer *)layer spots:(NSArray<LWShortcutSpot *> *(^)(void))spots {
    if (!(self = [super init])) return nil;

    _layer = layer;
    _spots = [spots copy];
    _badges = NSMutableDictionary.new;
    _shown = @[];
    _isUndisturbed = ^BOOL(NSTimeInterval duration) {
        let isHeld = (NSEvent.modifierFlags & kModifiers) == NSEventModifierFlagCommand;
        return isHeld && CGEventSourceSecondsSinceLastEventType(kCGEventSourceStateCombinedSessionState, kCGEventKeyDown) >= duration;
    };
    [self displayOptionsDidChange];
    [NSWorkspace.sharedWorkspace.notificationCenter addObserver:self selector:@selector(displayOptionsDidChange)
                                                           name:NSWorkspaceAccessibilityDisplayOptionsDidChangeNotification object:nil];
    return self;
}

- (void)dealloc {
    [NSWorkspace.sharedWorkspace.notificationCenter removeObserver:self];
    [_timer invalidate];
}

- (void)displayOptionsDidChange {
    self.prefersNoMotion = NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion;
    self.needsContrast = NSWorkspace.sharedWorkspace.accessibilityDisplayShouldIncreaseContrast;
}

- (void)modifiersDidChange:(NSEvent *)event {
    let isHeld = event && (event.modifierFlags & kModifiers) == NSEventModifierFlagCommand;
    if (isHeld == _isHeld) return;

    _isHeld = isHeld;
    [self hide];
    if (isHeld) [self waitFor:kWait];
}

- (void)keyWasPressed {
    [self hide];
    if (_isHeld) [self waitFor:kWaitAfterKey];
}

- (void)runEvery:(NSTimeInterval)interval repeats:(BOOL)repeats block:(dispatch_block_t)block {
    [_timer invalidate];
    _timer = [NSTimer timerWithTimeInterval:interval repeats:repeats block:^(NSTimer *timer) { block(); }];
    [NSRunLoop.mainRunLoop addTimer:_timer forMode:NSRunLoopCommonModes];
}

- (void)waitFor:(NSTimeInterval)duration {
    _start = CACurrentMediaTime();
    @weakify(self);
    [self runEvery:duration repeats:NO block:^{ @strongify(self); [self show]; }];
}

- (void)show {
    // After a key nobody told the window about, only letting go and holding again brings the badges.
    if (![self follow]) return;
    @weakify(self);
    [self runEvery:kStep repeats:YES block:^{ @strongify(self); [self follow]; }];
}

/// Puts every badge where its target is seen now. Returns whether they may stay.
- (BOOL)follow {
    if (!self.isUndisturbed(CACurrentMediaTime() - _start)) {
        [self hide];
        return NO;
    }

    _shown = _spots();
    let gone = [NSMutableSet setWithArray:_badges.allKeys];
    for (LWShortcutSpot *spot in _shown) {
        let key = [NSString stringWithFormat:@"%ld %ld %d", spot.shortcut.command, spot.shortcut.number, spot.isUpright];
        [gone removeObject:key];
        let known = _badges[key];
        if (known) {
            let middle = CGPointMake(CGRectGetMidX(spot.frame), CGRectGetMidY(spot.frame));
            if (!CGPointEqualToPoint(known.position, middle)) LWShelfAtOnce(^{ known.position = middle; });
            continue;
        }
        LWShortcutBadge *badge = LWShortcutBadge.layer;
        _badges[key] = badge;
        [_layer addSublayer:badge];
        [badge showSpot:spot scale:self.scale contrast:self.needsContrast];
        [badge appearGrowing:!self.prefersNoMotion];
    }
    for (NSString *key in gone) {
        [_badges[key] vanish];
        _badges[key] = nil;
    }
    return YES;
}

- (CGFloat)scale { return MAX(1, _layer.contentsScale); }

- (void)hide {
    [_timer invalidate];
    _timer = nil;
    _shown = @[];
    for (LWShortcutBadge *badge in _badges.allValues) [badge vanish];
    [_badges removeAllObjects];
}

@end
