//
//  Created by Frank Gregor on 21/02/2017.
//  Copyright © 2017 LAYERED. All rights reserved.
//

#import "LWConstants.h"
#import "Podlive-Swift.h"

// A squircle keeps this share of its shorter edge as its corner, which is close to what macOS uses for
// an application icon and reads the same whatever size it is drawn at.

NSString *const LWDidChangeApplicationPresenceNotification = @"LWDidChangeApplicationPresenceNotification";
NSString *const LWDidChangeDesaturationSettingNotification = @"LWDidChangeDesaturationSettingNotification";
NSString *const LWDidChangeSpectrumSettingNotification = @"LWDidChangeSpectrumSettingNotification";
NSString *const LWDidChangeSpectrumStyleNotification = @"LWDidChangeSpectrumStyleNotification";
NSString *const LWDidChangePlayerTintSettingNotification = @"LWDidChangePlayerTintSettingNotification";


@implementation LWConstants

@end



// Autolayout
const CGFloat kOuterEdgeMargin       = 20.0;
const CGFloat kInnerEdgeMargin       = 8.0;
const CGFloat kInnerEdgeDoubleMargin = kInnerEdgeMargin * 2;

#define kWindowCornerRadiusOnTwentySeven 16.0
#define kGridEdgePadding                 10.0
#define kGridItemBadgeRingWidth         4.0
#define kGridItemBadgeOverhang          (1.5 * kGridItemBadgeRingWidth)

// How far the shadow under a cover reaches past it, which is its blur plus how far it is dropped.
#define kCoverShadowRadius               4.0
#define kCoverShadowDrop                 1.0
#define kCoverShadowReach                (kCoverShadowRadius + kCoverShadowDrop)

// How far anything leans out past a cover, which is whichever of the two reaches further. A ternary
// rather than MAX, which is a statement expression and cannot initialise a constant at file scope.
#define kGridItemLeanOut                 (kGridItemBadgeOverhang > kCoverShadowReach ? kGridItemBadgeOverhang : kCoverShadowReach)

const CGFloat kLWGridEdgePadding    = kGridEdgePadding;
const CGFloat kLWGridClipInset      = kGridEdgePadding - kGridItemLeanOut;
const CGFloat kLWCornerRadius       = kWindowCornerRadiusOnTwentySeven - kGridEdgePadding;

// The grid and the Swift About panel use the same radius from `WindowCorner.swift`.
CGFloat LWWindowCornerRadius(NSWindow *window) {
    return [LWWindowCorner radiusOf:window];
}

// A nested corner is the outer one less the distance to it. Clamped, because an element further in
// than the radius sits past the curve altogether and is square.
CGFloat LWGridItemCornerRadius(NSWindow *window) {
    return MAX(LWWindowCornerRadius(window) - kLWGridEdgePadding, 0.0);
}

CGFloat LWGridClipCornerRadius(NSWindow *window) {
    return MAX(LWWindowCornerRadius(window) - kLWGridClipInset, 0.0);
}


// MARK: - Motion

// Where an arrival turns round, as a share of the distance it has left to go. It carries an eighth of
// that distance past where it stops, comes back half as far short, carries past again by half of that
// and settles, which is two bounces the eye can follow.
//
// Written out rather than solved from a spring, because a spring ties the two together: its bounces
// fade by one fixed ratio, so a second one big enough to see costs a first one three times this size.
static const CGFloat kArrivalTurningPoints[] = { 1.0, -0.12, 0.06, -0.03, 0.0 };

// How long the arrival takes to get from one of those points to the next.
#define kArrivalTurnDuration 0.16
#define kArrivalTurnCount    4

_Static_assert(sizeof(kArrivalTurningPoints) / sizeof(CGFloat) == kArrivalTurnCount + 1,
               "Every turn of the arrival goes from one point to the next, so there is one more point than there are turns");

const NSTimeInterval kLWArrivalDuration = kArrivalTurnDuration * kArrivalTurnCount;

// Leaving is quicker and accelerates towards the end, harder than gravity would take it: an eighth of
// the distance in the first half of the time, against the quarter a dropped thing covers.
const NSTimeInterval kLWDepartureDuration = 0.30;

// Stated once, because the curve is both handed to Core Animation and solved below, and the two have
// to be the same curve. Both control points sit on zero, which is what makes it start at a standstill.
#define kDepartureCurveFirstX  0.32
#define kDepartureCurveSecondX 0.67

