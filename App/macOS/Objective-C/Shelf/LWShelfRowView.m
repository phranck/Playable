//
//  LWShelfRowView.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWShelfRowView.h"
#import "LWShelfMotion.h"
#import "LWShelfPictures.h"
#import "LWShelfRowMotion.h"
#import "Macros.h"

/// Moments per second that are computed for a motion. Core Animation connects them.
static const double kMoments = 120;
/// The dark edges that tell of books beyond them: how wide, how dark, and how far to scroll until they are complete.
static const CGFloat kEdgeWidth = 30, kEdgeStrength = 0.68, kEdgeWay = 24;
/// The shadow of the rail on the wall.
static const CGFloat kRailShadowWidth = 14, kRailShadowStrength = 0.4;
static const NSTimeInterval kShadeFade = 0.3, kAppearanceTime = 0.5;
/// How far one notch of a mouse wheel scrolls, in points.
static const CGFloat kWheelStep = 40;

/// What lies above what among the books. Everything further right covers its left neighbor.
static const CGFloat kLevelShades = -3, kLevelFloor = -2, kLevelGone = -1, kLevelArriving = -0.5, kLevelForward = 1000, kLevelRaised = 2000;

/// Holds everything that is scrolled.
@interface LWShelfRowContent : NSView
@end

@implementation LWShelfRowContent
- (BOOL)isFlipped { return YES; }
- (BOOL)mouseDownCanMoveWindow { return NO; }
/// The wall between the books belongs to the shelf.
- (NSView *)hitTest:(NSPoint)point {
    let hit = [super hitTest:point];
    return hit == self ? nil : hit;
}
@end

/// A book with its shadow.
@interface LWShelfStand : NSObject
@property (nonatomic, strong) LWBookSpineView *spine;
/// Moves exactly like the spine, but lies below all books. Its picture is its only sublayer.
@property (nonatomic, strong) CALayer *shade;
@property (nonatomic) CGFloat level;
/// Whether it is still on its way out from behind its neighbors.
@property (nonatomic) BOOL arrives;
@end

@implementation LWShelfStand
@end

@implementation LWShelfRowView {
    LWShelfRowMotion *_motion;
    NSMutableDictionary<NSString *, LWShelfStand *> *_stands;
    LWShelfRowContent *_content;
    CALayer *_railShadow, *_floor;
    NSString *_shown;
    CAGradientLayer *_edgeBefore, *_edgeBehind;
    /// The top of the books and their height, in points.
    CGFloat _top, _height;
    /// The clock of the motion stood at `_began` when the last one was asked for at `_asked`. An animation of it tells since when it runs.
    NSTimeInterval _began, _asked, _started;
    __weak CALayer *_runner;
    /// Whether somebody arranged the groups of the last row.
    BOOL _isArranged;
    NSDictionary<NSString *, NSNumber *> *_remembered;
    /// Counts the arrangements.
    NSUInteger _arranged;
}

- (instancetype)initWithFrame:(NSRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;

    _motion = LWShelfRowMotion.new;
    _stands = NSMutableDictionary.new;
    self.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    self.autoresizesSubviews = NO;
    self.wantsLayer = YES;
    _railShadow = CALayer.layer;
    [self.layer addSublayer:_railShadow];
    _content = [[LWShelfRowContent alloc] initWithFrame:self.bounds];
    _content.wantsLayer = YES;
    [self addSubview:_content];
    _content.layer.zPosition = 1;
    _floor = CALayer.layer;
    _floor.zPosition = kLevelFloor;
    [_content.layer addSublayer:_floor];
    _edgeBefore = CAGradientLayer.layer;
    _edgeBehind = CAGradientLayer.layer;
    for (CAGradientLayer *edge in @[_edgeBefore, _edgeBehind]) {
        let isBefore = edge == _edgeBefore;
        let colors = [NSMutableArray new];
        for (NSNumber *part in @[@1, @0.42, @0]) [colors addObject:(id)[NSColor colorWithWhite:0 alpha:kEdgeStrength * part.doubleValue].CGColor];
        edge.colors = colors;
        edge.locations = @[@0, @0.38, @1];
        edge.startPoint = CGPointMake(isBefore ? 0 : 1, 0.5);
        edge.endPoint = CGPointMake(isBefore ? 1 : 0, 0.5);
        edge.opacity = 0;
        edge.zPosition = 2;
        [self.layer addSublayer:edge];
    }
    return self;
}

