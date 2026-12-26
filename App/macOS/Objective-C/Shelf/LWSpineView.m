//
//  LWSpineView.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWSpineView.h"
#import "LWShelfHeading.h"
#import "LWShelfLayout.h"
#import "LWShelfMotion.h"
#import "LWShelfPictures.h"
#import "LWShelfWords.h"
#import "Macros.h"
#import "NSColor+Shelf.h"
#import "NSTextField+Shelf.h"

const CGFloat LWSpineSheetTop = 101;
const CGFloat LWSpineSheetMargin = 34;

static const CGFloat kNameTop = 26;
/// The name of today stands below the window buttons.
static const CGFloat kNameTopOfToday = 54;
static const CGFloat kButtonEdge = 40;
/// The badges of all fixed spines stand in one row, above the buttons of today.
const CGFloat LWSpineBadgeFoot = 118;
static const CGFloat kBadgeGap = 6;
static const NSTimeInterval kContentFadeIn = 0.45;
static const NSTimeInterval kContentDelay = 0.12;
static const NSTimeInterval kContentFadeOut = 0.3;
static const NSTimeInterval kAppearanceTime = 0.5;
/// The weight 650 of San Francisco.
static const NSFontWeight kNameWeight = 0.35;

/// A flipped view that only gathers other views.
@interface LWSpineSheet : NSView
@end

@implementation LWSpineSheet
- (BOOL)isFlipped { return YES; }
@end

/// A round button at the foot of the spine of today.
@interface LWSpineButton : NSObject
@property (nonatomic, strong) LWShelfHotspot *hotspot;
@property (nonatomic, strong) CALayer *ground, *sign;
@property (nonatomic) LWShelfSign kind;
/// The distance of its lower edge from the lower edge of the window, in points.
@property (nonatomic) CGFloat bottom;
@end

@implementation LWSpineButton
@end

@implementation LWSpineView {
    CALayer *_ground, *_name;
    LWShelfHotspot *_spine;
    NSArray<LWSpineButton *> *_buttons;
    LWSpineSheet *_sheet, *_content;
    NSView *_filling;
    NSTextField *_headline;
    NSView *_heading;
    CGSize _paintedSize;
    CGFloat _paintedScale;
    BOOL _isOpen;
}

- (instancetype)initWithPage:(LWShelfPage)page {
    if (!(self = [super initWithFrame:NSZeroRect])) return nil;

    _page = page;
    self.wantsLayer = YES;
    _ground = CALayer.layer;
    _name = CALayer.layer;
    [self.layer addSublayer:_ground];
    [self.layer addSublayer:_name];

    @weakify(self);
    _spine = [LWShelfHotspot new];
    _spine.accessibilityLabel = [LWShelfWords nameOfPage:page];
    _spine.accessibilityExpanded = NO;
    _spine.action = ^{
        @strongify(self);
        if (self.toggle) self.toggle(self.page);
    };
    [self addSubview:_spine];

    _buttons = page == LWShelfPageToday ? @[
        [self buttonForPage:LWShelfPageSearch sign:LWShelfSignSearch bottom:66],
        [self buttonForPage:LWShelfPageSettings sign:LWShelfSignSettings bottom:20]
    ] : @[];

    return self;
}

- (LWSpineButton *)buttonForPage:(LWShelfPage)page sign:(LWShelfSign)sign bottom:(CGFloat)bottom {
    let button = LWSpineButton.new;
    button.kind = sign;
    button.bottom = bottom;
    button.ground = CALayer.layer;
    button.ground.cornerRadius = kButtonEdge / 2;
    button.ground.opacity = 0;
    button.sign = CALayer.layer;
    [self.layer addSublayer:button.ground];
    [self.layer addSublayer:button.sign];

    @weakify(self);
    let ground = button.ground;
    button.hotspot = [LWShelfHotspot new];
    button.hotspot.accessibilityLabel = [LWShelfWords nameOfPage:page];
    button.hotspot.look = ^(BOOL over, BOOL down) { LWShelfFade(ground, down ? 0.12F : over ? 0.06F : 0, LWShelfFadeTime, 0); };
    button.hotspot.action = ^{
        @strongify(self);
        if (self.toggle) self.toggle(page);
    };
    [self addSubview:button.hotspot];
    return button;
}

