//
//  LWBookView.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWBookView.h"
#import "LWShelfHeading.h"
#import "LWShelfMotion.h"
#import "Macros.h"
#import "NSColor+Shelf.h"
#import "NSView+ShelfOrder.h"

static const NSTimeInterval kMotionTime = BOOK_DURATION_MS / 1000.0;
static const float kCrossAtRest = 0.6F;

/// The two shadows behind the book: how soft, how far down, how much larger than the front, how dark.
typedef struct {
    CGFloat blur, down, spread;
    float opacity;
} LWBookShadow;
static const LWBookShadow kShadows[] = {{34, 10, 4, 0.34F}, {5, 2, 0, 0.3F}};

/// Keeps clicks from reaching what lies behind the front.
@interface LWBookPane : NSView
@end

@implementation LWBookPane
- (NSArray *)accessibilityChildren { return self.shelfElementsInOrder; }
- (BOOL)isFlipped { return YES; }
- (void)mouseDown:(NSEvent *)event {}
@end

/// The room beyond the second sheet for its shadow, in points.
static const CGFloat kSheetShadowRoom = 26;

/// Keeps a second sheet from being seen where it still lies behind the front.
@interface LWBookOpening : NSView
@end

@implementation LWBookOpening
- (BOOL)isFlipped { return YES; }

- (NSView *)hitTest:(NSPoint)point {
    let hit = [super hitTest:point];
    return hit == self ? nil : hit;
}

@end

/// Carries the views of the front. It turns with the book, so they are there from the first moment.
@interface LWBookRider : NSView
/// Whether anything on it can be operated.
@property (nonatomic, getter=isAwake) BOOL awake;
@end

@implementation LWBookRider
- (BOOL)isFlipped { return YES; }
- (NSArray *)accessibilityChildren { return self.isAwake ? NSAccessibilityUnignoredChildren(self.subviews) : @[]; }
- (void)mouseDown:(NSEvent *)event {}

- (NSView *)hitTest:(NSPoint)point {
    let hit = self.isAwake ? [super hitTest:point] : nil;
    return hit == self ? nil : hit;
}

@end

@implementation LWBookView {
    LWBookFront *_front, *_nextFront;
    /// Where the hinge is in the shelf, in points.
    CGPoint _hinge;
    book_frame _frames[BOOK_FRAMES];
    float _growth;
    CFTimeInterval _began;
    /// Tells the end of the current motion from that of a reversed one.
    NSUInteger _run;
    CALayer *_cast, *_stage, *_spineFace, *_spinePicture, *_frontFace, *_shadeSpine, *_shadeFront;
    CATransformLayer *_body;
    CALayer *_text, *_cross;
    CAGradientLayer *_fade;
    NSArray<CALayer *> *_buttons;
    LWBookPane *_pane;
    LWShelfHeading *_heading;
    LWBookRider *_rider;
    LWBookOpening *_opening;
    /// The second sheet from the upper left corner of the front.
    CGRect _sheetFrame;
    /// Whether it lies over all contents, and whether it has arrived there.
    BOOL _isCovering, _isCovered;
    /// Tells the end of the current way of the second sheet from that of an earlier one.
    NSUInteger _sheetRun;
}

- (instancetype)initWithSpine:(LWBookSpineView *)spine front:(LWBookFront *)front place:(CGRect)place {
    if (!(self = [super initWithFrame:spine.superview.superview.bounds])) return nil;

    _spine = spine;
    _front = front;
    _growth = (float)spine.seenGrowth;
    _pressed = NSIndexSet.indexSet;
    _hotspots = @[];
    self.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    self.wantsLayer = YES;

    LWShelfAtOnce(^{
        [self buildBody];
        [self buildFront];
        [self takePlace:place];
        [self apply:self->_frames[0]];
        self.spine.out = YES;
    });
    return self;
}

- (void)dealloc { [NSNotificationCenter.defaultCenter removeObserver:self]; }

- (BOOL)isFlipped { return YES; }
- (NSView *)heading { return _heading; }
- (CGFloat)scrolled { return -CGRectGetMinY(_text.frame); }
- (CGRect)contentsPlace { return CGRectMake(_front.layout.sheet.x, _front.layout.sheet.y, _front.layout.sheet.w, _front.layout.sheet.h); }
- (BOOL)hasContentsPlace { return !CGRectIsEmpty(self.contentsPlace); }