- (BOOL)isFlipped { return YES; }
- (BOOL)mouseDownCanMoveWindow { return NO; }

/// The wall between the books belongs to the shelf, and so does a rail with a book behind it.
- (NSView *)hitTest:(NSPoint)point {
    if (!CGRectContainsPoint(self.room, [self convertPoint:point fromView:self.superview])) return nil;
    let hit = [super hitTest:point];
    return hit == self ? nil : hit;
}

// MARK: - Arranging

- (void)arrangeSpines:(NSArray<LWBookSpineView *> *)spines
              upright:(NSSet<NSString *> *)upright
                sides:(NSDictionary<NSString *, NSNumber *> *)sides
                 room:(CGRect)room
                books:(CGRect)books
              showing:(NSString *)shown
             animated:(BOOL)isAnimated {
    let order = [NSMutableArray<NSString *> arrayWithCapacity:spines.count], bookIDs = [NSMutableArray<NSString *> arrayWithCapacity:spines.count];
    for (LWBookSpineView *spine in spines) {
        [order addObject:spine.podcast.identifier];
        [bookIDs addObject:spine.podcast.bookID];
    }
    let now = self.now;
    let row = [[LWShelfRow alloc] initWithBooks:order bookIDs:bookIDs upright:upright
                                             sides:sides ?: self.sidesToKeep exactly:sides != nil size:books.size];
    _isArranged = sides != nil;
    let seen = LWShelfSeenX(_edgeBefore), seenBehind = LWShelfSeenX(_edgeBehind), seenShadow = LWShelfSeenX(_railShadow);
    let isNew = shown && ![shown isEqualToString:_shown];

    _room = room;
    _top = CGRectGetMinY(books);
    _height = CGRectGetHeight(books);
    _shown = [shown copy];
    [_motion moveToRow:row left:CGRectGetMinX(books) at:now animated:isAnimated];
    [self forgetWhatWasDropped];

    LWShelfAtOnce(^{
        for (NSUInteger i = 0; i < spines.count; i++) [self standSpine:spines[i] atIndex:i animated:isAnimated];
        [self orderSpines:spines];
        for (NSString *identifier in self->_stands) {
            if ([order containsObject:identifier]) continue;
            let gone = self->_stands[identifier];
            gone.spine.leaving = YES;
            gone.level = gone.spine.layer.zPosition = kLevelGone;
        }
        [self playFrom:now];
        [self liftArrivedBooks];

        let bottom = CGRectGetMaxY(books);
        self->_edgeBefore.frame = CGRectMake(CGRectGetMinX(room), 0, kEdgeWidth, bottom);
        self->_edgeBehind.frame = CGRectMake(CGRectGetMaxX(room) - kEdgeWidth, 0, kEdgeWidth, bottom);
        self->_railShadow.frame = CGRectMake(CGRectGetMinX(room), 0, kRailShadowWidth, bottom);
        self->_railShadow.hidden = !spines.count;
        [self glide:self->_edgeBefore from:seen animated:isAnimated];
        [self glide:self->_edgeBehind from:seenBehind animated:isAnimated];
        [self glide:self->_railShadow from:seenShadow animated:isAnimated];
        // As wide as anything the row can be scrolled or glide to.
        self->_floor.frame = [LWShelfPictures frameOfFloorBelow:bottom width:3 * NSWidth(self.bounds) + row.overflow];

        let index = isNew ? [order indexOfObject:shown] : NSNotFound;
        let scroll = MIN(self.scroll, row.overflow);
        [self scrollTo:index == NSNotFound ? scroll : [row scrollShowingBookAtIndex:index from:scroll] animated:isAnimated];
    });
}