- (BOOL)isFlipped { return YES; }

- (NSArray<LWShelfHotspot *> *)hotspots {
    return [@[_spine] arrayByAddingObjectsFromArray:[_buttons valueForKey:@"hotspot"]];
}

/// The width of the spine without its sheet.
- (CGFloat)spineWidth { return LWShelfSpineWidthOfPage(self.page); }

- (CGRect)freeRoom {
    let top = CGRectGetMaxY(_name.frame) + kBadgeGap;
    return CGRectMake(0, top, self.spineWidth, MAX(0, NSHeight(self.bounds) - LWSpineBadgeFoot - top));
}

- (NSView *)heading { return _isOpen ? _heading : nil; }
- (NSView *)content { return _isOpen ? _filling : nil; }

- (NSView *)placeOfReturn {
    let content = (id<LWSpineSheetContent>)self.content;
    return ([content respondsToSelector:@selector(placeOfReturn)] ? content.placeOfReturn : nil) ?: self.heading;
}

// MARK: - Sheet

- (void)openSheetWithContent:(NSView *)content width:(CGFloat)width animated:(BOOL)isAnimated {
    [self dropSheet];
    _isOpen = YES;
    _spine.accessibilityExpanded = YES;

    _sheet = [[LWSpineSheet alloc] initWithFrame:NSMakeRect(self.spineWidth, 0, width, NSHeight(self.bounds))];
    _sheet.wantsLayer = YES;
    _content = [[LWSpineSheet alloc] initWithFrame:_sheet.bounds];
    _content.wantsLayer = YES;

    if ([content conformsToProtocol:@protocol(LWSpineSheetContent)]) _heading = ((id<LWSpineSheetContent>)content).heading;
    else {
        _headline = [NSTextField shelfHeadlineWithText:[LWShelfWords nameOfPage:self.page]];
        // The heading already says it.
        _headline.cell.accessibilityElement = NO;
        [_content addSubview:_headline];
        _heading = [[LWShelfHeading alloc] initWithText:_headline.stringValue];
        _heading.frame = _headline.frame;
        [_content addSubview:_heading];
    }
    _filling = content;
    if (content) {
        content.frame = _content.bounds;
        [_content addSubview:content];
    }
    [_sheet addSubview:_content];
    [self addSubview:_sheet];
    [self colorSheet];

    if (isAnimated) {
        _content.layer.opacity = 0;
        LWShelfFade(_content.layer, 1, kContentFadeIn, kContentDelay);
    }
}

- (void)closeSheetAnimated:(BOOL)isAnimated {
    _isOpen = NO;
    _spine.accessibilityExpanded = NO;
    LWShelfFade(_content.layer, 0, isAnimated ? kContentFadeOut : 0, 0);
}

- (BOOL)reopenSheetAnimated:(BOOL)isAnimated {
    if (!self.keepsSheet || !_sheet || _isOpen) return NO;

    _isOpen = YES;
    _spine.accessibilityExpanded = YES;
    [self fitSheet];
    if (!_sheet.superview) [self addSubview:_sheet];
    LWShelfFade(_content.layer, 1, isAnimated ? kContentFadeIn : 0, 0);
    return YES;
}

- (void)setKeepsSheet:(BOOL)keepsSheet {
    _keepsSheet = keepsSheet;
    if (!keepsSheet && !_isOpen && !_sheet.superview) [self dropSheet];
}

- (void)removeSheet {
    if (_isOpen) return;

    if (self.keepsSheet) [_sheet removeFromSuperview];
    else [self dropSheet];
}

- (void)dropSheet {
    [_sheet removeFromSuperview];
    _sheet = _content = nil;
    _filling = nil;
    _headline = nil;
    _heading = nil;
}

