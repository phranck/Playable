//
//  LWShelfView.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWShelfView.h"
#import "LWShelfLayout.h"
#import "LWShelfMotion.h"
#import "LWShelfPictures.h"
#import "LWSpineView.h"
#import "Macros.h"
#import "NSColor+Shelf.h"

/// How much of the shadow of the floor stands above it, in points.
static const CGFloat kFloorShadow = 3;
static const NSTimeInterval kAppearanceTime = 0.5;

/// What lies above what. Everything further right covers its left neighbor, so gliding aside uncovers it.
typedef NS_ENUM(NSInteger, LWShelfLevel) {
    LWShelfLevelBack = -1,
    /// The pages lie between this and the next one, by their number.
    LWShelfLevelPages = 0,
    LWShelfLevelLeftRail = 10,
    LWShelfLevelFloor,
    LWShelfLevelBooks,
    LWShelfLevelRightRail = 100,
    LWShelfLevelPlayer
};

@interface LWShelfView ()
@property (nonatomic, strong) id<LWShelfSource> source;
@property (nonatomic, strong) LWShelfLayout *arrangement;
@property (nonatomic, copy) NSArray<LWSpineView *> *pages;
@property (nonatomic, strong) NSMutableDictionary<NSNumber *, LWShelfContentProvider> *providers;
@property (nonatomic, strong, nullable) NSView *player;
@property (nonatomic) CGFloat playerWidth;
/// The sheet that is on screen, which the state may have left already.
@property (nonatomic) LWShelfPage shownPage;
/// Counts the motions, so the end of a replaced one changes nothing.
@property (nonatomic) NSUInteger motion;
@end

@implementation LWShelfView {
    CALayer *_back, *_leftRail, *_rightRail, *_floor;
    CGFloat _paintedHeight, _paintedScale;
}

- (instancetype)initWithSource:(id<LWShelfSource>)source {
    if (!(self = [super initWithFrame:NSZeroRect])) return nil;

    _source = source;
    _state = LWShelfState.new;
    _providers = NSMutableDictionary.new;
    self.wantsLayer = YES;
    self.layer.masksToBounds = YES;

    _back = [self addLayerAtLevel:LWShelfLevelBack];
    _back.backgroundColor = NSColor.shelfBackColor.CGColor;
    _leftRail = [self addLayerAtLevel:LWShelfLevelLeftRail];
    _rightRail = [self addLayerAtLevel:LWShelfLevelRightRail];
    _floor = [self addLayerAtLevel:LWShelfLevelFloor];

    @weakify(self);
    let pages = [NSMutableArray<LWSpineView *> new];
    for (LWShelfPage page = LWShelfPageToday; page <= LWShelfPageSearch; page++) {
        let spine = [[LWSpineView alloc] initWithPage:page];
        spine.toggle = ^(LWShelfPage asked) {
            @strongify(self);
            [self togglePage:asked];
        };
        [self addSubview:spine];
        spine.layer.zPosition = LWShelfLevelPages + page;
        [pages addObject:spine];
    }
    _pages = pages;

    [_state updatePodcasts:source.podcasts];
    source.didChange = ^{
        @strongify(self);
        [self sourceDidChange];
    };

    return self;
}

- (CALayer *)addLayerAtLevel:(LWShelfLevel)level {
    let layer = CALayer.layer;
    layer.zPosition = level;
    [self.layer addSublayer:layer];
    return layer;
}

- (BOOL)isFlipped { return YES; }
- (BOOL)mouseDownCanMoveWindow { return NO; }
- (BOOL)acceptsFirstResponder { return YES; }

// MARK: - What is open

- (void)setContentProvider:(LWShelfContentProvider)provider forPage:(LWShelfPage)page {
    self.providers[@(page)] = provider;
}

- (void)setPlayer:(NSView *)player width:(CGFloat)width {
    if (player != self.player) {
        [self.player removeFromSuperview];
        self.player = player;
        if (player) {
            [self addSubview:player];
            player.wantsLayer = YES;
            player.layer.zPosition = LWShelfLevelPlayer;
        }
    }
    self.playerWidth = player ? width : 0;
    [self arrangeAnimated:YES];
}

- (void)togglePage:(LWShelfPage)page {
    [self.state togglePage:page];
    [self arrangeAnimated:YES];
}

- (void)toggleBook:(NSString *)identifier {
    [self.state toggleBook:identifier];
    [self arrangeAnimated:YES];
}

- (void)close {
    if ([self.state closeOneLevel]) [self arrangeAnimated:YES];
}

- (void)sourceDidChange {
    [self.state updatePodcasts:self.source.podcasts];
    [self arrangeAnimated:YES];
}

- (void)keyDown:(NSEvent *)event {
    // Escape arrives as this character on every keyboard.
    if ([event.charactersIgnoringModifiers isEqualToString:@"\x1b"] && [self.state closeOneLevel]) [self arrangeAnimated:YES];
    else [super keyDown:event];
}

