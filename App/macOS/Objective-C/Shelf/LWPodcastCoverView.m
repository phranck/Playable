//
//  LWPodcastCoverView.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWPodcastCoverView.h"
#import "LWCoverPalette.h"
#import "LWShelfMotion.h"
#import "LWShelfPictures.h"
#import "LWShelfWords.h"
#import "Macros.h"
#import "NSColor+Shelf.h"

/// How much larger a cover is under the pointer, and how long that takes.
static const CGFloat kGrowth = 1.06;
static const NSTimeInterval kGrowthTime = 0.18;
static const CGFloat kShadowRadius = 9, kShadowOffset = 5;
static const float kShadowStrength = 0.3F;
/// How long a missing cover is not asked for again, in seconds.
static const NSTimeInterval kPatience = 30;
/// How long a podcast has to stay before its cover is loaded. Whatever only scrolls past is never asked for, in seconds.
static const NSTimeInterval kStay = 0.12;

@implementation LWPodcastCoverView {
    /// Both grow under the pointer. The body throws the shadow, which the rounded picture would cut off.
    CALayer *_body, *_face, *_letter;
    NSString *_identifier, *_name;
    CFTimeInterval _asked;
    /// Counts the podcasts, so a wait for a former one ends without a load.
    NSUInteger _turn;
    BOOL _isRaised, _isWaiting;
    CGFloat _radius;
    /// The edge the cover was last asked for. A larger one needs a sharper picture.
    CGFloat _askedEdge;
}

- (instancetype)initWithEdge:(CGFloat)edge radius:(CGFloat)radius {
    if (!(self = [super initWithFrame:NSMakeRect(0, 0, edge, edge)])) return nil;

    _radius = radius;
    self.wantsLayer = YES;
    self.layer.masksToBounds = NO;
    _body = CALayer.layer;
    _body.shadowOpacity = 0;
    _body.shadowRadius = kShadowRadius;
    _body.shadowOffset = CGSizeMake(0, kShadowOffset);
    _face = CALayer.layer;
    _face.cornerRadius = radius;
    _face.masksToBounds = YES;
    _face.contentsGravity = kCAGravityResizeAspectFill;
    _letter = CALayer.layer;
    [_face addSublayer:_letter];
    [_body addSublayer:_face];
    [self.layer addSublayer:_body];
    [self fillEdge];
    return self;
}

- (void)setFrameSize:(NSSize)size {
    let isOther = !NSEqualSizes(size, self.frame.size);
    [super setFrameSize:size];
    if (!isOther || !_body) return;

    [self fillEdge];
    if (_name && !_picture) [self showLetter];
}

/// Gives every layer the size of the view, also whilst the cover is lifted.
- (void)fillEdge {
    let bounds = self.bounds;
    LWShelfAtOnce(^{
        self->_body.bounds = self->_face.frame = bounds;
        self->_body.position = CGPointMake(NSMidX(bounds), NSMidY(bounds));
        let outline = CGPathCreateWithRoundedRect(bounds, self->_radius, self->_radius, NULL);
        self->_body.shadowPath = outline;
        CGPathRelease(outline);
    });
}

- (BOOL)isFlipped { return YES; }

- (void)showPodcast:(LWShelfPodcast *)podcast source:(id<LWShelfSource>)source {
    let isSame = [podcast.identifier isEqualToString:_identifier] && [podcast.name isEqualToString:_name];
    if (isSame && NSWidth(self.frame) <= _askedEdge && (_picture || _isWaiting || CACurrentMediaTime() - _asked < kPatience)) return;

    _identifier = podcast.identifier;
    _name = podcast.name;
    _askedEdge = NSWidth(self.frame);
    // A cover in memory is there at once, without the letter and without dissolving.
    let known = [source knownCoverOfPodcast:_identifier drawnAt:NSWidth(self.frame)];
    if (known) {
        _turn++;
        _isWaiting = NO;
        [self takeCover:known animated:NO];
        return;
    }
    if (!isSame) {
        _picture = nil;
        [self showLetter];
    }
    [self loadCoverFrom:source];
}

/// Loads the cover once the podcast has stayed for a moment. A load that has begun is never stopped, because a spine may wait for the same cover.
- (void)loadCoverFrom:(id<LWShelfSource>)source {
    let turn = ++_turn;
    _isWaiting = YES;
    @weakify(self);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kStay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        @strongify(self);
        if (!self || turn != self->_turn) return;

        self->_isWaiting = NO;
        // Its cell waits for another podcast. Should this one come back, it is asked for then.
        self->_asked = self.isHiddenOrHasHiddenAncestor ? 0 : CACurrentMediaTime();
        if (self->_asked == 0) return;

        let asked = self->_identifier;
        @weakify(self);
        [source loadCoverOfPodcast:asked drawnAt:NSWidth(self.frame) completion:^(id cover) {
            @strongify(self);
            if (self && [asked isEqualToString:self->_identifier]) [self takeCover:cover animated:YES];
        }];
    });
}

- (void)takeCover:(id)cover animated:(BOOL)isAnimated {
    _picture = cover;
    if (isAnimated && self.window) LWShelfDissolve(_face, LWShelfFadeTime);
    // The cover before it may still have been dissolving when the cell got this one.
    else [_face removeAllAnimations];
    LWShelfAtOnce(^{
        self->_face.contents = cover;
        self->_face.backgroundColor = nil;
        self->_letter.contents = nil;
    });
    if (self.didArrive) self.didArrive();
}

- (void)showLetter {
    let colors = [LWCoverPalette.sharedPalette colorsForPodcast:_identifier name:_name cover:NULL];
    let edge = NSWidth(self.frame);
    let scale = self.window.backingScaleFactor ?: 2;
    let first = [LWShelfWords initialOfPodcast:_name];
    id letter = [LWShelfPictures lineWithText:first font:[NSFont systemFontOfSize:edge * 0.5 weight:NSFontWeightBold] tracking:0
                                        color:[NSColor colorWithShelfValue:colors.ink] upright:NO limit:edge scale:scale];
    let size = [LWShelfPictures sizeOfPicture:letter scale:scale];
    LWShelfAtOnce(^{
        self->_face.contents = nil;
        self->_face.backgroundColor = [NSColor colorWithShelfValue:colors.ground].CGColor;
        self->_letter.contents = letter;
        self->_letter.frame = CGRectMake((edge - size.width) / 2, (edge - size.height) / 2, size.width, size.height);
    });
}

- (void)raise:(BOOL)isRaised animated:(BOOL)isAnimated {
    if (isRaised == _isRaised) return;

    _isRaised = isRaised;
    [CATransaction begin];
    [CATransaction setDisableActions:!isAnimated];
    [CATransaction setAnimationDuration:kGrowthTime];
    // Without motion the shadow alone shows where the pointer is.
    _body.transform = isRaised && isAnimated ? CATransform3DMakeScale(kGrowth, kGrowth, 1) : CATransform3DIdentity;
    _body.shadowOpacity = isRaised ? kShadowStrength : 0;
    [CATransaction commit];
}

@end