- (NSView *)hitTest:(NSPoint)point {
    let hit = [super hitTest:point];
    return hit == self ? nil : hit;
}

// MARK: - Building

- (CALayer *)addTo:(CALayer *)parent frame:(CGRect)frame {
    let layer = CALayer.layer;
    layer.frame = frame;
    [parent addSublayer:layer];
    return layer;
}

- (void)buildBody {
    _cast = [self addTo:self.layer frame:CGRectZero];
    _cast.anchorPoint = CGPointMake(0, 1);
    for (NSUInteger i = 0; i < sizeof kShadows / sizeof *kShadows; i++) {
        let shadow = [self addTo:_cast frame:CGRectZero];
        shadow.shadowRadius = kShadows[i].blur / 2;
        shadow.shadowOffset = CGSizeMake(0, kShadows[i].down);
        shadow.shadowOpacity = kShadows[i].opacity;
    }

    _stage = [self addTo:self.layer frame:CGRectZero];
    var eye = CATransform3DIdentity;
    eye.m34 = -1 / (CGFloat)BOOK_PERSPECTIVE;
    _stage.sublayerTransform = eye;
    _body = CATransformLayer.layer;
    [_stage addSublayer:_body];

    _spineFace = [self addTo:_body frame:CGRectZero];
    _spinePicture = [self addTo:_spineFace frame:CGRectZero];
    [_spineFace addSublayer:self.spine.controls];
    _shadeSpine = [self addTo:_spineFace frame:CGRectZero];
    _frontFace = [self addTo:_body frame:CGRectZero];
    _frontFace.anchorPoint = CGPointMake(0, 0.5);
    _shadeFront = [self addTo:_frontFace frame:CGRectZero];
    for (CALayer *shade in @[_shadeSpine, _shadeFront]) shade.backgroundColor = NSColor.blackColor.CGColor;
}

/// The height of the painted description. Above a sheet it ends with its window.
- (CGFloat)textHeight { return self.hasContentsPlace ? _front.layout.text.h : _front.layout.text_height; }

/// Puts everything on the front that is printed on it. The shade stays above.
- (void)buildFront {
    for (CALayer *layer in [_frontFace.sublayers copy]) if (layer != _shadeFront) [layer removeFromSuperlayer];

    let layout = _front.layout;
    _frontFace.contents = _front.image;
    let window = [self addTo:_frontFace frame:CGRectMake(layout.text.x, layout.text.y, layout.text.w, layout.text.h)];
    window.masksToBounds = YES;
    _text = [self addTo:window frame:CGRectMake(0, 0, layout.text.w, self.textHeight)];
    _text.contents = _front.textImage;
    _fade = nil;
    if (self.textHeight > layout.text.h + 1) {
        _fade = CAGradientLayer.layer;
        _fade.frame = window.bounds;
        _fade.locations = @[@0, @(BOOK_FADE / layout.text.h), @(1 - BOOK_FADE / layout.text.h), @1];
        window.mask = _fade;
    }
    [self scrollTo:0];

    let buttons = [NSMutableArray<CALayer *> new];
    for (LWBookButton *button in _front.buttons) {
        let ground = [self addTo:_frontFace frame:button.frame];
        ground.cornerRadius = CGRectGetHeight(button.frame) / 2;
        for (id label in button.labels) [self addTo:ground frame:ground.bounds].contents = label;
        NSImage *picture = button.picture;
        if (picture) {
            let size = picture.size;
            let sign = [self addTo:ground frame:CGRectMake(CGRectGetMidX(ground.bounds) - size.width / 2, CGRectGetMidY(ground.bounds) - size.height / 2, size.width, size.height)];
            sign.name = @"sign";
            // A picture of its own scale, because a layer shows the pixels of an image one by one.
            let scale = [NSAffineTransform transform];
            [scale scaleBy:MAX(1, self.spine.window.backingScaleFactor)];
            sign.contents = (__bridge id)[picture CGImageForProposedRect:NULL context:nil hints:@{NSImageHintCTM: scale}];
        }
        [buttons addObject:ground];
    }
    _buttons = buttons;
    [self showButtons];

    let cross = CAShapeLayer.layer;
    let path = CGPathCreateMutable();
    let near = (layout.close.w - BOOK_CROSS) / 2.0, far = near + BOOK_CROSS;
    CGPathMoveToPoint(path, NULL, near, near);
    CGPathAddLineToPoint(path, NULL, far, far);
    CGPathMoveToPoint(path, NULL, far, near);
    CGPathAddLineToPoint(path, NULL, near, far);
    cross.path = path;
    CGPathRelease(path);
    cross.frame = CGRectMake(layout.close.x, layout.close.y, layout.close.w, layout.close.h);
    cross.strokeColor = [NSColor colorWithShelfValue:self.spine.book.inkColor].CGColor;
    cross.lineWidth = BOOK_CROSS_LINE;
    cross.lineCap = kCALineCapRound;
    cross.opacity = kCrossAtRest;
    [_frontFace addSublayer:cross];
    _cross = cross;

    [_shadeFront removeFromSuperlayer];
    [_frontFace addSublayer:_shadeFront];
}