/// Gives an open sheet the room beside the spine.
- (void)fitSheet {
    let size = self.bounds.size;
    _sheet.frame = NSMakeRect(self.spineWidth, 0, size.width - self.spineWidth, size.height);
    for (NSView *view in _content.subviews) if (view != _heading && view != _headline) view.frame = _sheet.bounds;
    _content.frame = _sheet.bounds;
}

- (void)colorSheet {
    [self.effectiveAppearance performAsCurrentDrawingAppearance:^{
        LWShelfAtOnce(^{ self->_sheet.layer.backgroundColor = NSColor.shelfSheetColor.CGColor; });
    }];
}

// MARK: - Painting

- (void)setFrameSize:(NSSize)size {
    [super setFrameSize:size];

    LWShelfAtOnce(^{
        self->_ground.frame = CGRectMake(0, 0, self.spineWidth, size.height);
        for (LWSpineButton *button in self->_buttons) {
            let place = CGRectMake((self.spineWidth - kButtonEdge) / 2, size.height - button.bottom - kButtonEdge, kButtonEdge, kButtonEdge);
            button.hotspot.frame = place;
            button.ground.frame = place;
            button.sign.position = CGPointMake(CGRectGetMidX(place), CGRectGetMidY(place));
        }
    });
    _spine.frame = NSMakeRect(0, 0, MIN(self.spineWidth, size.width), size.height);
    if (_isOpen) [self fitSheet];
    [self paintIfNeeded];
}

- (void)paintIfNeeded {
    let scale = self.window.backingScaleFactor;
    let size = _ground.bounds.size;
    if (scale <= 0 || size.height <= 0 || (CGSizeEqualToSize(size, _paintedSize) && scale == _paintedScale)) return;

    _paintedSize = size;
    _paintedScale = scale;
    [self.effectiveAppearance performAsCurrentDrawingAppearance:^{ LWShelfAtOnce(^{ [self paintWithSize:size scale:scale]; }); }];
}

- (void)markEdge {
    [self.effectiveAppearance performAsCurrentDrawingAppearance:^{ [NSColor markShelfEdgeOf:self->_ground color:NSColor.shelfTextColor]; }];
}

- (void)paintWithSize:(CGSize)size scale:(CGFloat)scale {
    _ground.contents = [LWShelfPictures spineWithSize:size scale:scale];
    [self markEdge];

    let top = self.page == LWShelfPageToday ? kNameTopOfToday : kNameTop;
    let foot = _buttons.count ? _buttons.firstObject.bottom + kButtonEdge : kNameTop;
    id name = [LWShelfPictures lineWithText:[LWShelfWords nameOfPage:self.page]
                                       font:[NSFont systemFontOfSize:21 weight:kNameWeight]
                                   tracking:-0.2
                                      color:NSColor.shelfTextColor
                                    upright:YES
                                      limit:size.height - top - foot
                                      scale:scale];
    let line = [LWShelfPictures sizeOfPicture:name scale:scale];
    _name.contents = name;
    _name.frame = CGRectMake(round((self.spineWidth - line.width) / 2 * scale) / scale, top, line.width, line.height);

    for (LWSpineButton *button in _buttons) {
        id sign = [LWShelfPictures sign:button.kind color:NSColor.shelfTextColor scale:scale];
        let edge = [LWShelfPictures sizeOfPicture:sign scale:scale];
        button.sign.contents = sign;
        button.sign.bounds = CGRectMake(0, 0, edge.width, edge.height);
        button.ground.backgroundColor = NSColor.shelfTextColor.CGColor;
    }
}

- (void)viewDidChangeBackingProperties {
    [super viewDidChangeBackingProperties];
    [self paintIfNeeded];
}

- (void)viewDidChangeEffectiveAppearance {
    [super viewDidChangeEffectiveAppearance];
    if (CGSizeEqualToSize(_paintedSize, CGSizeZero)) return;

    LWShelfDissolve(self.layer, kAppearanceTime);
    _paintedSize = CGSizeZero;
    [self paintIfNeeded];
    [self colorSheet];
}

@end
