//
//  LWShelfSheetView.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWShelfSheetView.h"
#import "LWContentUnavailableView.h"
#import "LWEpisodeRow.h"
#import "LWPillButton.h"
#import "LWPodcastCell.h"
#import "LWShelfHeading.h"
#import "LWShelfLettering.h"
#import "LWShelfWindow.h"
#import "Macros.h"
#import "NSColor+Shelf.h"
#import "NSTextField+Shelf.h"
#import "NSView+ShelfOrder.h"

const CGFloat LWShelfSectionHead = 28, LWShelfSectionGap = 26;

/// Answers that come faster than this are not announced, in seconds.
static const NSTimeInterval kPatience = 0.4;

/// How far the button for another try moves up into the empty edge below the words of an empty page, in points.
static const CGFloat kEmptyPageFoot = 20;

LWShelfSheetView *LWShelfSheetOf(NSView *view) {
    while (view && ![view isKindOfClass:LWShelfSheetView.class]) view = view.superview;
    return (LWShelfSheetView *)view;
}

/// What takes the keyboard focus for a podcast or an episode in the sheet, or `nil` for any other view.
static LWShelfHotspot *FocusOf(NSView *cell) {
    if ([cell isKindOfClass:LWEpisodeRow.class]) return (LWEpisodeRow *)cell;
    return [cell isKindOfClass:LWPodcastCell.class] ? ((LWPodcastCell *)cell).hotspot : nil;
}

@implementation LWShelfSheetView {
    NSTextField *_headline, *_notice;
    LWShelfHeading *_heading;
    LWPillButton *_retry;
    LWContentUnavailableView *_emptyPage;
    NSArray<NSString *> *_emptyWords;
    BOOL _isLate;
    /// The podcast whose cell the book came out of, or `nil` where it came out of a text.
    NSString *_openedID;
}

- (instancetype)initWithShelf:(LWShelfView *)shelf source:(id<LWShelfSource>)source {
    if (!(self = [super initWithFrame:NSZeroRect])) return nil;

    _shelf = shelf;
    _source = source;
    _title = @"";
    _heading = [[LWShelfHeading alloc] initWithText:@""];
    [self addSubview:_heading];

    let center = NSNotificationCenter.defaultCenter;
    [center addObserver:self selector:@selector(refresh) name:LWShelfSourceDidChangeNotification object:source];
    for (NSNotificationName name in @[NSApplicationDidBecomeActiveNotification, NSApplicationDidResignActiveNotification]) {
        [center addObserver:self selector:@selector(refresh) name:name object:nil];
    }
    @weakify(self);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kPatience * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        @strongify(self);
        if (!self) return;
        self->_isLate = YES;
        if (self.source.supply == LWShelfSupplyLoading) [self refresh];
    });
    return self;
}

- (BOOL)isFlipped { return YES; }

- (NSView *)heading { return _heading; }
- (NSArray *)accessibilityChildren { return self.shelfElementsInOrder; }

- (void)setTitle:(NSString *)title {
    if ([title isEqualToString:_title]) return;

    _title = [title copy];
    [_headline removeFromSuperview];
    _headline = [NSTextField shelfHeadlineWithText:title];
    [self addSubview:_headline positioned:NSWindowBelow relativeTo:_heading];
    // The heading already says it.
    _headline.cell.accessibilityElement = NO;
    _heading.accessibilityLabel = title;
    _heading.frame = _headline.frame;
}

- (BOOL)prefersNoMotion { return self.shelf ? self.shelf.prefersNoMotion : YES; }

- (BOOL)isWatched { return [self.window isKindOfClass:LWShelfWindow.class] && ((LWShelfWindow *)self.window).isWatched; }

- (BOOL)isAwake { return !self.prefersNoMotion && self.isWatched; }

- (void)viewDidMoveToWindow {
    [super viewDidMoveToWindow];
    let center = NSNotificationCenter.defaultCenter;
    [center removeObserver:self name:NSWindowDidChangeOcclusionStateNotification object:nil];
    if (!self.window) {
        // No cell hears of the pointer leaving it any more.
        for (NSView *cell in self.cells) [FocusOf(cell) pointerIsOver:NO down:NO];
        return;
    }

    [center addObserver:self selector:@selector(refresh) name:NSWindowDidChangeOcclusionStateNotification object:self.window];
    [self refresh];
}

- (void)setFrameSize:(NSSize)size {
    [super setFrameSize:size];
    [self place];
}

