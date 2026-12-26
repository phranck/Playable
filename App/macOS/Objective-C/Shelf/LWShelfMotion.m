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

void LWShelfGlideUpright(CALayer *layer, CGFloat from, NSTimeInterval delay) {
    [layer removeAnimationForKey:@"glide upright"];
    let way = from - layer.position.y;
    if (fabs(way) < 0.01) return;

    let glide = [CABasicAnimation animationWithKeyPath:@"position.y"];
    glide.additive = YES;
    glide.fromValue = @(way);
    glide.toValue = @0;
    glide.duration = LWShelfMotionTime;
    glide.beginTime = [layer convertTime:CACurrentMediaTime() fromLayer:nil] + delay;
    glide.fillMode = kCAFillModeBackwards;
    glide.timingFunction = LWShelfCurve();
    [layer addAnimation:glide forKey:@"glide upright"];
}

// MARK: - Popping

/// A layer scaled to zero has nothing to grow out of and would arrive without the first part of its way.
static const CGFloat kPopHiddenScale = 0.01;

/// The spring is lightly damped, so it carries a little past the final size and drops back.
static const CGFloat kPopMass = 1, kPopStiffness = 420, kPopDamping = 17, kPopVelocity = 6;

/// How finely the spring is sampled, and how many steps are worked out for each sample.
static const NSUInteger kPopSamples = 120, kPopSteps = 40;

/// It has arrived once it is this close to its size, in points. Played backwards, the rest would be a layer that stands still.
static const CGFloat kPopTolerance = 0.5;

/// The scales of the spring at even intervals, up to where it has arrived. Core Animation tells nobody its way, and without it nothing can be played backwards.
static NSArray<NSNumber *> *LWPopScales(NSTimeInterval duration, CGFloat edge) {
    let samples = [NSMutableArray<NSNumber *> arrayWithCapacity:kPopSamples];
    let step = duration / (kPopSamples * kPopSteps);
    CGFloat position = kPopHiddenScale, velocity = kPopVelocity * (1 - kPopHiddenScale);
    NSUInteger lastMoving = 0;
    for (NSUInteger i = 0; i <= kPopSamples * kPopSteps; i++) {
        if (i % kPopSteps == 0) {
            if (fabs(position - 1) * edge >= kPopTolerance) lastMoving = samples.count;
            [samples addObject:@(position)];
        }
        velocity += (-kPopStiffness * (position - 1) - kPopDamping * velocity) / kPopMass * step;
        position += velocity * step;
    }
    return [samples subarrayWithRange:NSMakeRange(0, MIN(lastMoving + 2, samples.count))];
}

NSTimeInterval LWShelfPop(CALayer *layer, BOOL isAppearing, NSTimeInterval delay) {
    let spring = [CASpringAnimation animationWithKeyPath:@"transform"];
    spring.mass = kPopMass;
    spring.stiffness = kPopStiffness;
    spring.damping = kPopDamping;
    spring.initialVelocity = kPopVelocity;

    let size = layer.bounds.size;
    // AppKit anchors the layer of a view in its corner.
    let x = (0.5 - layer.anchorPoint.x) * size.width, y = (0.5 - layer.anchorPoint.y) * size.height;
    let scales = LWPopScales(spring.settlingDuration, size.width);
    let transforms = [NSMutableArray<NSValue *> arrayWithCapacity:scales.count];
    for (NSNumber *scale in scales) {
        let grown = CATransform3DScale(CATransform3DMakeTranslation(x, y, 0), scale.doubleValue, scale.doubleValue, 1);
        [transforms addObject:[NSValue valueWithCATransform3D:CATransform3DTranslate(grown, -x, -y, 0)]];
    }
    let pop = [CAKeyframeAnimation animationWithKeyPath:@"transform"];
    pop.values = isAppearing ? transforms : transforms.reverseObjectEnumerator.allObjects;
    pop.duration = spring.settlingDuration * (scales.count - 1) / kPopSamples;
    pop.calculationMode = kCAAnimationLinear;
    pop.beginTime = [layer convertTime:CACurrentMediaTime() fromLayer:nil] + delay;
    pop.fillMode = isAppearing ? kCAFillModeBackwards : kCAFillModeForwards;
    pop.removedOnCompletion = isAppearing;
    [layer addAnimation:pop forKey:@"pop"];
    return pop.duration;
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
