//
//  LWBookSpineView.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWBookSpineView.h"
#import "LWAppLanguage.h"
#import "LWCoverPalette.h"
#import "LWLiveBars.h"
#import "LWPodcastLanguage.h"
#import "LWShelfLayout.h"
#import "LWShelfMotion.h"
#import "LWShelfPictures.h"
#import "LWShelfWords.h"
#import "Macros.h"
#import "NSColor+Shelf.h"

static const CGFloat kButtonEdge = 46;
/// The button of a suggestion, how far it stays above the image, and how much of the colors is left.
static const CGFloat kPlusEdge = 40, kPlusGap = 16;
static const CGFloat kPaleGround = 0.16, kPaleInk = 0.72;
/// The free room between image, word, bars, button and lettering, from the image upward.
static const CGFloat kGap = 10, kButtonGap = 12;
static const CGFloat kWordHeight = 17;
/// What a badge with a digit needs below the name, in addition to the room that is free anyway. Without a badge the note may stand there.
static const CGFloat kDigitRoom = 32;
static const CGFloat kBadgeGap = 6;
static const CGFloat kButtonGrowth = 1.1;
/// The narrowest spine that has room for the button.
static const CGFloat kControlsWidth = 56;
/// The circle with the number of new episodes, and the room beside a number that is wider.
static const CGFloat kCountEdge = 20, kCountPadding = 6;
static const NSTimeInterval kControlsFade = 0.3;
static const CGFloat kShadowWidth = 22, kShadowStrength = 0.46;
/// Where the shadow begins below the top of the spine, in points.
static const CGFloat kShadowTop = 9;
/// The width of the pictures of worn edges, in points. Every book begins somewhere else in them.
static const NSUInteger kWearRange = 388;

@implementation LWBookSpineView {
    /// Everything that grows under the pointer.
    CALayer *_body, *_face, *_shadow;
    CALayer *_button, *_sign, *_word, *_circle, *_digits;
    LWLiveBars *_bars;
    LWBook *_painted;
    /// The next picture with its size, until it is shown.
    id _next;
    CGSize _size, _nextSize, _askedSize;
    /// How far the name reaches down, and how high the controls are, both in the picture that is seen and in the next one.
    CGFloat _titleEnd, _nextTitleEnd, _controlsHeight, _nextControlsHeight;
    CGFloat _scale;
    NSString *_askedLook;
    /// Counts the pictures that were asked for, and tells which of them was taken last.
    NSUInteger _asked, _taken;
    /// Who waits for the picture that is being painted, or `nil` where none is.
    NSMutableArray<dispatch_block_t> *_waiting;
    BOOL _hasControls;
    /// Whether the picture that is seen shows a suggestion.
    BOOL _isPale, _isNextPale;
    /// How many new episodes the circle tells of, both on the picture that is seen and on the next one. `0` without a circle.
    NSUInteger _count, _nextCount;
}

