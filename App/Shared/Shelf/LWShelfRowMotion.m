//
//  LWShelfRowMotion.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWShelfRowMotion.h"
#import "Macros.h"

static const NSTimeInterval kGlideTime = 0.6, kFadeTime = 0.34;
/// A book straightens, the others make room, and only then one leans.
static const NSTimeInterval kStraightenTime = 0.28, kRoomTime = 0.3, kLeanTime = 0.46;
/// A book that leans at least this far takes the whole time to straighten. Another one takes a part of it, but not less than this.
static const CGFloat kFullLean = 0.045, kShortestPart = 0.35;

/// The control points of a timing curve from (0, 0) to (1, 1).
typedef struct { double x1, y1, x2, y2; } LWCurve;
static const LWCurve kGlide = {0.2, 0.85, 0.2, 1}, kCross = {0.4, 0, 0.2, 1}, kStraighten = {0.45, 0, 0.45, 1}, kLean = {0.5, 0, 0.35, 1};

static double Bezier(double t, double a, double b) { return 3 * (1 - t) * (1 - t) * t * a + 3 * (1 - t) * t * t * b + t * t * t; }

/// The part of a way that lies behind after a part of its time.
static double Passed(LWCurve curve, double part) {
    if (part <= 0) return 0;
    if (part >= 1) return 1;
    double low = 0, high = 1;
    for (int i = 0; i < 40; i++) {
        let middle = (low + high) / 2;
        if (Bezier(middle, curve.x1, curve.x2) < part) low = middle;
        else high = middle;
    }
    return Bezier((low + high) / 2, curve.y1, curve.y2);
}

static CGFloat Between(CGFloat from, CGFloat to, double part) { return from + (to - from) * part; }

/// One book on its way.
@interface LWShelfWay : NSObject {
@public
    LWShelfSide side;
    NSUInteger index;
    CGFloat width;
    BOOL isGone, crosses;
    /// The left edge as if it stood upright, the angle and the presence: where each began, where it leads and when it began.
    CGFloat fromLeft, toLeft, fromAngle, toAngle, fromPresence, toPresence;
    NSTimeInterval angleBegan, presenceBegan;
    /// What is left of the difference to the pose before the last change, with its moment.
    CGFloat leftRest, angleRest;
    NSTimeInterval restBegan;
    /// What is seen at the moment that was computed last, and where the left edge would be without a push of its neighbors.
    CGFloat left, angle, presence, unpushed;
}
@end

@implementation LWShelfWay
@end

@implementation LWShelfRowMotion {
    NSMutableDictionary<NSString *, LWShelfWay *> *_ways;
    /// The books that stay, from left to right.
    NSArray<LWShelfWay *> *_standing;
    NSTimeInterval _began, _computed;
    /// The right edge of the row at the beginning and at the end.
    CGFloat _fromRight, _toRight, _height;
}

- (instancetype)init {
    if (!(self = [super init])) return nil;

    _ways = NSMutableDictionary.new;
    _standing = @[];
    _computed = NAN;
    return self;
}

- (NSSet<NSString *> *)books { return [NSSet setWithArray:_ways.allKeys]; }

- (void)forgetBook:(NSString *)identifier {
    if (_ways[identifier]->isGone) [_ways removeObjectForKey:identifier];
}

// MARK: - A new row

- (void)moveToRow:(LWShelfRow *)row left:(CGFloat)left at:(NSTimeInterval)time animated:(BOOL)isAnimated {
    if (!self.row || !isAnimated) {
        [self standInRow:row left:left];
        return;
    }
    [self computeAt:time];
    let right = Between(_fromRight, _toRight, Passed(kGlide, (time - _began) / kGlideTime));
    let isOther = [self needsWayToRow:row left:left];
    _row = row;
    _height = row.size.height;

    let standing = [NSMutableArray<LWShelfWay *> arrayWithCapacity:row.books.count];
    for (NSUInteger i = 0; i < row.books.count; i++) {
        let place = left + [row leftOfBookAtIndex:i];
        let side = (LWShelfSide)row.sides[row.books[i]].integerValue;
        var way = _ways[row.books[i]];
        if (!way) {
            way = LWShelfWay.new;
            way->side = side;
            way->left = [self startOfNewBookAtIndex:i place:place behind:standing.lastObject];
            way->presenceBegan = way->angleBegan = time;
            way->toPresence = 1;
            _ways[row.books[i]] = way;
        }
        else if (way->isGone) {
            way->fromPresence = way->presence;
            way->toPresence = 1;
            way->presenceBegan = time;
        }
        if (isOther) {
            way->fromLeft = way->left;
            way->crosses = way->side != side;
        }
        way->isGone = NO;
        way->index = i;
        way->side = side;
        way->toLeft = place;
        way->width = [row widthOfBookAtIndex:i];
        let angle = [row angleOfBookAtIndex:i];
        if (angle != way->toAngle) {
            way->fromAngle = way->angle;
            way->toAngle = angle;
            way->angleBegan = time;
        }
        [standing addObject:way];
    }
    for (LWShelfWay *way in _ways.allValues) {
        if (way->isGone || [standing containsObject:way]) continue;
        way->isGone = YES;
        way->fromLeft = way->toLeft = way->left;
        way->fromAngle = way->toAngle = way->angle;
        way->leftRest = way->angleRest = 0;
        way->fromPresence = way->presence;
        way->toPresence = 0;
        way->presenceBegan = time;
    }
    _standing = standing;
    if (isOther) {
        _began = time;
        _fromRight = right;
        _toRight = left + row.size.width;
    }
    [self keepWhatIsSeenAt:time];
}