/// Lays everything out for a place of the front and for the current place of the spine, and computes the path.
- (void)takePlace:(CGRect)place {
    _place = place;
    let home = self.spine.place;
    let width = CGRectGetWidth(place), height = CGRectGetHeight(place);
    _hinge = CGPointMake(CGRectGetMaxX(home), CGRectGetMidY(place));
    const book_rect from = {(float)home.origin.x, (float)home.origin.y, (float)home.size.width, (float)home.size.height};
    const book_rect to = {(float)place.origin.x, (float)place.origin.y, (float)width, (float)height};
    book_motion(&from, &to, _growth, _frames);

    _cast.bounds = CGRectMake(0, 0, width, height);
    _cast.position = CGPointMake(CGRectGetMinX(place), CGRectGetMaxY(place));
    [_cast.sublayers enumerateObjectsUsingBlock:^(CALayer *shadow, NSUInteger index, BOOL *stop) {
        shadow.frame = self->_cast.bounds;
        let path = CGPathCreateWithRect(CGRectInset(shadow.bounds, -kShadows[index].spread, -kShadows[index].spread), NULL);
        shadow.shadowPath = path;
        CGPathRelease(path);
    }];

    // The body is as high as the front. At home the path makes it as small as the spine.
    let rise = height / CGRectGetHeight(home);
    let spineWidth = CGRectGetWidth(home) * rise;
    _stage.position = _hinge;
    _spineFace.frame = CGRectMake(-spineWidth, -height / 2, spineWidth, height);
    _spinePicture.frame = _shadeSpine.frame = _spineFace.bounds;
    _spinePicture.contents = self.spine.picture;
    _spinePicture.backgroundColor = [NSColor colorWithShelfValue:self.spine.book.groundColor].CGColor;
    let controls = self.spine.controls;
    controls.transform = CATransform3DMakeScale(rise, rise, 1);
    controls.position = CGPointMake(spineWidth / 2, height / 2);

    _frontFace.transform = CATransform3DIdentity;
    _frontFace.frame = CGRectMake(0, -height / 2, width, height);
    _frontFace.transform = CATransform3DMakeRotation(M_PI_2, 0, 1, 0);
    _shadeFront.frame = _frontFace.bounds;
    [self placeRider];
}

// MARK: - Motion

static CATransform3D BodyTransform(book_frame frame) {
    var transform = CATransform3DMakeRotation(frame.angle * M_PI / 180, 0, 1, 0);
    transform = CATransform3DConcat(transform, CATransform3DMakeScale(1, frame.scale_y, 1));
    return CATransform3DConcat(transform, CATransform3DMakeTranslation(frame.x, frame.y, frame.z));
}

static CATransform3D CastTransform(book_frame frame) {
    return CATransform3DConcat(CATransform3DMakeScale(frame.cast_scale, 1, 1), CATransform3DMakeTranslation(frame.cast_x, 0, 0));
}

/// Lays the rider onto the front, as the body and its eye place it. At the end of the way out nothing is left of it.
- (CATransform3D)riderTransform:(book_frame)frame {
    let layer = _rider.layer;
    let anchorX = layer.anchorPoint.x * layer.bounds.size.width, anchorY = layer.anchorPoint.y * layer.bounds.size.height;
    var transform = CATransform3DMakeTranslation(anchorX, anchorY - CGRectGetHeight(_place) / 2, 0);
    transform = CATransform3DConcat(transform, CATransform3DMakeRotation(M_PI_2, 0, 1, 0));
    transform = CATransform3DConcat(transform, BodyTransform(frame));
    transform = CATransform3DConcat(transform, _stage.sublayerTransform);
    return CATransform3DConcat(transform, CATransform3DMakeTranslation(_hinge.x - layer.position.x, _hinge.y - layer.position.y, 0));
}

