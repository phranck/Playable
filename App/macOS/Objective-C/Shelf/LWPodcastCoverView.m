//
//  LWPodcastCoverView.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWPodcastCoverView.h"
#import "LWCoverPalette.h"
#import "LWShelfMotion.h"
#import "LWShelfPictures.h"
#import "Macros.h"
#import "NSColor+Shelf.h"

/// How much larger a cover is under the pointer, and how long that takes.
static const CGFloat kGrowth = 1.06;
static const NSTimeInterval kGrowthTime = 0.18;
static const CGFloat kShadowRadius = 9, kShadowOffset = 5;
static const float kShadowStrength = 0.3F;
/// How long a missing cover is not asked for again, in seconds.
static const NSTimeInterval kPatience = 30;

@implementation LWPodcastCoverView {
    /// Both grow under the pointer. The body throws the shadow, which the rounded picture would cut off.
    CALayer *_body, *_face, *_letter;
    NSString *_identifier, *_name;
    CFTimeInterval _asked;
    BOOL _isRaised;
}

- (instancetype)initWithEdge:(CGFloat)edge radius:(CGFloat)radius {
    if (!(self = [super initWithFrame:NSMakeRect(0, 0, edge, edge)])) return nil;

    self.wantsLayer = YES;
    self.layer.masksToBounds = NO;
    _body = CALayer.layer;
    _body.frame = self.bounds;
    _body.shadowOpacity = 0;
    _body.shadowRadius = kShadowRadius;
    _body.shadowOffset = CGSizeMake(0, kShadowOffset);
    let outline = CGPathCreateWithRoundedRect(_body.bounds, radius, radius, NULL);
    _body.shadowPath = outline;
    CGPathRelease(outline);
    _face = CALayer.layer;
    _face.frame = _body.bounds;
    _face.cornerRadius = radius;
    _face.masksToBounds = YES;
    _face.contentsGravity = kCAGravityResizeAspectFill;
    _letter = CALayer.layer;
    [_face addSublayer:_letter];
    [_body addSublayer:_face];
    [self.layer addSublayer:_body];
    return self;
}

- (BOOL)isFlipped { return YES; }

- (void)showPodcast:(LWShelfPodcast *)podcast source:(id<LWShelfSource>)source {
    let isSame = [podcast.identifier isEqualToString:_identifier] && [podcast.name isEqualToString:_name];
    if (isSame && (_picture || CACurrentMediaTime() - _asked < kPatience)) return;

    _asked = CACurrentMediaTime();
    _identifier = podcast.identifier;
    _name = podcast.name;
    if (!isSame) _picture = nil;

    // A cover that is known arrives before the letter is painted.
    let asked = podcast.identifier;
    __block BOOL isLate = NO;
    @weakify(self);
    [source loadCoverOfPodcast:asked drawnAt:NSWidth(self.frame) completion:^(id cover) {
        @strongify(self);
        if (self && [asked isEqualToString:self->_identifier]) [self takeCover:cover animated:isLate];
    }];
    isLate = YES;
    if (!_picture) [self showLetter];
}

- (void)takeCover:(id)cover animated:(BOOL)isAnimated {
    _picture = cover;
    if (isAnimated && self.window) LWShelfDissolve(_face, LWShelfFadeTime);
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
    let first = _name.length ? [_name substringWithRange:[_name rangeOfComposedCharacterSequenceAtIndex:0]].localizedUppercaseString : @"";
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