/// The groups the books keep where the row divides them. Those of somebody's own order say nothing about any other order.
- (NSDictionary<NSString *, NSNumber *> *)sidesToKeep { return (_isArranged ? _remembered : _motion.row.sides) ?: @{}; }

- (void)setRemembersSides:(BOOL)remembersSides {
    _remembersSides = remembersSides;
    _remembered = remembersSides && !_isArranged ? _motion.row.sides : nil;
}

- (LWShelfRow *)row { return _motion.row; }

- (void)glide:(CALayer *)layer from:(CGFloat)seen animated:(BOOL)isAnimated {
    if (isAnimated) LWShelfGlide(layer, seen);
    else [layer removeAnimationForKey:@"glide"];
}

/// Without a motion only the books of the new row have a pose, and the others are of no use any more.
- (void)forgetWhatWasDropped {
    let known = _motion.books;
    for (NSString *identifier in _stands.allKeys) {
        if ([known containsObject:identifier]) continue;
        let stand = _stands[identifier];
        [stand.shade removeFromSuperlayer];
        [_stands removeObjectForKey:identifier];
        // The shelf may still need the spine for the book that is outside.
        stand.spine.leaving = YES;
        stand.spine.shade = nil;
    }
}

- (void)standSpine:(LWBookSpineView *)spine atIndex:(NSUInteger)index animated:(BOOL)isAnimated {
    let identifier = spine.podcast.identifier;
    var stand = _stands[identifier];
    if (!stand) {
        stand = LWShelfStand.new;
        stand.spine = spine;
        stand.arrives = YES;
        stand.shade = CALayer.layer;
        stand.shade.zPosition = kLevelShades;
        stand.shade.anchorPoint = CGPointZero;
        [_content.layer addSublayer:stand.shade];
        let picture = CALayer.layer;
        picture.contents = LWShelfPictures.bookShadow;
        picture.contentsCenter = LWShelfPictures.middleOfBookShadow;
        picture.opacity = spine.isOut ? 0 : 1;
        [stand.shade addSublayer:picture];
        _stands[identifier] = stand;

        @weakify(self, stand);
        spine.shade = picture;
        spine.raise = ^(BOOL isRaised) { @strongify(self, stand); if (stand) [self raise:stand by:isRaised]; };
        spine.didFocus = ^{ @strongify(self); [self showBook:identifier animated:!self.prefersNoMotion]; };
    }
    if (spine.superview != _content) [_content addSubview:spine];
    spine.leaving = NO;
    stand.arrives &= isAnimated;
    stand.level = stand.arrives ? kLevelArriving : (spine.isForward ? kLevelForward : 0) + (CGFloat)index;
    if (spine.layer.zPosition < kLevelRaised) spine.layer.zPosition = stand.level;

    let size = CGSizeMake([_motion.row widthOfBookAtIndex:index], _height);
    stand.shade.bounds = (CGRect) {CGPointZero, size};
    stand.shade.sublayers.firstObject.frame = [LWShelfPictures frameOfShadowOfBook:size];
}

static NSComparisonResult ComparePlaces(NSView *a, NSView *b, void *places) {
    let order = (__bridge NSMapTable<NSView *, NSNumber *> *)places;
    // One that left has no place any more and comes first.
    return [[order objectForKey:a] ?: @-1 compare:[order objectForKey:b] ?: @-1];
}