- (void)apply:(book_frame)frame {
    _body.transform = BodyTransform(frame);
    _cast.transform = CastTransform(frame);
    _cast.opacity = frame.cast_opacity;
    _shadeFront.opacity = frame.shade_front;
    _shadeSpine.opacity = frame.shade_spine;
}

- (void)play:(CALayer *)layer key:(NSString *)key value:(id (^)(book_frame frame))value {
    let values = [NSMutableArray arrayWithCapacity:BOOK_FRAMES];
    for (NSUInteger i = 0; i < BOOK_FRAMES; i++) [values addObject:value(_frames[self.isOut ? i : BOOK_FRAMES - 1 - i])];
    let motion = [CAKeyframeAnimation animationWithKeyPath:key];
    motion.values = values;
    motion.duration = kMotionTime;
    motion.beginTime = _began;
    motion.fillMode = kCAFillModeBackwards;
    if (layer == _rider.layer) {
        // Its own values never change, so on the way back the last frame has to stay until it is gone.
        motion.fillMode = kCAFillModeBoth;
        motion.removedOnCompletion = self.isOut;
    }
    [layer addAnimation:motion forKey:key];
}

/**
 Plays all layers from `_began` on. Whatever they played before ends with it, so only the last call arrives.
 */
- (void)playAll {
    let run = ++_run;
    [CATransaction begin];
    [CATransaction setCompletionBlock:^{ if (run == self->_run) [self arrive]; }];
    [self play:_body key:@"transform" value:^id(book_frame frame) { return [NSValue valueWithCATransform3D:BodyTransform(frame)]; }];
    [self play:_cast key:@"transform" value:^id(book_frame frame) { return [NSValue valueWithCATransform3D:CastTransform(frame)]; }];
    [self play:_cast key:@"opacity" value:^id(book_frame frame) { return @(frame.cast_opacity); }];
    [self play:_shadeFront key:@"opacity" value:^id(book_frame frame) { return @(frame.shade_front); }];
    [self play:_shadeSpine key:@"opacity" value:^id(book_frame frame) { return @(frame.shade_spine); }];
    if (_rider) {
        [self play:_rider.layer key:@"transform" value:^id(book_frame frame) { return [NSValue valueWithCATransform3D:[self riderTransform:frame]]; }];
        [self play:_rider.layer key:@"opacity" value:^id(book_frame frame) { return @(1 - frame.shade_front); }];
    }
    [CATransaction commit];
}

/// The part of the way from the shelf that lies behind the book, from 0 to 1.
- (CGFloat)progress {
    let part = self.isMoving ? MIN(1, MAX(0, (CACurrentMediaTime() - _began) / kMotionTime)) : 1;
    return self.isOut ? part : 1 - part;
}

- (BOOL)isMoving { return _began > 0; }

/// Where the hinge is seen right now without a glide, in points.
- (CGFloat)seenHinge {
    let place = self.progress * (BOOK_FRAMES - 1);
    let index = MIN((NSUInteger)place, (NSUInteger)BOOK_FRAMES - 2);
    return _hinge.x + _frames[index].x + (_frames[index + 1].x - _frames[index].x) * (place - index);
}

- (void)send:(BOOL)out animated:(BOOL)isAnimated {
    if (out == self.isOut && (self.isMoving || self.isStanding)) return;

    let now = CACurrentMediaTime();
    let left = self.isMoving ? MAX(0, kMotionTime - (now - _began)) : 0;
    _out = out;
    _began = isAnimated ? now - left : 0;
    [self removePane];

    if (!isAnimated) {
        _run++;
        for (CALayer *layer in @[_body, _cast, _shadeFront, _shadeSpine]) [layer removeAllAnimations];
        [_rider.layer removeAnimationForKey:@"transform"];
        [_rider.layer removeAnimationForKey:@"opacity"];
        LWShelfAtOnce(^{ [self apply:self->_frames[out ? BOOK_FRAMES - 1 : 0]]; });
        [self arrive];
        return;
    }
    LWShelfAtOnce(^{
        [self apply:self->_frames[out ? BOOK_FRAMES - 1 : 0]];
        [self playAll];
    });
}