- (void)refresh { [self place]; }
- (void)place {}

- (void)openBook:(NSString *)identifier {
    _openedID = [self.window.firstResponder isKindOfClass:NSText.class] ? nil : [identifier copy];
    [self.shelf openBookFromPage:identifier];
}

- (void)forgetOpenedBook { _openedID = nil; }

- (NSView *)placeOfReturn {
    for (LWPodcastCell *cell in self.cells) {
        if ([cell isKindOfClass:LWPodcastCell.class] && [cell.podcast.identifier isEqualToString:_openedID]) return cell.hotspot;
    }
    return nil;
}

// MARK: - What is missing

- (BOOL)isCutOff { return self.source.supply == LWShelfSupplyOffline || self.source.supply == LWShelfSupplyUnreachable; }

- (NSString *)supplyTextWhenUnreachable:(NSString *)unreachable {
    switch (self.source.supply) {
        case LWShelfSupplyLoading:     return _isLate ? NSLocalizedString(@"One moment.", @"Sheet whilst podcasts load") : nil;
        case LWShelfSupplyReady:       return nil;
        case LWShelfSupplyOffline:     return NSLocalizedString(@"You are offline.", @"Sheet without a connection");
        case LWShelfSupplyUnreachable: return unreachable;
    }
    return nil;
}

- (NSArray<NSString *> *)wordsWhenCutOff {
    if (self.source.supply == LWShelfSupplyOffline) {
        return @[@"wifi.slash", NSLocalizedString(@"You are offline", @"Empty page without a connection"),
                 NSLocalizedString(@"Your podcasts appear here as soon as there is a connection.", @"Empty page without a connection, explanation")];
    }
    if (self.source.supply == LWShelfSupplyUnreachable) {
        return @[@"wifi.exclamationmark", NSLocalizedString(@"Playable cannot reach its server", @"Empty page without the server"),
                 NSLocalizedString(@"Your podcasts appear here as soon as it answers.", @"Empty page without the server, explanation")];
    }
    return nil;
}

- (LWPillButton *)retry {
    if (_retry) return _retry;
    _retry = [[LWPillButton alloc] initWithTitle:NSLocalizedString(@"Try again", @"Button in a sheet after a failure") height:LWPillHeight];
    @weakify(self);
    _retry.action = ^{ @strongify(self); [self.source reload]; };
    return _retry;
}

- (void)showEmptyPage:(NSArray<NSString *> *)words in:(NSRect)area {
    if (![words isEqualToArray:_emptyWords]) {
        [_emptyPage removeFromSuperview];
        _emptyPage = nil;
        _emptyWords = words;
        if (words) {
            _emptyPage = [LWContentUnavailableView viewWithSymbolNamed:words[0] title:words[1] message:words[2]
                                                              titleFont:[NSFont systemFontOfSize:17 weight:LWShelfStrongWeight]
                                                            messageFont:[NSFont systemFontOfSize:13]];
            _emptyPage.translatesAutoresizingMaskIntoConstraints = YES;
            [self addSubview:_emptyPage];
            LWShelfAnnounce([NSString stringWithFormat:@"%@. %@", words[1], words[2]], self);
        }
    }
    if (!words) return;

    [self showNotice:nil top:0 in:self];
    let size = _emptyPage.fittingSize;
    let button = self.isCutOff ? self.retry : nil;
    let pill = button ? button.intrinsicContentSize : NSZeroSize;
    let top = NSMinY(area) + MAX(0, round((NSHeight(area) - size.height - pill.height) / 2));
    _emptyPage.frame = NSMakeRect(round(NSMidX(area) - size.width / 2), top, size.width, size.height);
    if (!button) return;
    if (button.superview != self) [self addSubview:button];
    button.hidden = NO;
    button.frame = NSMakeRect(round(NSMidX(area) - pill.width / 2), NSMaxY(_emptyPage.frame) - kEmptyPageFoot, pill.width, pill.height);
}

- (NSArray<NSView *> *)partsOfEmptyPage {
    if (!_emptyPage) return @[];
    return _retry.superview == self && !_retry.isHidden ? @[_emptyPage, _retry] : @[_emptyPage];
}