- (void)mouseDown:(NSEvent *)event {
    [self close];
}

// MARK: - Arranging

- (void)setFrameSize:(NSSize)size {
    [super setFrameSize:size];
    [self arrangeAnimated:NO];
}

- (void)viewDidChangeBackingProperties {
    [super viewDidChangeBackingProperties];
    [self arrangeAnimated:NO];
}

/// Shows the state. Everything gets its final size at once and glides to its place.
- (void)arrangeAnimated:(BOOL)isAnimated {
    let size = self.bounds.size;
    if (size.width <= 0 || size.height <= 0) return;

    let scale = self.window.backingScaleFactor ?: 1;
    let wide = [NSMutableArray<NSNumber *> new];
    for (LWShelfPodcast *book in self.state.books) [wide addObject:@([self.state isWide:book])];
    self.arrangement = [[LWShelfLayout alloc] initWithSize:size
                                                      page:self.state.openPage
                                               playerWidth:self.playerWidth
                                                      wide:wide
                                                     scale:scale];
    let motion = ++self.motion;

    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    [CATransaction setCompletionBlock:^{
        if (motion == self.motion) [self motionDidEnd];
    }];
    [self arrangePagesAnimated:isAnimated];
    [self arrangeRailsAnimated:isAnimated];
    [CATransaction commit];
}

- (void)motionDidEnd {
    for (LWSpineView *spine in self.pages) {
        [spine removeSheet];
        spine.hidden = NSWidth(spine.frame) <= 0;
    }
}

/// Gives a layer its place and lets it glide there from where it is seen.
- (void)move:(CALayer *)layer to:(CGRect)frame animated:(BOOL)isAnimated {
    let from = LWShelfSeenX(layer);
    layer.frame = frame;
    if (isAnimated) LWShelfGlide(layer, from + layer.anchorPoint.x * (frame.size.width - layer.bounds.size.width));
    else [layer removeAnimationForKey:@"glide"];
}

- (void)moveView:(NSView *)view to:(CGRect)frame animated:(BOOL)isAnimated {
    let from = LWShelfSeenX(view.layer);
    view.frame = frame;
    if (isAnimated) LWShelfGlide(view.layer, from);
    else [view.layer removeAnimationForKey:@"glide"];
}

- (void)arrangePagesAnimated:(BOOL)isAnimated {
    let open = self.state.openPage;
    if (self.shownPage != open && self.shownPage != LWShelfPageNone) [self.pages[self.shownPage - 1] closeSheetAnimated:isAnimated];

    for (LWSpineView *spine in self.pages) {
        let place = [self.arrangement frameOfPage:spine.page];
        if (place.size.width > 0) spine.hidden = NO;
        [self moveView:spine to:place animated:isAnimated && !spine.isHidden];
    }
    if (self.shownPage == open) return;

    self.shownPage = open;
    if (open == LWShelfPageNone) return;

    let spine = self.pages[open - 1];
    let provider = self.providers[@(open)];
    [spine openSheetWithContent:provider ? provider() : nil width:NSWidth(spine.frame) - LWShelfSpineWidth animated:isAnimated];
}

- (void)arrangeRailsAnimated:(BOOL)isAnimated {
    let height = NSHeight(self.bounds), scale = self.window.backingScaleFactor;
    let shelf = self.arrangement.shelf;
    let floor = self.arrangement.floor;

    _back.frame = self.bounds;
    [self move:_leftRail to:self.arrangement.leftRail animated:isAnimated];
    [self move:_rightRail to:self.arrangement.rightRail animated:isAnimated];
    _floor.frame = CGRectMake(shelf.origin.x, floor.origin.y - kFloorShadow, shelf.size.width, floor.size.height + kFloorShadow);
    if (self.player) [self moveView:self.player to:self.arrangement.player animated:isAnimated];

    if (scale > 0 && (height != _paintedHeight || scale != _paintedScale)) {
        _paintedHeight = height;
        _paintedScale = scale;
        [self paintRails];
    }
}

- (void)paintRails {
    [self.effectiveAppearance performAsCurrentDrawingAppearance:^{
        id rail = [LWShelfPictures railWithHeight:self->_paintedHeight scale:self->_paintedScale];
        self->_leftRail.contents = rail;
        self->_rightRail.contents = rail;
        self->_floor.contents = [LWShelfPictures floorWithScale:self->_paintedScale];
    }];
}

- (void)viewDidChangeEffectiveAppearance {
    [super viewDidChangeEffectiveAppearance];
    if (_paintedHeight <= 0) return;

    for (CALayer *layer in @[_leftRail, _rightRail, _floor]) LWShelfDissolve(layer, kAppearanceTime);
    LWShelfAtOnce(^{ [self paintRails]; });
}

@end