- (void)arrive {
    _began = 0;
    if (self.isOut) {
        if (_nextFront) {
            LWShelfDissolve(_frontFace, LWShelfFadeTime);
            [self takeNextFront];
        }
        [self layPane];
    }
    else {
        [self.spine returnWithGrowth:_growth];
        [self removeFromSuperview];
    }
    if (self.didArrive) self.didArrive(self.isOut);
}

- (void)followToPlace:(CGRect)place animated:(BOOL)isAnimated {
    if (CGRectEqualToRect(place, _place) && CGRectGetMaxX(self.spine.place) == _hinge.x && _spinePicture.contents == self.spine.picture) return;

    let seen = self.seenHinge + LWShelfSeenX(self.layer);
    LWShelfAtOnce(^{
        [self takePlace:place];
        [self apply:self->_frames[self.isOut ? BOOK_FRAMES - 1 : 0]];
        if (self.isMoving) [self playAll];
        [self placePane];
    });
    if (isAnimated) LWShelfGlide(self.layer, seen - self.seenHinge);
    else [self.layer removeAnimationForKey:@"glide"];
}

- (void)showFront:(LWBookFront *)front place:(CGRect)place {
    _nextFront = front;
    _place = place;
    if (!self.isStanding) return;

    let hadFocus = [self.window.firstResponder isKindOfClass:NSView.class] && [(NSView *)self.window.firstResponder isDescendantOf:self];
    LWShelfDissolve(_frontFace, LWShelfFadeTime);
    [self takeNextFront];
    [self removePane];
    [self layPane];
    if (hadFocus) [self.window makeFirstResponder:_heading];
}

- (void)takeNextFront {
    _front = _nextFront;
    _nextFront = nil;
    LWShelfAtOnce(^{
        [self takePlace:self->_place];
        [self apply:self->_frames[BOOK_FRAMES - 1]];
        [self buildFront];
    });
}

// MARK: - Views on the front

- (void)setContents:(NSView *)contents {
    if (contents == _contents) return;
    [_contents removeFromSuperview];
    _contents = contents;
    if (!contents) return;

    LWShelfAtOnce(^{
        let rider = self.ridingViews;
        contents.wantsLayer = YES;
        [rider addSubview:contents positioned:NSWindowBelow relativeTo:nil];
        [self placeRider];
        if (self.isMoving) [self playAll];
    });
}

/// Made with the first view, because a front without any needs none.
- (LWBookRider *)ridingViews {
    if (_rider) return _rider;
    _rider = [[LWBookRider alloc] initWithFrame:_place];
    _rider.wantsLayer = YES;
    // Whatever moves in space is drawn by its depth, so this has to say that it lies in front.
    _rider.layer.zPosition = 1;
    _rider.awake = self.isStanding;
    [self addSubview:_rider];
    return _rider;
}

/// The rider also holds what sticks out beyond the front.
- (void)placeRider {
    if (!_rider) return;
    let beyond = _opening ? MAX(0, CGRectGetMaxX(_sheetFrame) + kSheetShadowRoom - CGRectGetWidth(_place)) : 0;
    _rider.frame = CGRectMake(CGRectGetMinX(_place), CGRectGetMinY(_place), CGRectGetWidth(_place) + beyond, CGRectGetHeight(_place));
    _contents.frame = self.contentsPlace;
    _contents.hidden = !self.hasContentsPlace || _isCovered;
}

// MARK: - The second sheet

