//
//  LWSettingsPage.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWSettingsPage.h"
#import "LWSettingsText.h"
#import "LWShelfHeading.h"
#import "LWSpineView.h"
#import "Macros.h"
#import "NSColor+Shelf.h"

/// The weight 750 of San Francisco.
static const NSFontWeight kHeadingWeight = 0.48;
/// How much of the padding of the first row lies in the distance below the heading, in points.
static const CGFloat kFirstRowRise = 12;

/// The flipped ground of everything that scrolls.
@interface LWSettingsGround : NSView
@end

@implementation LWSettingsGround
- (BOOL)isFlipped { return YES; }
@end

@implementation LWSettingsPage {
    NSScrollView *_scroller;
    LWSettingsGround *_ground;
    NSTextField *_headline;
    LWShelfHeading *_heading;
}

- (instancetype)initWithTitle:(NSString *)title {
    if (!(self = [super initWithFrame:NSZeroRect])) return nil;

    _rows = @[];
    _ground = LWSettingsGround.new;
    _headline = [NSTextField labelWithAttributedString:[[NSAttributedString alloc] initWithString:title attributes:@{
        NSFontAttributeName: [NSFont systemFontOfSize:44 weight:kHeadingWeight],
        NSKernAttributeName: @(-1.5),
        NSForegroundColorAttributeName: NSColor.shelfTextColor
    }]];
    _headline.lineBreakMode = NSLineBreakByTruncatingTail;
    _headline.accessibilityElement = NO;
    [_headline sizeToFit];
    [_ground addSubview:_headline];
    _heading = [[LWShelfHeading alloc] initWithText:title];
    [_ground addSubview:_heading];

    _scroller = NSScrollView.new;
    _scroller.drawsBackground = NO;
    _scroller.hasVerticalScroller = YES;
    _scroller.scrollerStyle = NSScrollerStyleOverlay;
    _scroller.automaticallyAdjustsContentInsets = NO;
    _scroller.documentView = _ground;
    _scroller.accessibilityLabel = title;
    [self addSubview:_scroller];

    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(didBecomeActive)
                                               name:NSApplicationDidBecomeActiveNotification object:nil];
    return self;
}

- (void)dealloc { [NSNotificationCenter.defaultCenter removeObserver:self]; }

- (void)didBecomeActive {
    for (LWSettingsRow *row in self.rows) if (row.update) row.update();
    if (self.refresh) self.refresh();
}

- (BOOL)isFlipped { return YES; }
- (NSView *)heading { return _heading; }

- (void)setRows:(NSArray<LWSettingsRow *> *)rows {
    let focus = [self.window.firstResponder isKindOfClass:NSView.class] ? (NSView *)self.window.firstResponder : nil;
    for (NSView *row in _rows) {
        if ([rows containsObject:(LWSettingsRow *)row]) continue;
        if ([focus isDescendantOf:row]) [self.window makeFirstResponder:self.heading];
        [row removeFromSuperview];
    }
    _rows = [rows copy];
    NSView *above = _heading;
    for (LWSettingsRow *row in rows) {
        row.hasLine = row != rows.lastObject;
        // Adding a view a second time would take the focus away from it.
        if (row.superview != _ground) [_ground addSubview:row positioned:NSWindowAbove relativeTo:above];
        above = row;
    }
    [self arrange];
}

- (void)setFrameSize:(NSSize)size {
    [super setFrameSize:size];
    _scroller.frame = self.bounds;
    [self arrange];
}

- (void)arrange {
    let width = NSWidth(self.bounds);
    if (width <= 2 * LWSpineSheetMargin) return;

    let room = width - 2 * LWSpineSheetMargin;
    let height = NSHeight(_headline.frame);
    // The label keeps 2 points beside its text, and its line is taller than the 45 of the design.
    _headline.frame = NSMakeRect(LWSpineSheetMargin - 2, LWSpineSheetMargin - (height - 45) / 2, room + 4, height);
    _heading.frame = _headline.frame;
    var y = LWSpineSheetTop - kFirstRowRise;
    for (LWSettingsRow *row in self.rows) {
        let need = [row heightForWidth:room];
        row.frame = NSMakeRect(LWSpineSheetMargin, y, room, need);
        y += need;
    }
    _ground.frame = NSMakeRect(0, 0, width, MAX(y + LWSpineSheetMargin, NSHeight(self.bounds)));
}

@end