// The other way about: both points sit on one, which is what makes a movement set off at full speed
// and ease to a stop. Stated once for the same reason.
#define kSettlingCurveFirstX  0.33
#define kSettlingCurveSecondX 0.68

// How many times the departure curve is halved to find the parameter belonging to a moment in time.
// Twenty brings the error below a millionth, which is far under a point of travel.
static const NSUInteger kDepartureCurveRefinements = 20;

CGFloat LWArrivalRemainder(NSTimeInterval elapsed) {
    let position = MIN(MAX(elapsed / kArrivalTurnDuration, 0.0), (double)kArrivalTurnCount);
    let turn = (NSUInteger)MIN(floor(position), (double)(kArrivalTurnCount - 1));
    let progress = position - turn;

    let from = kArrivalTurningPoints[turn];
    let to = kArrivalTurningPoints[turn + 1];

    // Half a cosine from one point to the next, which leaves the curve standing still at every turn,
    // the way anything that reverses direction does.
    return ((from + to) / 2) + (((from - to) / 2) * cos(M_PI * progress));
}

NSArray<NSNumber *> *LWArrivalRemainderSamples(NSUInteger count) {
    let samples = [NSMutableArray arrayWithCapacity:count];

    for (NSUInteger index = 0; index < count; index++) {
        [samples addObject:@(LWArrivalRemainder(kLWArrivalDuration * index / (count - 1)))];
    }

    return samples;
}

CAMediaTimingFunction *LWDepartureCurve(void) {
    return [CAMediaTimingFunction functionWithControlPoints:kDepartureCurveFirstX :0.0 :kDepartureCurveSecondX :0.0];
}

CAMediaTimingFunction *LWSettlingCurve(void) {
    return [CAMediaTimingFunction functionWithControlPoints:kSettlingCurveFirstX :1.0 :kSettlingCurveSecondX :1.0];
}

// One axis of a cubic Bézier that starts at zero and ends at one, which is the shape a timing function
// has. The middle two points carry the curve; the outer two are fixed.
static CGFloat LWBezierAxis(CGFloat parameter, CGFloat first, CGFloat second) {
    let inverse = 1.0 - parameter;

    return (3.0 * inverse * inverse * parameter * first)
         + (3.0 * inverse * parameter * parameter * second)
         + (parameter * parameter * parameter);
}

// A timing function is a curve through time, not a function of it, so the parameter belonging to a
// moment has to be found before the value at that moment can be read. The curve rises without ever
// falling, so halving the interval finds it, and needs no derivative to go wrong at the flat ends.
static CGFloat LWBezierProgress(CGFloat fraction, CGFloat firstX, CGFloat firstY, CGFloat secondX, CGFloat secondY) {
    CGFloat lower = 0.0;
    CGFloat upper = 1.0;
    for (NSUInteger refinement = 0; refinement < kDepartureCurveRefinements; refinement++) {
        let middle = (lower + upper) / 2;
        if (LWBezierAxis(middle, firstX, secondX) < fraction) {
            lower = middle;
        }
        else {
            upper = middle;
        }
    }

    return LWBezierAxis((lower + upper) / 2, firstY, secondY);
}

CGFloat LWDepartureProgress(NSTimeInterval elapsed) {
    let fraction = MIN(MAX(elapsed / kLWDepartureDuration, 0.0), 1.0);

    return LWBezierProgress(fraction, kDepartureCurveFirstX, 0.0, kDepartureCurveSecondX, 0.0);
}

CGFloat LWSettlingProgress(NSTimeInterval elapsed, NSTimeInterval duration) {
    let fraction = (duration > 0.0 ? MIN(MAX(elapsed / duration, 0.0), 1.0) : 1.0);

    return LWBezierProgress(fraction, kSettlingCurveFirstX, 1.0, kSettlingCurveSecondX, 1.0);
}

// Not quite nothing, because a layer scaled to zero has nothing to grow out of and arrives without the
// first part of its travel.
static const CGFloat kPopHiddenScale = 0.01;

// The spring something pops in on. Lightly damped on purpose: it comes in with more speed than it needs,
// carries about a quarter past its size and drops back. Damped near critical the overshoot comes to a
// single pixel, which is a change of size rather than a bounce.
static const CGFloat kPopSpringMass = 1.0;
static const CGFloat kPopSpringStiffness = 420.0;
static const CGFloat kPopSpringDamping = 17.0;
static const CGFloat kPopSpringInitialVelocity = 6.0;