- (void)showSheet:(NSView *)sheet frame:(CGRect)frame covering:(BOOL)isCovering animated:(BOOL)isAnimated {
    if (sheet && !self.isStanding) return;
    if (sheet == _sheet && (!sheet || (CGRectEqualToRect(frame, _sheetFrame) && isCovering == _isCovering))) return;

    let run = ++_sheetRun;
    let old = (NSView *)_opening.subviews.firstObject;
    // One that is still on its way out hands its place over.
    let seen = old ? LWShelfSeenX(old.layer) - old.layer.anchorPoint.x * NSWidth(old.frame) : -HUGE_VAL;
    let known = _sheet;
    _sheet = sheet;
    _isCovered = NO;
    if (!sheet) {
        [self placeRider];
        @weakify(self);
        dispatch_block_t end = ^{ @strongify(self); if (self && self->_sheetRun == run) [self removeOpening]; };
        if (!isAnimated || !old) {
            end();
            return;
        }
        LWShelfAtOnce(^{
            [old setFrameOrigin:NSMakePoint(-NSWidth(old.frame) - kSheetShadowRoom, NSMinY(old.frame))];
            LWShelfGlide(old.layer, seen + old.layer.anchorPoint.x * NSWidth(old.frame));
        });
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(LWShelfMotionTime * NSEC_PER_SEC)), dispatch_get_main_queue(), end);
        return;
    }

    _sheetFrame = frame;
    _isCovering = isCovering;
    LWShelfAtOnce(^{
        let rider = self.ridingViews;
        if (!self->_opening) {
            self->_opening = [LWBookOpening new];
            self->_opening.wantsLayer = YES;
            self->_opening.layer.masksToBounds = YES;
            [rider addSubview:self->_opening];
        }
        self->_opening.frame = CGRectMake(CGRectGetMinX(frame), CGRectGetMinY(frame) - kSheetShadowRoom, CGRectGetWidth(frame) + kSheetShadowRoom, CGRectGetHeight(frame) + 2 * kSheetShadowRoom);
        if (old != sheet) {
            [old removeFromSuperview];
            [self->_opening addSubview:sheet];
        }
        sheet.frame = CGRectMake(0, kSheetShadowRoom, CGRectGetWidth(frame), CGRectGetHeight(frame));
        [self placeRider];
        if (known == sheet || !isAnimated) return;
        let from = MAX(seen, -CGRectGetWidth(frame));
        LWShelfGlide(sheet.layer, from + sheet.layer.anchorPoint.x * CGRectGetWidth(frame));
    });
    if (!isCovering) return;
    @weakify(self);
    dispatch_block_t cover = ^{
        @strongify(self);
        if (!self || self->_sheetRun != run) return;
        self->_isCovered = YES;
        [self placeRider];
    };
    if (isAnimated && known != sheet) dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(LWShelfMotionTime * NSEC_PER_SEC)), dispatch_get_main_queue(), cover);
    else cover();
}

- (void)removeOpening {
    LWShelfAtOnce(^{
        [self->_opening removeFromSuperview];
        self->_opening = nil;
        [self placeRider];
    });
}

// MARK: - Operating the standing front

- (void)removePane {
    [NSNotificationCenter.defaultCenter removeObserver:self];
    [_pane removeFromSuperview];
    _pane = nil;
    _heading = nil;
    _hotspots = @[];
    _standing = NO;
    _rider.awake = NO;
}

- (void)placePane { _pane.frame = _place; }