- (instancetype)initWithPodcast:(LWShelfPodcast *)podcast {
    if (!(self = [super initWithFrame:NSZeroRect])) return nil;

    _podcast = podcast;
    _book = LWBook.new;
    let colors = [LWCoverPalette.sharedPalette colorsForPodcast:podcast.identifier name:podcast.name cover:NULL];
    _book.groundColor = colors.ground;
    _book.inkColor = colors.ink;
    [self takeBook:podcast.bookID];

    self.wantsLayer = YES;
    _body = CALayer.layer;
    _face = CALayer.layer;
    _face.contentsGravity = kCAGravityResize;
    _shadow = CALayer.layer;
    _shadow.opacity = 0;
    _controls = CALayer.layer;
    [self.layer addSublayer:_body];
    for (CALayer *layer in @[_face, _shadow, _controls]) [_body addSublayer:layer];

    _button = CALayer.layer;
    _button.bounds = CGRectMake(0, 0, kButtonEdge, kButtonEdge);
    _button.cornerRadius = kButtonEdge / 2;
    _sign = CALayer.layer;
    _sign.position = CGPointMake(kButtonEdge / 2, kButtonEdge / 2);
    [_button addSublayer:_sign];
    _bars = LWLiveBars.layer;
    _word = CALayer.layer;
    _circle = CALayer.layer;
    _circle.cornerRadius = kCountEdge / 2;
    _digits = CALayer.layer;
    [_circle addSublayer:_digits];
    for (CALayer *layer in @[_button, _bars, _word, _circle]) {
        layer.opacity = 0;
        [_controls addSublayer:layer];
    }

    @weakify(self);
    _spine = LWShelfHotspot.new;
    _spine.accessibilityExpanded = NO;
    _spine.look = ^(BOOL over, BOOL down) { @strongify(self); [self growUnderPointer]; };
    [self addSubview:_spine];
    _listen = LWShelfHotspot.new;
    _listen.hidden = YES;
    _listen.look = ^(BOOL over, BOOL down) {
        @strongify(self);
        [self growUnderPointer];
        [self->_button setValue:@(over ? kButtonGrowth : 1) forKeyPath:@"transform.scale"];
    };
    [self addSubview:_listen];
    return self;
}

/// Gives the book the look that follows from an ID.
- (void)takeBook:(NSString *)identifier {
    NSUInteger wear = 0;
    for (NSUInteger i = 0; i < identifier.length; i++) wear = wear * 31 + [identifier characterAtIndex:i];
    _book.identifier = identifier;
    _book.wear = wear % kWearRange;
    _askedLook = nil;
}

- (void)setPodcast:(LWShelfPodcast *)podcast {
    _podcast = podcast;
    if (![_book.identifier isEqualToString:podcast.bookID]) [self takeBook:podcast.bookID];
}

- (BOOL)isFlipped { return YES; }

- (id)picture { return _face.contents; }

- (void)setCover:(id)cover ground:(uint32_t)ground ink:(uint32_t)ink {
    _book.cover = (__bridge CGImageRef)cover;
    _book.groundColor = ground;
    _book.inkColor = ink;
    _askedLook = nil;
}

// MARK: - Painting