- (void)standInRow:(LWShelfRow *)row left:(CGFloat)left {
    _row = row;
    _height = row.size.height;
    [_ways removeAllObjects];
    let standing = [NSMutableArray<LWShelfWay *> arrayWithCapacity:row.books.count];
    for (NSUInteger i = 0; i < row.books.count; i++) {
        let way = LWShelfWay.new;
        way->index = i;
        way->side = (LWShelfSide)row.sides[row.books[i]].integerValue;
        way->width = [row widthOfBookAtIndex:i];
        way->fromLeft = way->toLeft = left + [row leftOfBookAtIndex:i];
        way->fromAngle = way->toAngle = [row angleOfBookAtIndex:i];
        way->fromPresence = way->toPresence = 1;
        way->angleBegan = way->presenceBegan = way->restBegan = -HUGE_VAL;
        _ways[row.books[i]] = way;
        [standing addObject:way];
    }
    _standing = standing;
    _began = -HUGE_VAL;
    _fromRight = _toRight = left + row.size.width;
    _computed = NAN;
}

/// Whether any place differs from the one that is headed for already.
- (BOOL)needsWayToRow:(LWShelfRow *)row left:(CGFloat)left {
    if (row.books.count != _standing.count || left + row.size.width != _toRight) return YES;
    for (NSUInteger i = 0; i < row.books.count; i++) {
        let way = _ways[row.books[i]];
        if (!way || way->isGone || way->toLeft != left + [row leftOfBookAtIndex:i]) return YES;
    }
    return NO;
}

/// A new book begins at the edge of its neighbor, so it never covers one.
- (CGFloat)startOfNewBookAtIndex:(NSUInteger)index place:(CGFloat)place behind:(LWShelfWay *)before {
    let books = self.row.books;
    let side = self.row.sides[books[index]];
    let next = index + 1 < books.count && [self.row.sides[books[index + 1]] isEqual:side] ? _ways[books[index + 1]] : nil;
    if (next && !next->isGone) return next->left;
    return before && before->side == side.integerValue ? before->left + before->width : place;
}

/// Lets every book go on from the pose it had, whatever its neighbors make of it now.
- (void)keepWhatIsSeenAt:(NSTimeInterval)time {
    let lefts = [NSMutableArray<NSNumber *> new], angles = [NSMutableArray<NSNumber *> new];
    for (LWShelfWay *way in _standing) {
        [lefts addObject:@(way->left)];
        [angles addObject:@(way->angle)];
    }
    _computed = NAN;
    [self computeAt:time];
    [_standing enumerateObjectsUsingBlock:^(LWShelfWay *way, NSUInteger i, BOOL *stop) {
        let left = lefts[i].doubleValue - way->left, angle = angles[i].doubleValue - way->angle;
        if (fabs(left) < 1e-6 && fabs(angle) < 1e-9) return;
        way->leftRest = left + way->leftRest * (1 - Passed(kGlide, (time - way->restBegan) / kGlideTime));
        way->angleRest = angle + way->angleRest * (1 - Passed(kStraighten, (time - way->restBegan) / kStraightenTime));
        way->restBegan = time;
    }];
    _computed = NAN;
}

// MARK: - One moment

/// The time a book takes to straighten.
static NSTimeInterval StraightenTime(CGFloat angle) {
    return angle == 0 ? 0 : kStraightenTime * MIN(1, MAX(kShortestPart, fabs(angle) / kFullLean));
}

/// The angle on its own way, after a time.
static CGFloat Angle(LWShelfWay *way, NSTimeInterval passed) {
    let from = way->fromAngle, to = way->toAngle;
    if (from == to) return to;
    if (from * to > 0) return Between(from, to, Passed(kGlide, passed / kGlideTime));

    let straighten = StraightenTime(from);
    if (passed < straighten) return from * (1 - Passed(kStraighten, passed / straighten));
    return to * Passed(kLean, (passed - MAX(straighten, kRoomTime)) / kLeanTime);
}