- (CGFloat)showNotice:(NSString *)text top:(CGFloat)top in:(NSView *)view {
    if (text && !_notice) _notice = [NSTextField shelfTextWithSize:17 color:NSColor.shelfTextColor];
    if (text) [self retry];
    _notice.hidden = !text;
    _retry.hidden = !text || !self.isCutOff;
    if (!text) return top;

    for (NSView *part in @[_notice, _retry]) if (part.superview != view) [view addSubview:part];
    if (![_notice.stringValue isEqualToString:text]) {
        _notice.stringValue = text;
        LWShelfAnnounce(text, self);
    }
    [_retry setFrameSize:_retry.intrinsicContentSize];
    var bottom = [_notice placeAtLeft:LWSpineSheetMargin top:top width:NSWidth(view.bounds) - 2 * LWSpineSheetMargin];
    if (!_retry.isHidden) {
        [_retry setFrameOrigin:NSMakePoint(LWSpineSheetMargin, bottom + 14)];
        bottom = NSMaxY(_retry.frame);
    }
    return bottom;
}

// MARK: - Keyboard

- (void)keyDown:(NSEvent *)event {
    if (![self moveFocusWithEvent:event]) [super keyDown:event];
}

- (void)gatherCellsIn:(NSView *)view into:(NSMutableArray<NSView *> *)cells {
    for (NSView *child in view.subviews) {
        if (child.isHidden) continue;
        NSView *focus = FocusOf(child);
        if (!focus) [self gatherCellsIn:child into:cells];
        else if (!focus.isHidden) [cells addObject:child];
    }
}

/// Every cell that can be reached.
- (NSArray<NSView *> *)cells {
    let cells = [NSMutableArray<NSView *> new];
    [self gatherCellsIn:self into:cells];
    return cells;
}

/// The nearest cell beside, above or below a view. The nearest row wins, and within it the nearest column.
- (NSView *)cellFrom:(NSView *)start key:(unichar)key {
    let from = [self convertRect:start.bounds fromView:start];
    NSView *best = nil;
    var least = HUGE_VAL;
    for (NSView *cell in self.cells) {
        let to = [self convertRect:cell.bounds fromView:cell];
        let isSideways = key == NSLeftArrowFunctionKey || key == NSRightArrowFunctionKey;
        let sameRow = MIN(NSMaxY(from), NSMaxY(to)) - MAX(NSMinY(from), NSMinY(to)) > 1;
        if (isSideways != sameRow) continue;

        let way = key == NSDownArrowFunctionKey ? NSMinY(to) - NSMaxY(from) : key == NSUpArrowFunctionKey ? NSMinY(from) - NSMaxY(to)
                : key == NSRightArrowFunctionKey ? NSMinX(to) - NSMaxX(from) : NSMinX(from) - NSMaxX(to);
        if (way < -1) continue;

        let distance = way * 1000 + (isSideways ? 0 : fabs(NSMinX(to) - NSMinX(from)));
        if (distance < least) {
            least = distance;
            best = cell;
        }
    }
    return best;
}

- (BOOL)moveFocusWithEvent:(NSEvent *)event {
    let key = event.charactersIgnoringModifiers.length ? [event.charactersIgnoringModifiers characterAtIndex:0] : (unichar)0;
    let isArrow = key == NSUpArrowFunctionKey || key == NSDownArrowFunctionKey || key == NSLeftArrowFunctionKey || key == NSRightArrowFunctionKey;
    if (!isArrow || event.modifierFlags & (NSEventModifierFlagCommand | NSEventModifierFlagOption | NSEventModifierFlagControl)) return NO;

    return [self moveFocusWithArrow:key];
}

- (BOOL)moveFocusWithArrow:(unichar)key {
    let owner = self.window.firstResponder;
    NSView *start = [owner isKindOfClass:NSView.class] && [(NSView *)owner isDescendantOf:self] ? (NSView *)owner : self.heading;
    let scroll = (LWShelfScrollView *)start.enclosingScrollView;
    if ([scroll isKindOfClass:LWShelfScrollView.class]) [scroll completeRows];
    var next = [self cellFrom:start key:key];
    let isVertical = key == NSUpArrowFunctionKey || key == NSDownArrowFunctionKey;
    // A filter may leave several screens without anything to reach.
    while (!next && isVertical && [scroll isKindOfClass:LWShelfScrollView.class] && [scroll turnPageDown:key == NSDownArrowFunctionKey]) next = [self cellFrom:start key:key];
    if (!next) return NO;

    [self.window makeFirstResponder:FocusOf(next)];
    [next scrollRectToVisible:NSInsetRect(next.bounds, 0, -14)];
    return YES;
}

@end