- (BOOL)prepareSize:(CGSize)size scale:(CGFloat)scale now:(NSDate *)now completion:(dispatch_block_t)done {
    let podcast = self.podcast;
    let isPale = self.isSuggestion;
    let isAudible = !isPale && LWShelfBroadcastIsAudible(podcast.broadcast);
    let isOnAir = !isPale && podcast.broadcast != LWShelfBroadcastNone;
    _book.title = podcast.name;
    _book.text = podcast.text;
    _book.live = isAudible;
    _book.strongNote = NSWorkspace.sharedWorkspace.accessibilityDisplayShouldIncreaseContrast;
    let hasNote = !isPale && size.width >= LWShelfNoteWidth;
    let count = hasNote && !isOnAir ? podcast.newEpisodes : 0;
    _book.shortNote = count > 0;
    _book.note = count ? podcast.latestTitle : hasNote ? [LWShelfWords noteOfPodcast:podcast now:now] : nil;
    let controls = isPale ? kPlusGap + kPlusEdge + kButtonGap : count ? kGap + kCountEdge + kButtonGap : !isOnAir || size.width < LWShelfNoteWidth ? 0
        : isAudible && size.width >= kControlsWidth ? kGap + kWordHeight + kGap + LWLiveBars.size.height + kButtonGap + kButtonEdge + kButtonGap
                                                    : kGap + LWLiveBars.size.height + kButtonGap;
    _book.controlsHeight = controls;
    _book.titleReserve = self.hasDigit && size.width >= LWShelfLetteringWidth ? kDigitRoom : 0;
    _spine.accessibilityLabel = [LWShelfWords labelOfPodcast:podcast now:now];
    _listen.accessibilityLabel = [self listenLabel];

    let look = [NSString stringWithFormat:@"%@|%@|%lu|%d|%d|%g|%g|%g|%@", _book.title, _book.note, count, _book.isLive, _book.isStrongNote, _book.controlsHeight, _book.titleReserve, scale,
                isPale ? self.effectiveAppearance.name : nil];
    if (CGSizeEqualToSize(size, _askedSize) && [look isEqualToString:_askedLook]) {
        // The same picture may still be on its way for a motion that was replaced by this one.
        if (_waiting) [_waiting addObject:done];
        return _waiting != nil;
    }
    if (scale <= 0) return NO;

    _askedSize = size;
    _askedLook = look;
    _scale = scale;
    let asked = ++_asked;
    LWBook *painted = [_book copy];
    if (isPale) [self bleach:painted];
    void (^take)(id, CGFloat) = ^(id picture, CGFloat titleEnd) {
        // An older picture of the same size fills in until the one with the new cover follows.
        if (asked < self->_taken || !CGSizeEqualToSize(size, self->_askedSize)) return;
        self->_taken = asked;
        self->_next = picture;
        self->_nextSize = size;
        self->_painted = painted;
        self->_isNextPale = isPale;
        self->_nextTitleEnd = titleEnd;
        self->_nextControlsHeight = controls;
        self->_nextCount = count;
    };
    if (size.width < LWShelfLetteringWidth) {
        // A plain stripe needs no renderer.
        take([LWShelfPictures stripeWithScale:scale], 0);
        _waiting = nil;
        return NO;
    }
    NSMutableArray<dispatch_block_t> *waiting = [NSMutableArray arrayWithObject:done];
    _waiting = waiting;
    // The language decides how the spine reads, so it is known before the first picture.
    [LWPodcastLanguage examinePodcast:podcast completion:^(BOOL isEnglish) {
        self->_book.english = painted.english = isEnglish;
        [LWBookRenderer.sharedRenderer paintSpineOfBook:painted size:size scale:scale completion:^(id picture, CGFloat titleEnd) {
            take(picture, titleEnd);
            if (self->_waiting == waiting) self->_waiting = nil;
            for (dispatch_block_t next in waiting) next();
        }];
    }];
    return YES;
}

/// Takes most of the color out of a book.
- (void)bleach:(LWBook *)book {
    if (book.cover) book.cover = (__bridge CGImageRef)[LWShelfPictures paleCover:(__bridge id)book.cover];
    [self.effectiveAppearance performAsCurrentDrawingAppearance:^{
        let ground = [[NSColor.shelfSpineColor colorUsingColorSpace:NSColorSpace.sRGBColorSpace] blendedColorWithFraction:kPaleGround ofColor:[NSColor colorWithShelfValue:book.groundColor]];
        let ink = [ground blendedColorWithFraction:kPaleInk ofColor:[NSColor.shelfTextColor colorUsingColorSpace:NSColorSpace.sRGBColorSpace]];
        book.groundColor = [self valueOf:ground];
        book.inkColor = [self valueOf:ink];
    }];
}

- (uint32_t)valueOf:(NSColor *)color {
    return (uint32_t)lround(color.redComponent * 255) << 16 | (uint32_t)lround(color.greenComponent * 255) << 8 | (uint32_t)lround(color.blueComponent * 255);
}

- (NSString *)listenLabel {
    if (self.isSuggestion) return [NSString stringWithFormat:NSLocalizedString(@"Subscribe to %@", @"Round button on the spine of a suggestion"), self.podcast.name];
    return [NSString stringWithFormat:self.isListening ? NSLocalizedString(@"Pause %@", @"Round button on a spine")
                                                       : NSLocalizedString(@"Listen to %@ live", @"Round button on a spine"), self.podcast.name];
}

- (void)markEdge { [NSColor markShelfEdgeOf:self.layer color:[NSColor colorWithShelfValue:(_painted ?: _book).inkColor]]; }

