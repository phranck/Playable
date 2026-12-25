//
//  LWSwitchControl.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWSwitchControl.h"
#import "LWShelfMotion.h"
#import "Macros.h"
#import "NSColor+Shelf.h"

const NSSize LWSwitchSize = {50, 30};

static const CGFloat kHandle = 24, kMargin = 3;
static const CGFloat kOffStrength = 0.17;
static const NSTimeInterval kTurnTime = 0.25;

@implementation LWSwitchControl {
    CALayer *_track, *_handle;
}

- (instancetype)initWithName:(NSString *)name {
    if (!(self = [super initWithFrame:(NSRect) {NSZeroPoint, LWSwitchSize}])) return nil;

    self.accessibilityRole = NSAccessibilityCheckBoxRole;
    self.accessibilitySubrole = NSAccessibilitySwitchSubrole;
    self.accessibilityLabel = name;

    _track = CALayer.layer;
    _track.frame = self.bounds;
    _track.cornerRadius = LWSwitchSize.height / 2;
    _handle = CALayer.layer;
    _handle.bounds = CGRectMake(0, 0, kHandle, kHandle);
    _handle.cornerRadius = kHandle / 2;
    _handle.shadowOpacity = 0.27F;
    _handle.shadowRadius = 1.5;
    _handle.shadowOffset = CGSizeMake(0, 1);
    [self.layer addSublayer:_track];
    [self.layer addSublayer:_handle];
    LWShelfAtOnce(^{ [self show]; });

    @weakify(self);
    self.action = ^{
        @strongify(self);
        self.on = !self.isOn;
        if (self.turn) self.turn(self.isOn);
    };
    return self;
}

- (NSSize)intrinsicContentSize { return LWSwitchSize; }
- (id)accessibilityValue { return @(self.isOn); }

- (void)setOn:(BOOL)on {
    if (on == _on) return;

    _on = on;
    if (!self.window) LWShelfAtOnce(^{ [self show]; });
    else if (self.prefersNoMotion) {
        LWShelfDissolve(self.layer, LWShelfFadeTime);
        LWShelfAtOnce(^{ [self show]; });
    }
    else {
        [CATransaction begin];
        CATransaction.animationDuration = kTurnTime;
        CATransaction.animationTimingFunction = LWShelfCurve();
        [self show];
        [CATransaction commit];
    }
    NSAccessibilityPostNotification(self, NSAccessibilityValueChangedNotification);
}

/// Gives the handle its place and everything its color.
- (void)show {
    let isOn = self.isOn;
    let half = kMargin + kHandle / 2;
    _handle.position = CGPointMake(isOn ? LWSwitchSize.width - half : half, LWSwitchSize.height / 2);
    [self.effectiveAppearance performAsCurrentDrawingAppearance:^{
        self->_track.backgroundColor = [NSColor.shelfTextColor colorWithAlphaComponent:isOn ? 1 : kOffStrength].CGColor;
        self->_handle.backgroundColor = (isOn ? NSColor.shelfPaperColor : NSColor.whiteColor).CGColor;
    }];
}

- (void)viewDidChangeEffectiveAppearance {
    [super viewDidChangeEffectiveAppearance];
    LWShelfAtOnce(^{ [self show]; });
}

@end