// How finely that spring is sampled when it is played backwards. Enough that the steps between the
// samples are smaller than anything the eye follows.
static const NSUInteger kPopSpringSampleCount = 120;

// It counts as arrived once it is this close to its size. Going in, that last stretch is invisible.
// Coming out it is played first, and half a second of something sitting perfectly still is the whole of
// what the movement looks like it did.
static const CGFloat kPopSettledTolerance = 0.5;

CATransform3D LWScaleAboutCentre(NSSize size, CGFloat scale) {
    CATransform3D transform = CATransform3DMakeTranslation(size.width / 2, size.height / 2, 0.0);
    transform = CATransform3DScale(transform, scale, scale, 1.0);

    return CATransform3DTranslate(transform, -size.width / 2, -size.height / 2, 0.0);
}

// The path that spring travels, sampled at even intervals and cut where it has arrived. Core Animation
// solves it for itself on the way in and offers no way to ask it what it did, so it is worked out here,
// which is what makes it reversible.
static NSArray<NSNumber *> *LWPopSpringSamples(NSTimeInterval duration, CGFloat edgeLength) {
    let samples = [NSMutableArray arrayWithCapacity:kPopSpringSampleCount];

    // Integrated in far smaller steps than are sampled, because the spring is stiff and a coarse step
    // would wander off the curve it is meant to be following.
    let stepCount = kPopSpringSampleCount * 40;
    let step = duration / stepCount;

    CGFloat position = kPopHiddenScale;
    CGFloat velocity = kPopSpringInitialVelocity * (1.0 - kPopHiddenScale);
    NSUInteger lastMovingSample = 0;

    for (NSUInteger index = 0; index <= stepCount; index++) {
        if (index % 40 == 0) {
            if (fabs(position - 1.0) * edgeLength >= kPopSettledTolerance) {
                lastMovingSample = samples.count;
            }
            [samples addObject:@(position)];
        }

        let acceleration = ((-kPopSpringStiffness * (position - 1.0)) - (kPopSpringDamping * velocity)) / kPopSpringMass;
        velocity += acceleration * step;
        position += velocity * step;
    }

    // One sample past the last moving one, which is the first that counts as arrived.
    return [samples subarrayWithRange:NSMakeRange(0, MIN(lastMovingSample + 2, samples.count))];
}

NSString *const kLWGridItemPopAnimationKey = @"LWGridItemPop";

CAKeyframeAnimation *LWPopAnimation(NSSize size, BOOL appearing) {
    let spring = [CASpringAnimation animationWithKeyPath:@"transform"];
    spring.mass = kPopSpringMass;
    spring.stiffness = kPopSpringStiffness;
    spring.damping = kPopSpringDamping;
    spring.initialVelocity = kPopSpringInitialVelocity;

    let scales = LWPopSpringSamples(spring.settlingDuration, size.width);
    let transforms = [NSMutableArray arrayWithCapacity:scales.count];
    for (NSNumber *scale in scales) {
        [transforms addObject:[NSValue valueWithCATransform3D:LWScaleAboutCentre(size, scale.doubleValue)]];
    }

    let travel = [CAKeyframeAnimation animationWithKeyPath:@"transform"];
    travel.values = (appearing ? transforms : transforms.reverseObjectEnumerator.allObjects);

    // Less than the settling duration, because everything after it has visibly arrived is cut.
    travel.duration = spring.settlingDuration * (scales.count - 1) / kPopSpringSampleCount;
    travel.calculationMode = kCAAnimationLinear;
    travel.fillMode = kCAFillModeForwards;
    travel.removedOnCompletion = NO;

    return travel;
}

const CGFloat kLWToolbarSymbolPointSize = 16.0;
// AppKit's unified toolbar bezel is 36 pt tall. Match its width to avoid a vertical capsule.
const CGFloat kLWToolbarItemHeight = 36.0;
const CGFloat kLWToolbarSymbolInkHeight = 14.0;
const CGFloat kLWGridItemBadgeOutlineWidth    = 2.0;
const CGFloat kLWGridItemBadgeRingWidth  = kGridItemBadgeRingWidth;
const CGFloat kLWGridItemBadgeOverhang   = kGridItemBadgeOverhang;