- (void)showPreparedWhilstGliding:(BOOL)isGliding {
    if (!_next || (isGliding && _nextSize.width < _size.width)) return;

    _isPale = _isNextPale;
    _count = _nextCount;
    let isChange = _face.contents && _nextSize.width == _size.width;
    if (isChange && !self.isOut) LWShelfDissolve(_face, LWShelfFadeTime);
    LWShelfAtOnce(^{
        self->_face.contents = self->_next;
        self->_face.backgroundColor = self->_nextSize.width < LWShelfLetteringWidth ? [NSColor colorWithShelfValue:self->_painted.groundColor].CGColor : nil;
        self->_size = self->_nextSize;
        self->_titleEnd = self->_nextTitleEnd;
        self->_controlsHeight = self->_nextControlsHeight;
        [self place];
        [self markEdge];
    });
    _next = nil;
    [self showControls];
}

- (CGRect)freeRoom {
    if (!_painted) return CGRectZero;

    let top = _titleEnd + kBadgeGap;
    let foot = _size.height - [_painted spineFootForWidth:_size.width] - _controlsHeight - kBadgeGap;
    return CGRectMake(0, top, _size.width, MAX(0, foot - top));
}

- (void)settle { [self showPreparedWhilstGliding:NO]; }

/// Lays out everything for the size of the picture that is seen.
- (void)place {
    let size = _size;
    _body.bounds = (CGRect) {CGPointZero, size};
    _body.position = CGPointMake(size.width / 2, size.height / 2);
    _face.frame = _body.bounds;
    _shadow.frame = CGRectMake(size.width, 0, kShadowWidth, size.height);
    if (_controls.superlayer == _body) _controls.frame = _body.bounds;

    let foot = size.height - [_painted ?: _book spineFootForWidth:size.width];
    let isAudible = _painted.isLive && size.width >= kControlsWidth;
    let edge = _isPale ? MIN(kPlusEdge, size.width - 4) : kButtonEdge;
    _button.bounds = CGRectMake(0, 0, edge, edge);
    _button.cornerRadius = edge / 2;
    _sign.position = CGPointMake(edge / 2, edge / 2);
    if (_isPale) {
        _button.position = CGPointMake(size.width / 2, foot - kPlusGap - edge / 2);
        _listen.frame = CGRectMake((size.width - edge) / 2, foot - kPlusGap - edge, edge, edge);
        return;
    }
    _circle.position = CGPointMake(size.width / 2, foot - kGap - kCountEdge / 2);
    var y = foot - kGap;
    if (isAudible) {
        _word.position = CGPointMake(size.width / 2, y - kWordHeight / 2);
        y -= kWordHeight + kGap;
    }
    _bars.position = CGPointMake(size.width / 2, y - LWLiveBars.size.height / 2);
    y -= LWLiveBars.size.height + kButtonGap;
    _button.position = CGPointMake(size.width / 2, y - kButtonEdge / 2);
    _listen.frame = CGRectMake((size.width - kButtonEdge) / 2, y - kButtonEdge, kButtonEdge, kButtonEdge);
}

- (void)setFrameSize:(NSSize)size {
    [super setFrameSize:size];
    _spine.frame = self.bounds;
    if (CGSizeEqualToSize(_size, CGSizeZero)) {
        // Nothing is painted yet, so the color alone stands there.
        LWShelfAtOnce(^{
            self->_body.frame = self.bounds;
            self->_face.frame = self->_body.bounds;
            self->_face.backgroundColor = [NSColor colorWithShelfValue:self->_book.groundColor].CGColor;
        });
    }
}

/// During a live resize the last picture is stretched, and the new one follows at the end.
- (void)stretch {
    if (CGSizeEqualToSize(_size, CGSizeZero) || CGSizeEqualToSize(_size, self.bounds.size)) return;

    _size = self.bounds.size;
    LWShelfAtOnce(^{ [self place]; });
}

