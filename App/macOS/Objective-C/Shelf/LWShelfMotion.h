//
//  LWShelfMotion.h
//  How things move in the shelf window.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <QuartzCore/QuartzCore.h>

NS_ASSUME_NONNULL_BEGIN

/// The time in which spines glide to their places, in seconds.
FOUNDATION_EXPORT const NSTimeInterval LWShelfMotionTime;

/// The time in which a finished picture replaces another and in which contents change with reduced motion, in seconds.
FOUNDATION_EXPORT const NSTimeInterval LWShelfFadeTime;

/// The curve nearly every motion in the shelf follows: a quick start and a long run-out.
FOUNDATION_EXPORT CAMediaTimingFunction *LWShelfCurve(void);

/**
 Changes layers without the animation Core Animation adds by itself.

 @param change Sets the new values.
 */
FOUNDATION_EXPORT void LWShelfAtOnce(NS_NOESCAPE dispatch_block_t change);

/**
 Tells where a layer is seen right now, also in the middle of a motion.

 @param layer The layer.
 @return Its horizontal position in points.
 */
FOUNDATION_EXPORT CGFloat LWShelfSeenX(CALayer *layer);

/**
 Tells whether a layer changes its place or size right now, or will with the next frame.

 @param layer The layer.
 @return `NO` also whilst nothing but its colors, contents or opacity change.
 */
FOUNDATION_EXPORT BOOL LWShelfMoves(CALayer *_Nullable layer);

/**
 Lets a layer glide to the place it already has.

 Nothing but the position moves, so nothing is painted. A glide under way is replaced.

 @param layer The layer at its final place.
 @param from  The horizontal position it is seen at now, in points.
 */
FOUNDATION_EXPORT void LWShelfGlide(CALayer *layer, CGFloat from);

/**
 Lets a layer glide to the place it already has, in a time of its own.

 @param layer    The layer at its final place.
 @param from     The horizontal position it is seen at now, in points.
 @param duration The time in seconds.
 */
FOUNDATION_EXPORT void LWShelfGlideFor(CALayer *layer, CGFloat from, NSTimeInterval duration);

/**
 Lets a layer glide up or down to the place it already has.

 @param layer The layer at its final place.
 @param from  The vertical position it is seen at now, in points.
 @param delay The time before it starts, in seconds. Until then it is seen where it was.
 */
FOUNDATION_EXPORT void LWShelfGlideUpright(CALayer *layer, CGFloat from, NSTimeInterval delay);

/**
 Lets a layer spring out of its own middle, or shrink back into it.

 @param layer       The layer in its final size.
 @param isAppearing Whether it comes. One that goes stays out of sight afterwards, until somebody removes it.
 @param delay       The time before it starts, in seconds. One that comes is out of sight until then.
 @return The time the motion itself takes, in seconds.
 */
FOUNDATION_EXPORT NSTimeInterval LWShelfPop(CALayer *layer, BOOL isAppearing, NSTimeInterval delay);

/**
 Changes the opacity of a layer over time, starting from what is seen now.

 @param layer    The layer.
 @param opacity  The new opacity, from 0 to 1.
 @param duration The time in seconds. `0` changes it at once.
 @param delay    The time before it starts, in seconds.
 */
FOUNDATION_EXPORT void LWShelfFade(CALayer *layer, float opacity, NSTimeInterval duration, NSTimeInterval delay);

/**
 Lets the next change of a layer's contents dissolve instead of jump.

 @param layer    The layer whose contents or sublayers change directly afterwards.
 @param duration The time in seconds.
 */
FOUNDATION_EXPORT void LWShelfDissolve(CALayer *layer, NSTimeInterval duration);

NS_ASSUME_NONNULL_END