- (void)layPane {
    let layout = _front.layout;
    _standing = YES;
    _rider.awake = YES;
    _pane = [[LWBookPane alloc] initWithFrame:_place];
    _heading = [[LWShelfHeading alloc] initWithText:self.spine.podcast.name];
    // The binding decides where the title stands, so the heading covers all of the room above the description.
    _heading.frame = NSMakeRect(layout.text.x, 0, layout.text.w, MAX(0, layout.text.y));
    [_pane addSubview:_heading];

    // The scroll view of the system brings momentum and elasticity. Its position moves the painted text.
    let window = NSMakeRect(layout.text.x, layout.text.y, layout.text.w, layout.text.h);
    let text = [[LWBookPane alloc] initWithFrame:NSMakeRect(0, 0, layout.text.w, MAX(self.textHeight, 1))];
    text.accessibilityElement = YES;
    text.accessibilityRole = NSAccessibilityStaticTextRole;
    // As printed: who makes the podcast, and below it what it is about.
    let podcast = self.spine.podcast;
    let words = !podcast.creator.length ? podcast.text : !podcast.text.length ? podcast.creator : [NSString stringWithFormat:@"%@\n%@", podcast.creator, podcast.text];
    text.accessibilityValue = words;
    if (_fade) {
        let scroll = [[NSScrollView alloc] initWithFrame:window];
        scroll.drawsBackground = NO;
        scroll.verticalScrollElasticity = NSScrollElasticityAllowed;
        scroll.horizontalScrollElasticity = NSScrollElasticityNone;
        scroll.documentView = text;
        scroll.accessibilityLabel = self.spine.podcast.name;
        [scroll.contentView scrollToPoint:NSMakePoint(0, self.scrolled)];
        scroll.contentView.postsBoundsChangedNotifications = YES;
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(didScroll:) name:NSViewBoundsDidChangeNotification object:scroll.contentView];
        [_pane addSubview:scroll];
    }
    else {
        text.frame = window;
        text.accessibilityElement = words.length > 0;
        [_pane addSubview:text];
    }

    @weakify(self);
    if (self.hasContentsPlace && layout.text_height > layout.text.h + 1) {
        let whole = [[LWShelfHotspot alloc] initWithFrame:window];
        whole.accessibilityLabel = NSLocalizedString(@"Show the Whole Description", @"Click on the description on a front");
        whole.action = ^{ @strongify(self); if (self.showWholeText) self.showWholeText(); };
        [_pane addSubview:whole];
        [whole refreshPointer];
    }
    let hotspots = [NSMutableArray<LWShelfHotspot *> new];
    for (NSUInteger i = 0; i < _buttons.count; i++) {
        let hotspot = [[LWShelfHotspot alloc] initWithFrame:_buttons[i].frame];
        hotspot.look = ^(BOOL over, BOOL down) { @strongify(self); [self colorButton:i over:over down:down]; };
        hotspot.action = ^{ @strongify(self); if (self.press) self.press(i); };
        [hotspots addObject:hotspot];
    }
    let cross = [[LWShelfHotspot alloc] initWithFrame:_cross.frame];
    cross.accessibilityLabel = NSLocalizedString(@"Put back", @"Cross on a front");
    cross.look = ^(BOOL over, BOOL down) { @strongify(self); LWShelfAtOnce(^{ self->_cross.opacity = over ? 1 : kCrossAtRest; }); };
    cross.action = ^{ @strongify(self); if (self.putBack) self.putBack(); };
    [hotspots addObject:cross];
    _hotspots = hotspots;

    [self addSubview:_pane positioned:NSWindowBelow relativeTo:_rider];
    for (LWShelfHotspot *hotspot in hotspots) {
        [_pane addSubview:hotspot];
        [hotspot refreshPointer];
    }
    [self showButtons];
}

- (void)setPressed:(NSIndexSet *)pressed {
    _pressed = [pressed copy];
    [self showButtons];
}

- (void)showButtons {
    for (NSUInteger i = 0; i < _buttons.count; i++) {
        let isPressed = [self.pressed containsIndex:i];
        LWShelfAtOnce(^{
            self->_buttons[i].sublayers[0].hidden = isPressed;
            self->_buttons[i].sublayers[1].hidden = !isPressed;
        });
        let hotspot = i < _hotspots.count ? _hotspots[i] : nil;
        let name = _front.buttons[i].name;
        hotspot.accessibilityLabel = name ?: _front.buttons[i].titles[isPressed];
        if (name) hotspot.toolTip = name;
        [self colorButton:i over:hotspot.isOver down:NO];
    }
}

- (void)colorButton:(NSUInteger)index over:(BOOL)over down:(BOOL)down {
    let state = down ? BOOK_BUTTON_DOWN : over ? BOOK_BUTTON_OVER : BOOK_BUTTON_IDLE;
    let color = [NSColor colorWithShelfValue:[self.spine.book buttonColorFilled:_front.buttons[index].isFilled state:state]];
    LWShelfAtOnce(^{ self->_buttons[index].backgroundColor = color.CGColor; });
}

- (void)didScroll:(NSNotification *)notification {
    [self scrollTo:NSMinY(((NSClipView *)notification.object).bounds)];
}

- (void)scrollTo:(CGFloat)top {
    let layout = _front.layout;
    let below = layout.text_height - layout.text.h - top;
    id (^alpha)(CGFloat) = ^id(CGFloat hidden) { return (id)[NSColor colorWithWhite:0 alpha:1 - MIN(1, MAX(0, hidden) / BOOK_FADE)].CGColor; };
    LWShelfAtOnce(^{
        var frame = self->_text.frame;
        frame.origin.y = -top;
        self->_text.frame = frame;
        self->_fade.colors = @[alpha(top), alpha(0), alpha(0), alpha(below)];
    });
}

@end