/// The order of the views is the order for VoiceOver, for the tabulator key and for clicks. Sorting takes no view out, so the focus stays.
- (void)orderSpines:(NSArray<LWBookSpineView *> *)spines {
    let places = [NSMapTable<NSView *, NSNumber *> strongToStrongObjectsMapTable];
    for (NSUInteger i = 0; i < spines.count; i++) [places setObject:@(i) forKey:spines[i]];
    var last = -1;
    var isOrdered = YES;
    for (NSView *view in _content.subviews) {
        let place = [places objectForKey:view];
        if (!place) continue;
        isOrdered &= place.intValue > last;
        last = place.intValue;
    }
    if (!isOrdered) [_content sortSubviewsUsingFunction:ComparePlaces context:(__bridge void *)places];
}

/// A new book lies below all others until the row is at rest, and then above its left neighbor like every other one.
- (void)liftArrivedBooks {
    let arranged = ++_arranged;
    if (![[_stands.allValues valueForKey:@"arrives"] containsObject:@YES]) return;

    @weakify(self);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(self.timeLeft * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        @strongify(self);
        if (!self || arranged != self->_arranged) return;
        LWShelfAtOnce(^{ [self liftBooks]; });
    });
}

- (void)liftBooks {
    let books = _motion.row.books;
    for (NSUInteger i = 0; i < books.count; i++) {
        let stand = _stands[books[i]];
        if (!stand.arrives) continue;
        stand.arrives = NO;
        stand.level = (stand.spine.isForward ? kLevelForward : 0) + (CGFloat)i;
        if (stand.spine.layer.zPosition < kLevelRaised) stand.spine.layer.zPosition = stand.level;
    }
}

- (void)removeSpine:(LWBookSpineView *)spine {
    let identifier = spine.podcast.identifier;
    let stand = _stands[identifier];
    [spine removeFromSuperview];
    if (stand.spine != spine) return;

    [stand.shade removeFromSuperlayer];
    [_stands removeObjectForKey:identifier];
    [_motion forgetBook:identifier];
}

/// A book lies above the others as long as it is higher than they are.
- (void)raise:(LWShelfStand *)stand by:(BOOL)isRaised {
    if (isRaised) {
        LWShelfAtOnce(^{ stand.spine.layer.zPosition = kLevelRaised; });
        return;
    }
    @weakify(stand);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, BOOK_HOVER_MS * (int64_t)NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        @strongify(stand);
        if (stand && !stand.spine.spine.isOver && !stand.spine.listen.isOver) LWShelfAtOnce(^{ stand.spine.layer.zPosition = stand.level; });
    });
}

// MARK: - Motion

/// The present moment on the clock of the motion. It stands still until Core Animation has begun to play, like everything it plays.
- (NSTimeInterval)now {
    if (_started <= 0) {
        let way = [_runner animationForKey:@"way"];
        if (way && way.beginTime <= 0) return _began;
        // Without an animation nothing had to move, or it is over already.
        _started = way ? way.beginTime : _asked;
    }
    return _began + MAX(0, CACurrentMediaTime() - _started);
}

/// The upper left corner of a book as it is seen, which is where AppKit holds its layer.
static CGPoint Corner(LWShelfPose pose, CGFloat height) {
    let sine = sin(pose.angle), cosine = cos(pose.angle);
    return CGPointMake(pose.middle.x - pose.width / 2 * cosine + height / 2 * sine, pose.middle.y - pose.width / 2 * sine - height / 2 * cosine);
}

/// Gives every book its last pose and plays the way there.
- (void)playFrom:(NSTimeInterval)now {
    let left = [_motion timeLeftAt:now];
    let count = left > 0 ? (NSUInteger)ceil(left * kMoments) : 0;
    _began = now;
    _asked = CACurrentMediaTime();
    _started = 0;
    _runner = nil;

    let ids = _stands.allKeys;
    let ways = [NSMutableArray<NSMutableData *> arrayWithCapacity:ids.count];
    for (NSUInteger i = 0; i < ids.count; i++) [ways addObject:[NSMutableData dataWithLength:(count + 1) * sizeof(LWShelfPose)]];
    // One moment after the other, because the motion computes all books of a moment together.
    for (NSUInteger moment = 0; moment <= count; moment++) {
        let time = moment == count ? now + left : now + left * moment / count;
        for (NSUInteger i = 0; i < ids.count; i++) ((LWShelfPose *)ways[i].mutableBytes)[moment] = [_motion poseOfBook:ids[i] at:time];
    }
    for (NSUInteger i = 0; i < ids.count; i++) [self play:ways[i].bytes count:count + 1 time:left of:_stands[ids[i]]];
}