const CGFloat kLWCoverShadowRadius  = kCoverShadowRadius;
const CGFloat kLWCoverShadowDrop    = kCoverShadowDrop;
const CGFloat kLWCoverShadowOpacity = 0.22;

const CGFloat kLWGridItemBadgeGap       = 4.0;
const CGFloat kLWBadgeShapeHeight       = 26.0;
const CGFloat kLWBadgeSymbolPointSize   = 16.0;

NSString *const kLWListenersSymbolName   = @"headphones.circle.fill";
NSString *const kLWPlayingTimeSymbolName = @"deskclock.fill";

// Smaller than the mark the follow button used to carry, which was as wide as the play button beside
// it and read as another thing to press rather than as something laid on the cover. The glyph sits on
// it in the same proportion the badge on the corner uses.
const CGFloat kLWOverlayButtonDiameter       = 28.0;
const CGFloat kLWOverlayButtonGlyphPointSize = 28.0 * (16.0 / 26.0);
const CGFloat kLWOverlayButtonHitSlack       = 10.0;
const CGFloat kLWStateBadgeFontSize          = 13.0;
const CGFloat kLWStateBadgePaddingHorizontal = 8.0;



// Push Notifications
NSString *const LWPushNotificationChannelStateUpdated         = @"LWPushNotificationChannelStateUpdated";
NSString *const LWPushNotificationChannelListenerCountUpdated = @"LWPushNotificationChannelListenerCountUpdated";


// Internal Notifications
NSString *const LWUserUpdatedNotification                     = @"LWUserUpdatedNotification";
NSString *const LWChannelSubscriptionUpdatedNotification      = @"LWChannelSubscriptionUpdatedNotification";
NSString *const LWChannelFollowerCountUpdatedNotification     = @"LWChannelFollowerCountUpdatedNotification";

NSString *const LWLogInSuccessNotification                    = @"LWLogInSuccessNotification";
NSString *const LWLogInFailureNotification                    = @"LWLogInFailureNotification";
NSString *const LWSignUpSuccessNotification                   = @"LWSignUpSuccessNotification";
NSString *const LWSignUpFailureNotification                   = @"LWSignUpFailureNotification";
NSString *const LWLogOutNotification                          = @"LWLogOutNotification";
NSString *const LWUserSessionRecoveredNotification          = @"LWUserSessionRecoveredNotification";


// Parse Notifications
NSString *const LWParseRealtimeNotifications                       = @"realtimeNotifications";


// NSUserDefaults


// Player
NSString *const LWPlayerDidStartPlayingNotification       = @"LWPlayerDidStartPlayingNotification";
NSString *const LWPlayerDidChangedChannelNotification     = @"LWPlayerDidChangedChannelNotification";
NSString *const LWPlayerDidPausePlayingNotification       = @"LWPlayerDidPausePlayingNotification";
NSString *const LWPlayerDidStopPlayingNotification        = @"LWPlayerDidStopPlayingNotification";
NSString *const LWPlayerDidResumePlayingNotification      = @"LWPlayerDidResumePlayingNotification";
NSString *const LWPlayerErrorPlayingNotification          = @"LWPlayerErrorPlayingNotification";
NSString *const LWPlayerDidChangeAirPlayDestinationNotification = @"LWPlayerDidChangeAirPlayDestinationNotification";


// Parse field names
NSString *const kChannelsKeyPath                           = @"channels";
NSString *const kUserKeyPath                               = @"user";


// userInfo Dictionary Keys
NSString *const kUserInfoPlayingChannelKey                 = @"playingChannel";
NSString *const kUserInfoReplacedChannelKey                = @"replacedChannel";

NSString *const kUserInfoChannelIdKey                      = @"channelId";
// The same name the silent push gives it, so one key means one thing on both routes.
NSString *const kUserInfoChannelStateKey                   = @"newState";
NSString *const kUserInfoListenerCountKey                  = @"listenerCount";
NSString *const kUserInfoFollowerCountKey                  = @"followerCount";


// main window toolbar item identifiers
NSString *const kLWChannelFilterIdentifier      = @"ChannelFilterIdentifier";
NSString *const kLWToolbarSearchFieldIdentifier = @"ToolbarSearchFieldIdentifier";
NSString *const kLWToolbarLoginButtonIdentifier = @"ToolbarLoginButtonIdentifier";