// MARK: - Broadcast

- (void)showControls {
    if (_isPale) {
        [self.effectiveAppearance performAsCurrentDrawingAppearance:^{ LWShelfAtOnce(^{ self->_button.backgroundColor = NSColor.shelfTextColor.CGColor; }); }];
        [self showSign];
    }
    if (_count) [self paintCount];
    let hasBars = !_isPale && !_count && _controlsHeight > 0;
    let isAudible = hasBars && _painted.isLive && _size.width >= kControlsWidth;
    if (hasBars) {
        LWShelfAtOnce(^{
            let ink = [NSColor colorWithShelfValue:self->_painted.inkColor];
            self->_bars.color = ink.CGColor;
            self->_button.backgroundColor = ink.CGColor;
            id word = [LWShelfPictures lineWithText:NSLocalizedString(@"Live", @"State of a podcast")
                                               font:[NSFont systemFontOfSize:14 weight:NSFontWeightSemibold]
                                           tracking:0 color:ink upright:NO limit:kControlsWidth scale:self->_scale];
            let size = [LWShelfPictures sizeOfPicture:word scale:self->_scale];
            self->_word.contents = word;
            self->_word.bounds = CGRectMake(0, 0, size.width, size.height);
            [self showSign];
        });
    }
    let duration = self.window && !_hasControls && hasBars ? kControlsFade : hasBars ? 0 : kControlsFade;
    LWShelfFade(_bars, hasBars, duration, 0);
    LWShelfFade(_word, isAudible, duration, 0);
    LWShelfFade(_circle, _count > 0, self.window ? kControlsFade : 0, 0);
    let hasButton = isAudible || (_isPale && _size.width >= LWShelfLetteringWidth);
    LWShelfFade(_button, hasButton, duration, 0);
    _hasControls = hasBars;
    [self showHotspots];
    [self moveBars];
}

/// Paints the number in the colors of the book, turned around.
- (void)paintCount {
    let number = [LWAppLanguage textOfNumber:@(_count) style:NSNumberFormatterDecimalStyle];
    id digits = [LWShelfPictures lineWithText:number font:[NSFont monospacedDigitSystemFontOfSize:13 weight:NSFontWeightSemibold] tracking:0
                                        color:[NSColor colorWithShelfValue:_painted.groundColor] upright:NO limit:kButtonEdge scale:_scale];
    let size = [LWShelfPictures sizeOfPicture:digits scale:_scale];
    LWShelfAtOnce(^{
        self->_circle.backgroundColor = [NSColor colorWithShelfValue:self->_painted.inkColor].CGColor;
        self->_circle.bounds = CGRectMake(0, 0, MAX(kCountEdge, size.width + 2 * kCountPadding), kCountEdge);
        self->_digits.contents = digits;
        self->_digits.bounds = CGRectMake(0, 0, size.width, size.height);
        self->_digits.position = CGPointMake(CGRectGetMidX(self->_circle.bounds), kCountEdge / 2);
    });
}

/// The button can be used whilst it is seen on a spine that stands in the shelf.
- (void)showHotspots {
    _spine.hidden = self.isLeaving;
    _listen.hidden = self.isLeaving || self.isOut || _button.opacity == 0;
}

- (void)setLeaving:(BOOL)leaving {
    _leaving = leaving;
    [self showHotspots];
}

- (void)showSign {
    if (!_painted || _scale <= 0) return;

    __block id sign;
    [self.effectiveAppearance performAsCurrentDrawingAppearance:^{
        sign = [LWShelfPictures sign:self->_isPale ? LWShelfSignPlus : self.isListening ? LWShelfSignPause : LWShelfSignPlay
                               color:self->_isPale ? NSColor.shelfPaperColor : [NSColor colorWithShelfValue:self->_painted.groundColor] scale:self->_scale];
    }];
    let size = [LWShelfPictures sizeOfPicture:sign scale:_scale];
    LWShelfAtOnce(^{
        self->_sign.contents = sign;
        self->_sign.bounds = CGRectMake(0, 0, size.width, size.height);
    });
}