- (void)play:(const LWShelfPose *)poses count:(NSUInteger)count time:(NSTimeInterval)time of:(LWShelfStand *)stand {
    let last = poses[count - 1];
    let spine = stand.spine;
    // AppKit keeps the corner of a turned view and not its middle, so it is turned after it was placed.
    spine.frameCenterRotation = 0;
    spine.frame = CGRectMake(last.middle.x - last.width / 2, _top + last.middle.y - _height / 2, last.width, _height);
    spine.frameCenterRotation = last.angle * 180 / M_PI;
    let corner = Corner(last, _height);
    stand.shade.position = CGPointMake(corner.x, _top + corner.y);
    stand.shade.transform = CATransform3DMakeRotation(last.angle, 0, 0, 1);
    spine.layer.opacity = stand.shade.opacity = (float)last.presence;

    var moves = NO, turns = NO, fades = NO;
    for (NSUInteger i = 0; i < count; i++) {
        moves |= fabs(poses[i].middle.x - last.middle.x) > 0.01 || fabs(poses[i].middle.y - last.middle.y) > 0.01;
        turns |= fabs(poses[i].angle - last.angle) > 1e-6;
        fades |= fabs(poses[i].presence - last.presence) > 0.001;
    }
    let top = _top, height = _height;
    [self play:moves || turns ? ^id(NSUInteger i) {
        let place = Corner(poses[i], height);
        return [NSValue valueWithPoint:NSMakePoint(place.x, top + place.y)];
    } : nil path:@"position" key:@"way" count:count time:time of:stand];
    [self play:turns ? ^id(NSUInteger i) { return @(poses[i].angle); } : nil path:@"transform.rotation.z" key:@"turn" count:count time:time of:stand];
    [self play:fades ? ^id(NSUInteger i) { return @(poses[i].presence); } : nil path:@"opacity" key:@"presence" count:count time:time of:stand];
    if ([spine.layer animationForKey:@"way"]) _runner = spine.layer;
}

/// Plays one value of a book and of its shadow, or ends what they play where nothing changes.
- (void)play:(id (^_Nullable)(NSUInteger moment))value path:(NSString *)path key:(NSString *)key
       count:(NSUInteger)count time:(NSTimeInterval)time of:(LWShelfStand *)stand {
    CAKeyframeAnimation *way = nil;
    if (value) {
        let values = [NSMutableArray arrayWithCapacity:count];
        for (NSUInteger i = 0; i < count; i++) [values addObject:value(i)];
        way = [CAKeyframeAnimation animationWithKeyPath:path];
        way.values = values;
        way.duration = time;
    }
    for (CALayer *layer in @[stand.spine.layer, stand.shade]) {
        [layer removeAnimationForKey:key];
        if (way) [layer addAnimation:way forKey:key];
    }
}

- (NSTimeInterval)timeLeft { return [_motion timeLeftAt:self.now]; }

- (NSTimeInterval)timeUntilUpright:(NSString *)identifier { return [_motion timeUntilUpright:identifier at:self.now]; }

// MARK: - Places

- (CGFloat)middleOfBook:(NSString *)identifier {
    let index = [_motion.row.books indexOfObject:identifier];
    if (!_motion.row || index == NSNotFound) return CGRectGetMidX(self.room);
    return CGRectGetMinX(self.room) + [_motion.row leftOfBookAtIndex:index] + [_motion.row widthOfBookAtIndex:index] / 2 - self.scroll;
}

