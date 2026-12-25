//
//  LWPlayerPage.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWPlayerPage.h"
#import "LWShelfHeading.h"
#import "LWShelfMotion.h"
#import "Macros.h"
#import "NSColor+Shelf.h"

const CGFloat LWPlayerPageMargin = 34;

/// The line of the heading in the design. That of the font is taller.
static const CGFloat kHeadingLine = 45;
/// The weight 750 of San Francisco.
static const NSFontWeight kHeadingWeight = 0.48;
/// How far an edge fades beyond which the page goes on.
static const CGFloat kFade = 48;

/// Counts from the top.
@interface LWPlayerSheet : NSView
@end

@implementation LWPlayerSheet
- (BOOL)isFlipped { return YES; }
@end

@implementation LWPlayerPage {
    NSScrollView *_scroller;
    /// Holds the scroller and carries the soft edges.
    LWPlayerSheet *_window;
    CAGradientLayer *_edges;
    LWPlayerSheet *_sheet;
    NSTextField *_headline;
}

- (instancetype)initWithTitle:(NSString *)title {
    if (!(self = [super initWithFrame:NSZeroRect])) return nil;

    _ground = NSColor.shelfTextColor;
    _ink = NSColor.shelfPaperColor;
    self.wantsLayer = YES;
    self.accessibilityElement = YES;
    self.accessibilityRole = NSAccessibilityGroupRole;
    self.accessibilityLabel = title;

    _sheet = LWPlayerSheet.new;
    _scroller = NSScrollView.new;
    _scroller.drawsBackground = NO;
    _scroller.hasVerticalScroller = YES;
    _scroller.autohidesScrollers = YES;
    _scroller.scrollerStyle = NSScrollerStyleOverlay;
    _scroller.automaticallyAdjustsContentInsets = NO;
    _scroller.documentView = _sheet;
    _scroller.accessibilityLabel = title;
    _window = LWPlayerSheet.new;
    _window.wantsLayer = YES;
    [_window addSubview:_scroller];
    [self addSubview:_window];
    _edges = CAGradientLayer.layer;
    _window.layer.mask = _edges;
    _scroller.contentView.postsBoundsChangedNotifications = YES;
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(softenEdges) name:NSViewBoundsDidChangeNotification object:_scroller.contentView];

    _headline = [self.class labelWithText:title size:44 weight:kHeadingWeight tracking:-1.5];
    _headline.accessibilityElement = NO;
    _heading = [[LWShelfHeading alloc] initWithText:title];
    [self takeViews:@[]];
    [self color];
    return self;
}

+ (NSTextField *)labelWithText:(NSString *)text size:(CGFloat)size weight:(NSFontWeight)weight tracking:(CGFloat)tracking {
    let label = [NSTextField labelWithAttributedString:[[NSAttributedString alloc] initWithString:text attributes:@{
        NSFontAttributeName: [NSFont systemFontOfSize:size weight:weight], NSKernAttributeName: @(tracking),
        NSForegroundColorAttributeName: NSColor.shelfTextColor
    }]];
    [label sizeToFit];
    return label;
}

- (BOOL)isFlipped { return YES; }

/// Nothing here belongs to the shelf below.
- (void)mouseDown:(NSEvent *)event {}

- (NSArray<NSView *> *)contents { return _sheet.subviews; }

- (void)takeViews:(NSArray<NSView *> *)views {
    let all = [@[_headline, _heading] arrayByAddingObjectsFromArray:views];
    if (![_sheet.subviews isEqualToArray:all]) _sheet.subviews = all;
    self.needsLayout = YES;
}

- (void)refresh {}

// MARK: - Colors

- (void)setGround:(NSColor *)ground ink:(NSColor *)ink {
    _ground = ground;
    _ink = ink;
}

- (void)color {
    [self.effectiveAppearance performAsCurrentDrawingAppearance:^{ self.layer.backgroundColor = NSColor.shelfSheetColor.CGColor; }];
}

- (void)viewDidChangeEffectiveAppearance {
    [super viewDidChangeEffectiveAppearance];
    [self color];
}

// MARK: - Places

- (void)setFrameSize:(NSSize)size {
    [super setFrameSize:size];
    self.needsLayout = YES;
}

- (CGFloat)layoutSheetFrom:(CGFloat)top width:(CGFloat)width { return top; }

- (void)layout {
    [super layout];
    _window.frame = _scroller.frame = self.bounds;
    // A label keeps 2 points beside its text.
    [_headline setFrameOrigin:NSMakePoint(LWPlayerPageMargin - 2, LWPlayerPageMargin - (NSHeight(_headline.frame) - kHeadingLine) / 2)];
    _heading.frame = _headline.frame;
    let end = [self layoutSheetFrom:LWPlayerPageMargin + kHeadingLine width:NSWidth(self.bounds) - 2 * LWPlayerPageMargin];
    _sheet.frame = NSMakeRect(0, 0, NSWidth(self.bounds), MAX(NSHeight(self.bounds), end + LWPlayerPageMargin));
    [self softenEdges];
}

- (CGFloat)roomAbove { return MAX(0, NSMinY(_scroller.contentView.bounds)); }
- (CGFloat)roomBelow { return MAX(0, NSHeight(_sheet.frame) - NSMaxY(_scroller.contentView.bounds)); }
- (BOOL)goesOnAbove { return self.roomAbove >= 1; }
- (BOOL)goesOnBelow { return self.roomBelow >= 1; }

/// An edge gets the softer the more lies beyond it, up to a limit.
- (void)softenEdges {
    let height = NSHeight(self.bounds);
    if (height <= 2 * kFade) return;

    id (^alpha)(CGFloat) = ^(CGFloat room) { return (id)[NSColor colorWithWhite:0 alpha:1 - MIN(1, room / kFade)].CGColor; };
    LWShelfAtOnce(^{
        self->_edges.frame = self->_window.bounds;
        self->_edges.locations = @[@0, @(kFade / height), @(1 - kFade / height), @1];
        self->_edges.colors = @[alpha(self.roomAbove), alpha(0), alpha(0), alpha(self.roomBelow)];
    });
}

@end
