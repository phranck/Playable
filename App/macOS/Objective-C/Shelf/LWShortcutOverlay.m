//
//  LWShortcutOverlay.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWShortcutOverlay.h"
#import "LWShelfMotion.h"
#import "Macros.h"

static const NSEventModifierFlags kModifiers = NSEventModifierFlagCommand | NSEventModifierFlagShift | NSEventModifierFlagOption | NSEventModifierFlagControl;
static const NSTimeInterval kWait = 0.5, kWaitAfterKey = 0.9, kStep = 1.0 / 60;
/// Core Animation hands its changes to the screen with 2000000, so this comes before.
static const CFIndex kBeforeFrame = 1000000;

@implementation LWShortcutOverlay {
    CALayer *_layer;
    NSArray<LWShortcutSpot *> *(^_spots)(void);
    NSMutableDictionary<NSString *, LWShortcutBadge *> *_badges;
    /// Waits for the badges, and wakes the main thread once they are there.
    NSTimer *_timer;
    /// Looks at the badges before every frame, or `NULL` whilst there are none.
    CFRunLoopObserverRef _observer;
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
    // With the mouse down ⌘ means something else, such as the marks of a fader.
    _isUndisturbed = ^BOOL(NSTimeInterval duration) {
        let isHeld = (NSEvent.modifierFlags & kModifiers) == NSEventModifierFlagCommand;
        return isHeld && !NSEvent.pressedMouseButtons && CGEventSourceSecondsSinceLastEventType(kCGEventSourceStateCombinedSessionState, kCGEventKeyDown) >= duration;
    };
    [self displayOptionsDidChange];
    [NSWorkspace.sharedWorkspace.notificationCenter addObserver:self selector:@selector(displayOptionsDidChange)
                                                           name:NSWorkspaceAccessibilityDisplayOptionsDidChangeNotification object:nil];
    return self;
}

- (void)dealloc {
    [NSWorkspace.sharedWorkspace.notificationCenter removeObserver:self];
    [self stop];
}

- (void)displayOptionsDidChange {
    self.prefersNoMotion = NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion;
    self.needsContrast = NSWorkspace.sharedWorkspace.accessibilityDisplayShouldIncreaseContrast;
    // The whole shelf is painted again now, which can take a while.
    if (_observer) [self follow];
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

- (void)waitFor:(NSTimeInterval)duration {
    _start = CACurrentMediaTime();
    @weakify(self);
    [self run:[NSTimer timerWithTimeInterval:duration repeats:NO block:^(NSTimer *timer) { @strongify(self); [self show]; }]];
}

- (void)run:(NSTimer *)timer {
    [_timer invalidate];
    _timer = timer;
    [NSRunLoop.mainRunLoop addTimer:timer forMode:NSRunLoopCommonModes];
}

/**
 Shows the badges and keeps them right.

 They are looked at whenever the main thread has nothing left to do, right before Core Animation shows the next frame.
 So they change together with whatever moves, and never a frame later. The timer only wakes the main thread.
 */
- (void)show {
    // After a key nobody told the window about, only letting go and holding again brings the badges.
    if (![self follow]) return;
    [self run:[NSTimer timerWithTimeInterval:kStep repeats:YES block:^(NSTimer *timer) {}]];
    @weakify(self);
    _observer = CFRunLoopObserverCreateWithHandler(NULL, kCFRunLoopBeforeWaiting, true, kBeforeFrame, ^(CFRunLoopObserverRef observer, CFRunLoopActivity activity) {
        @strongify(self);
        [self follow];
    });
    CFRunLoopAddObserver(CFRunLoopGetMain(), _observer, kCFRunLoopCommonModes);
}

/// Puts every badge to its target. Returns whether they may stay.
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
        LWShortcutBadge *badge = known ?: LWShortcutBadge.layer;
        [badge showSpot:spot scale:self.scale contrast:self.needsContrast];
        if (known) continue;

        _badges[key] = badge;
        [_layer addSublayer:badge];
        [badge appearGrowing:!self.prefersNoMotion];
    }
    for (NSString *key in gone) [self remove:key];
    return YES;
}

/// A badge goes at once. Fading out, it would stay behind where its target begins to move.
- (void)remove:(NSString *)key {
    LWShelfAtOnce(^{ [self->_badges[key] removeFromSuperlayer]; });
    _badges[key] = nil;
}

- (CGFloat)scale { return MAX(1, _layer.contentsScale); }

- (void)stop {
    [_timer invalidate];
    _timer = nil;
    if (!_observer) return;
    CFRunLoopObserverInvalidate(_observer);
    CFRelease(_observer);
    _observer = NULL;
}

- (void)hide {
    [self stop];
    _shown = @[];
    for (NSString *key in _badges.allKeys) [self remove:key];
}

@end
