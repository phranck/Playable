//
//  LWShelfMotion.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWShelfMotion.h"
#import "Macros.h"

const NSTimeInterval LWShelfMotionTime = 0.6;
const NSTimeInterval LWShelfFadeTime = 0.15;

CAMediaTimingFunction *LWShelfCurve(void) {
    return [CAMediaTimingFunction functionWithControlPoints:0.2F :0.85F :0.2F :1];
}

void LWShelfAtOnce(NS_NOESCAPE dispatch_block_t change) {
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    change();
    [CATransaction commit];
}

CGFloat LWShelfSeenX(CALayer *layer) {
    return (layer.presentationLayer ?: layer).position.x;
}

BOOL LWShelfMoves(CALayer *layer) {
    let now = [layer convertTime:CACurrentMediaTime() fromLayer:nil];
    for (NSString *key in layer.animationKeys) {
        let animation = [layer animationForKey:key];
        if (![animation isKindOfClass:CAPropertyAnimation.class]) continue;
        // Core Animation may keep one for a while after its end. Without a beginning it starts with the next frame.
        let hasEnded = animation.beginTime > 0 && now >= animation.beginTime + animation.duration * MAX(1, animation.repeatCount);
        if (hasEnded) continue;
        NSString *path = ((CAPropertyAnimation *)animation).keyPath;
        for (NSString *measure in @[@"position", @"bounds", @"transform"]) if ([path hasPrefix:measure]) return YES;
    }
    return NO;
}

void LWShelfGlide(CALayer *layer, CGFloat from) { LWShelfGlideFor(layer, from, LWShelfMotionTime); }

void LWShelfGlideFor(CALayer *layer, CGFloat from, NSTimeInterval duration) {
    [layer removeAnimationForKey:@"glide"];
    let way = from - layer.position.x;
    if (fabs(way) < 0.01) return;

    let glide = [CABasicAnimation animationWithKeyPath:@"position.x"];
    glide.additive = YES;
    glide.fromValue = @(way);
    glide.toValue = @0;
    glide.duration = duration;
    glide.timingFunction = LWShelfCurve();
    [layer addAnimation:glide forKey:@"glide"];
}

void LWShelfFade(CALayer *layer, float opacity, NSTimeInterval duration, NSTimeInterval delay) {
    let seen = (layer.presentationLayer ?: layer).opacity;
    LWShelfAtOnce(^{
        layer.opacity = opacity;
        [layer removeAnimationForKey:@"fade"];
        if (duration <= 0) return;

        let fade = [CABasicAnimation animationWithKeyPath:@"opacity"];
        fade.fromValue = @(seen);
        fade.duration = duration;
        fade.beginTime = delay > 0 ? [layer convertTime:CACurrentMediaTime() fromLayer:nil] + delay : 0;
        fade.fillMode = kCAFillModeBackwards;
        fade.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
        [layer addAnimation:fade forKey:@"fade"];
    });
}

void LWShelfDissolve(CALayer *layer, NSTimeInterval duration) {
    let dissolve = CATransition.animation;
    dissolve.type = kCATransitionFade;
    dissolve.duration = duration;
    [layer addAnimation:dissolve forKey:kCATransition];
}