- (CGFloat)seenLeftOfSpine:(LWBookSpineView *)spine { return LWShelfSeenX(spine.layer) + LWShelfSeenX(_content.layer); }

// MARK: - Scrolling

- (CGFloat)overflow { return _motion.row.overflow; }
- (CGFloat)scroll { return -NSMinX(_content.frame); }

- (void)scrollTo:(CGFloat)scroll animated:(BOOL)isAnimated {
    let seen = LWShelfSeenX(_content.layer), overflow = self.overflow;
    LWShelfAtOnce(^{
        self->_content.frame = NSMakeRect(-scroll, 0, NSWidth(self.bounds) + overflow, NSHeight(self.bounds));
        [self glide:self->_content.layer from:seen animated:isAnimated];
    });
    LWShelfFade(_edgeBefore, (float)MIN(1, scroll / kEdgeWay), isAnimated ? kShadeFade : 0, 0);
    LWShelfFade(_edgeBehind, (float)MIN(1, MAX(0, overflow - scroll) / kEdgeWay), isAnimated ? kShadeFade : 0, 0);
}

- (void)showBook:(NSString *)identifier animated:(BOOL)isAnimated {
    let index = [_motion.row.books indexOfObject:identifier];
    if (!_motion.row || index == NSNotFound) return;

    let scroll = [_motion.row scrollShowingBookAtIndex:index from:self.scroll];
    if (scroll == self.scroll) return;
    [self scrollTo:scroll animated:isAnimated];
    if (self.didScroll) self.didScroll(isAnimated);
}

/// A trackpad scrolls sideways, and so does a wheel, whichever way it turns. A wheel tells of notches and not of points.
- (void)scrollWheel:(NSEvent *)event {
    if (self.overflow <= 0) {
        [super scrollWheel:event];
        return;
    }
    let isWheel = !event.hasPreciseScrollingDeltas;
    let way = isWheel ? (event.scrollingDeltaX ?: event.scrollingDeltaY) * kWheelStep : event.scrollingDeltaX;
    // The end of a gesture brings no way, and a glide goes on.
    if (way == 0) return;

    // A glide ends where it is seen, and the row is scrolled on from there.
    [self scrollBy:-way];
}

- (void)scrollBy:(CGFloat)way {
    let wanted = (LWShelfMoves(_content.layer) ? -LWShelfSeenX(_content.layer) : self.scroll) + way;
    let scale = self.window.backingScaleFactor ?: 1;
    let scroll = round(MAX(0, MIN(self.overflow, wanted)) * scale) / scale;
    if (scroll == self.scroll) return;

    // A row that became shorter may still be seen beyond its end, and from there it has to glide.
    let glides = LWShelfMoves(_content.layer) && fabs(wanted - scroll) > fabs(way);
    [self scrollTo:scroll animated:glides];
    [self refreshPointer];
    if (self.didScroll) self.didScroll(glides);
}

/// The books moved below a pointer that may have rested.
- (void)refreshPointer {
    let content = self.window.contentView;
    let hit = [content hitTest:[content.superview convertPoint:self.window.mouseLocationOutsideOfEventStream fromView:nil]];
    for (LWShelfStand *stand in _stands.allValues) for (LWShelfHotspot *hotspot in @[stand.spine.spine, stand.spine.listen]) {
        if (hotspot.isOver != (hotspot == hit)) [hotspot refreshPointer];
    }
}

// MARK: - Painting

- (void)paintWithScale:(CGFloat)scale {
    if (_floor.contents) LWShelfDissolve(_floor, kAppearanceTime);
    _floor.contents = [LWShelfPictures floorWithScale:scale];
    _railShadow.contents = [LWShelfPictures shadowWithWidth:kRailShadowWidth strength:kRailShadowStrength scale:scale];
}

@end