- (void)setListening:(BOOL)listening {
    if (_listening == listening) return;

    _listening = listening;
    _listen.accessibilityLabel = [self listenLabel];
    [self showSign];
    [self moveBars];
}

- (void)setAwake:(BOOL)awake {
    if (_awake == awake) return;

    _awake = awake;
    [self moveBars];
}

- (void)moveBars {
    _bars.swinging = _hasControls && _painted.isLive && self.isAwake && !self.isListening;
    if (!_bars.isSwinging) [_bars showLevels:nil];
}

- (void)showLevels:(NSArray<NSNumber *> *)bands {
    if (self.isListening && self.isAwake && _hasControls) [_bars showLevels:bands];
}

// MARK: - Pointer

- (CGFloat)seenGrowth {
    return [[_body.presentationLayer ?: _body valueForKeyPath:@"transform.scale.y"] doubleValue];
}

- (void)growUnderPointer {
    let isOver = (_spine.isOver || _listen.isOver) && !self.isOut;
    let growth = isOver && !self.prefersNoMotion ? (CGFloat)BOOK_HOVER_SCALE : 1;
    if ([[_body valueForKeyPath:@"transform.scale.y"] doubleValue] == growth && (_shadow.opacity > 0) == isOver) return;

    if (isOver && !_shadow.contents && self.window) {
        LWShelfAtOnce(^{
            self->_shadow.contents = [LWShelfPictures shadowWithWidth:kShadowWidth strength:kShadowStrength scale:self.window.backingScaleFactor];
            self->_shadow.mask = CAShapeLayer.layer;
        });
    }
    if (isOver) {
        // The light comes from above, so the shadow begins lower the further it reaches.
        let edge = CGPathCreateMutable();
        let height = _size.height;
        const CGPoint corners[] = {{0, kShadowTop}, {kShadowWidth, kShadowTop + kShadowWidth}, {kShadowWidth, height - kShadowTop}, {0, height - kShadowTop}};
        CGPathAddLines(edge, NULL, corners, 4);
        LWShelfAtOnce(^{ ((CAShapeLayer *)self->_shadow.mask).path = edge; });
        CGPathRelease(edge);
    }
    let seen = self.seenGrowth;
    let time = BOOK_HOVER_MS / 1000.0;
    LWShelfFade(_shadow, isOver, time, 0);
    LWShelfAtOnce(^{ [self->_body setValue:@(growth) forKeyPath:@"transform.scale.y"]; });
    let grow = [CABasicAnimation animationWithKeyPath:@"transform.scale.y"];
    grow.fromValue = @(seen);
    grow.duration = self.prefersNoMotion ? 0 : time;
    grow.timingFunction = [CAMediaTimingFunction functionWithControlPoints:0.2F :0.7F :0.2F :1];
    [_body addAnimation:grow forKey:@"grow"];
    if (self.raise) self.raise(isOver);
}

- (void)setOut:(BOOL)out {
    if (_out == out) return;

    _out = out;
    _spine.accessibilityExpanded = out;
    [self showHotspots];
    LWShelfAtOnce(^{ self->_body.hidden = out; });
}

- (void)returnWithGrowth:(CGFloat)growth {
    LWShelfAtOnce(^{
        [self->_body addSublayer:self->_controls];
        self->_controls.transform = CATransform3DIdentity;
        self->_controls.frame = self->_body.bounds;
        [self->_body removeAllAnimations];
        [self->_body setValue:@(growth) forKeyPath:@"transform.scale.y"];
        [self->_shadow removeAllAnimations];
        self->_shadow.opacity = (float)((growth - 1) / (BOOK_HOVER_SCALE - 1));
    });
    self.out = NO;
    [_spine refreshPointer];
    [_listen refreshPointer];
}

@end