/// The time until the angle is reached.
static NSTimeInterval AngleTime(LWShelfWay *way) {
    if (way->fromAngle == way->toAngle) return 0;
    if (way->fromAngle * way->toAngle > 0) return kGlideTime;
    let straighten = StraightenTime(way->fromAngle);
    return way->toAngle == 0 ? straighten : MAX(straighten, kRoomTime) + kLeanTime;
}

/// How much more room a book takes because it leans.
- (CGFloat)reachOf:(LWShelfWay *)way {
    return way->angle == 0 ? 0 : MAX(0, _height * sin(fabs(way->angle)) + way->width * (cos(way->angle) - 1));
}

/// Computes what is seen of every book. Asking twice for one moment costs nothing.
- (void)computeAt:(NSTimeInterval)time {
    if (time == _computed) return;

    _computed = time;
    let glide = Passed(kGlide, (time - _began) / kGlideTime), cross = Passed(kCross, (time - _began) / kGlideTime);
    for (LWShelfWay *way in _ways.allValues) {
        way->left = Between(way->fromLeft, way->toLeft, way->crosses ? cross : glide);
        way->angle = Angle(way, time - way->angleBegan);
        way->presence = Between(way->fromPresence, way->toPresence, Passed(kGlide, (time - way->presenceBegan) / kFadeTime));
    }
    var left = 0U;
    while (left < _standing.count && _standing[left]->side == LWShelfSideLeft) left++;
    [self fitLeft:left ? _standing[left - 1] : nil right:left < _standing.count ? _standing[left] : nil edge:Between(_fromRight, _toRight, glide)];
    [self pushFrom:0 to:left step:1];
    [self pushFrom:_standing.count to:left step:-1];
    for (LWShelfWay *way in _standing) {
        if (way->leftRest == 0 && way->angleRest == 0) continue;
        way->left += way->leftRest * (1 - Passed(kGlide, (time - way->restBegan) / kGlideTime));
        way->angle += way->angleRest * (1 - Passed(kStraighten, (time - way->restBegan) / kStraightenTime));
    }
}

/// Lets the two innermost books lean only as far as the room between them allows.
- (void)fitLeft:(LWShelfWay *)left right:(LWShelfWay *)right edge:(CGFloat)edge {
    let from = left ? left->left + left->width : -HUGE_VAL, to = right ? right->left : edge;
    let room = MAX(0, to - from);
    let reach = (left ? [self reachOf:left] : 0) + (right ? [self reachOf:right] : 0);
    if (reach <= room) return;
    if (left) left->angle *= room / reach;
    if (right) right->angle *= room / reach;
}

/// Moves the books of a group inward where one that leans needs more room. A gap takes up the push.
- (void)pushFrom:(NSUInteger)outer to:(NSUInteger)inner step:(NSInteger)step {
    LWShelfWay *before = nil;
    var push = 0.0;
    for (NSUInteger i = outer; i != inner; i += (NSUInteger)step) {
        let way = _standing[step > 0 ? i : i - 1];
        if (before) {
            let gap = step > 0 ? way->left - before->unpushed - before->width : before->unpushed - way->left - way->width;
            push = MAX(0, push + [self reachOf:before] - MAX(0, gap));
        }
        way->unpushed = way->left;
        way->left += step * push;
        before = way;
    }
}

- (LWShelfPose)poseOfBook:(NSString *)identifier at:(NSTimeInterval)time {
    let way = _ways[identifier];
    if (!way) return (LWShelfPose) {0};

    [self computeAt:time];
    // It stands on its lowest corner, and its upper one touches the neighbor.
    let sine = sin(fabs(way->angle)), cosine = cos(way->angle);
    let half = CGSizeMake((_height * sine + way->width * cosine) / 2, (_height * cosine + way->width * sine) / 2);
    let x = way->angle > 0 ? way->left + way->width - half.width : way->left + half.width;
    return (LWShelfPose) {{x, _height - half.height}, way->angle, way->width, way->presence};
}

- (NSTimeInterval)timeLeftAt:(NSTimeInterval)time {
    var end = _began + kGlideTime;
    for (LWShelfWay *way in _ways.allValues) {
        end = MAX(end, way->angleBegan + AngleTime(way));
        if (way->fromPresence != way->toPresence) end = MAX(end, way->presenceBegan + kFadeTime);
        if (way->leftRest != 0 || way->angleRest != 0) end = MAX(end, way->restBegan + kGlideTime);
    }
    return MAX(0, end - time);
}

- (NSTimeInterval)timeUntilUpright:(NSString *)identifier at:(NSTimeInterval)time {
    let way = _ways[identifier];
    if (!way || way->toAngle != 0) return 0;
    let rest = way->angleRest != 0 ? way->restBegan + kStraightenTime - time : 0;
    return MAX(0, MAX(rest, way->angleBegan + AngleTime(way) - time));
}

@end
