//
//  LWCarriedBook.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWCarriedBook.h"
#import "LWShelfMotion.h"
#import "Macros.h"

/// How far a book is lifted, in points. The window leaves just as much room above it.
static const CGFloat kLift = 7;
/// The shadow on the other books.
static const CGFloat kShadowBlur = 14, kShadowDrop = 8;
static const float kShadowStrength = 0.7f;

@implementation LWCarriedBook {
    CALayer *_shadow;
    /// When the book will have arrived.
    CFTimeInterval _arrival;
}

- (instancetype)initWithSpine:(LWBookSpineView *)spine shelf:(NSView *)shelf level:(CGFloat)level {
    if (!(self = [super init])) return nil;

    _spine = spine;
    _layer = CALayer.layer;
    _shadow = CALayer.layer;
    _shadow.opacity = 0;
    _shadow.shadowOpacity = kShadowStrength;
    _shadow.shadowRadius = kShadowBlur;
    _shadow.shadowOffset = CGSizeMake(0, kShadowDrop);
    let place = spine.place;
    let seen = spine.layer.presentationLayer ?: spine.layer;
    let ground = shelf.layer.presentationLayer ?: shelf.layer;
    let middle = [seen convertPoint:CGPointMake(CGRectGetMidX(seen.bounds), CGRectGetMidY(seen.bounds)) toLayer:ground];
    let angle = [[seen valueForKeyPath:@"transform.rotation.z"] doubleValue];
    LWShelfAtOnce(^{
        self->_layer.zPosition = level;
        self->_layer.frame = (CGRect) {CGPointZero, place.size};
        self->_layer.position = middle;
        self->_shadow.frame = self->_layer.bounds;
        let path = CGPathCreateWithRect(self->_layer.bounds, NULL);
        self->_shadow.shadowPath = path;
        CGPathRelease(path);
        [self->_layer addSublayer:self->_shadow];
        [self->_layer addSublayer:[spine handOver]];
        [shelf.layer addSublayer:self->_layer];
    });
    if (angle != 0 && !spine.prefersNoMotion) {
        let turn = [CABasicAnimation animationWithKeyPath:@"transform.rotation.z"];
        turn.fromValue = @(angle);
        turn.toValue = @0;
        turn.duration = LWShelfMotionTime;
        turn.timingFunction = LWShelfCurve();
        [_layer addAnimation:turn forKey:@"turn"];
    }
    [self lift];
    return self;
}

- (CGFloat)middle { return self.layer.position.x; }

- (void)setMiddle:(CGFloat)middle { LWShelfAtOnce(^{ self.layer.position = CGPointMake(middle, self.layer.position.y); }); }

- (void)lift {
    _arrival = 0;
    let isAnimated = !self.spine.prefersNoMotion;
    // Whatever is left of a way down would pull the book away from the hand.
    let seen = LWShelfSeenX(self.layer);
    [self.layer removeAnimationForKey:@"glide"];
    self.middle = seen;
    [self moveUprightTo:CGRectGetMidY(self.spine.place) - kLift animated:isAnimated];
    LWShelfFade(_shadow, 1, isAnimated ? LWShelfMotionTime : 0, 0);
}

- (void)putDown {
    let isAnimated = !self.spine.prefersNoMotion;
    _arrival = CACurrentMediaTime() + (isAnimated ? LWShelfMotionTime : 0);
    [self followSpineAnimated:isAnimated];
    [self moveUprightTo:CGRectGetMidY(self.spine.place) animated:isAnimated];
    LWShelfFade(_shadow, 0, isAnimated ? LWShelfMotionTime : 0, 0);
}

- (void)followSpineAnimated:(BOOL)isAnimated {
    let middle = CGRectGetMidX(self.spine.place);
    if (middle == self.middle) return;

    let seen = LWShelfSeenX(self.layer);
    self.middle = middle;
    // Without a new glide the last one goes on toward the new place.
    if (isAnimated) LWShelfGlide(self.layer, seen);
}

- (void)moveUprightTo:(CGFloat)y animated:(BOOL)isAnimated {
    let seen = (self.layer.presentationLayer ?: self.layer).position.y;
    LWShelfAtOnce(^{ self.layer.position = CGPointMake(self.layer.position.x, y); });
    if (isAnimated) LWShelfGlideUpright(self.layer, seen, 0);
    else [self.layer removeAnimationForKey:@"glide upright"];
}

- (NSTimeInterval)timeLeft { return MAX(0, _arrival - CACurrentMediaTime()); }

- (void)giveBack {
    [self.spine takeBack];
    LWShelfAtOnce(^{ [self.layer removeFromSuperlayer]; });
}

@end
