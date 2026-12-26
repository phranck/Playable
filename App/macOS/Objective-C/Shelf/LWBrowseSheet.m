//
//  LWBrowseSheet.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWBrowseSheet.h"
#import "LWChoiceControl.h"
#import "LWPodcastGrid.h"
#import "LWPodcastRow.h"
#import "LWPodcastTile.h"
#import "LWShelfMotion.h"
#import "LWShelfWords.h"
#import "Macros.h"

static const CGFloat kOrderTop = 88, kListTop = 128;
/// The smallest gap between two covers of the grid.
static const CGFloat kCoverGap = 20;

/// A sign of the switch.
static NSImage *LWViewSign(NSString *name) {
    let size = [NSImageSymbolConfiguration configurationWithPointSize:15 weight:NSFontWeightMedium];
    return [[NSImage imageWithSystemSymbolName:name accessibilityDescription:nil] imageWithSymbolConfiguration:size];
}

@implementation LWBrowseSheet {
    LWChoiceControl *_choice, *_switch;
    /// Only one of them is seen and has podcasts that are up to date.
    LWPodcastGrid *_list, *_grid;
    /// What was sorted last. Whoever is new since then follows at the end.
    NSArray<NSString *> *_sorted;
    /// Whether a list of a server that answered was shown. From then on only the listener moves the rows.
    BOOL _isSettled;
}

- (instancetype)initWithShelf:(LWShelfView *)shelf source:(id<LWShelfSource>)source order:(LWShelfOrder)order grid:(BOOL)showsGrid {
    if (!(self = [super initWithShelf:shelf source:source])) return nil;

    _order = order;
    _showsGrid = showsGrid;
    self.title = [LWShelfWords nameOfPage:LWShelfPageBrowse];
    _choice = [[LWChoiceControl alloc] initWithName:NSLocalizedString(@"Sort By", @"Toolbar label and menu title, the order of the podcasts") options:@[
        NSLocalizedString(@"Last active", @"Order of the podcasts"), NSLocalizedString(@"By name", @"Order of the podcasts"),
        NSLocalizedString(@"Most followed", @"Order of the podcasts")
    ]];
    _choice.hints = @[
        NSLocalizedString(@"Whoever was live last comes first", @"Tooltip of an order"), NSLocalizedString(@"From A to Z", @"Tooltip of an order"),
        NSLocalizedString(@"Whoever has the most subscribers comes first", @"Tooltip of an order")
    ];
    _choice.chosenIndex = order;
    _choice.underlined = YES;
    [self addSubview:_choice];
    _switch = [[LWChoiceControl alloc] initWithName:NSLocalizedString(@"View", @"The View menu")
                                            options:@[NSLocalizedString(@"List", @"View of the podcasts"), NSLocalizedString(@"Grid", @"View of the podcasts")]];
    _switch.icons = @[LWViewSign(@"list.bullet"), LWViewSign(@"square.grid.2x2")];
    _switch.underlined = YES;
    _switch.chosenIndex = showsGrid;
    [self addSubview:_switch];

    @weakify(self);
    let side = LWSpineSheetMargin - LWPodcastRowReach;
    _list = [[LWPodcastGrid alloc] initWithColumns:1 cellSize:NSMakeSize(0, LWPodcastRowHeight) gap:0
                                            insets:NSEdgeInsetsMake(0, side, LWSpineSheetMargin - 10, side) cell:^LWPodcastCell *{
        @strongify(self);
        return [self prepareCell:[[LWPodcastRow alloc] initWithWidth:400 source:self.source compact:NO]];
    }];
    let edge = LWSpineSheetMargin - LWPodcastTileReach;
    _grid = [[LWPodcastGrid alloc] initWithLeastCellSize:LWPodcastTileLeastSize gap:kCoverGap - 2 * LWPodcastTileReach
                                                  insets:NSEdgeInsetsMake(0, edge, LWSpineSheetMargin - 10, edge) cell:^LWPodcastCell *{
        @strongify(self);
        return [self prepareCell:[[LWPodcastTile alloc] initWithButtonAndSource:self.source]];
    }];
    _choice.choose = ^(NSInteger index) {
        @strongify(self);
        self->_order = index;
        self->_choice.chosenIndex = index;
        self->_sorted = nil;
        [self refresh];
        [self.seen scrollToIndex:0];
        if (self.didOrder) self.didOrder(index);
    };
    _switch.choose = ^(NSInteger index) { @strongify(self); [self showGrid:index == 1]; };
    [self addSubview:_list];
    [self addSubview:_grid];
    (showsGrid ? _list : _grid).hidden = YES;
    [self refresh];
    return self;
}

/// The list or the grid, whichever is seen.
- (LWPodcastGrid *)seen { return self.showsGrid ? _grid : _list; }

/// A press opens the book, and return subscribes first.
- (LWPodcastCell *)prepareCell:(LWPodcastCell *)cell {
    @weakify(self, cell);
    cell.open = ^(NSString *identifier) { @strongify(self); [self openBook:identifier]; };
    cell.hotspot.returnAction = ^{
        @strongify(self, cell);
        let podcast = cell.podcast;
        if (podcast.isSubscribed) [self openBook:podcast.identifier];
        else if (podcast) [self.source toggleSubscription:podcast.identifier];
    };
    return cell;
}

/// Goes from the list to the grid or back. The podcast at the top and the one with the keyboard focus stay the same, and the latter is seen.
- (void)showGrid:(BOOL)showsGrid {
    if (showsGrid == self.showsGrid) return;

    let last = self.seen;
    NSString *first = _sorted.count ? _sorted[last.topIndex] : nil;
    LWPodcastCell *owner = last.focusedCell;
    let isOnButton = owner.subscribe && self.window.firstResponder == owner.subscribe;

    // Both views fade into each other as finished pictures, so nothing is painted on the way.
    LWShelfDissolve(self.layer, LWShelfFadeTime);
    _showsGrid = showsGrid;
    _switch.chosenIndex = showsGrid;
    [self refresh];
    let next = self.seen;
    let focused = owner ? [_sorted indexOfObject:owner.podcast.identifier] : NSNotFound;
    if (focused != NSNotFound) {
        LWPodcastCell *heir = [next cellAtIndex:focused];
        [self.window makeFirstResponder:isOnButton ? heir.subscribe : heir.hotspot];
    }
    let place = first ? [_sorted indexOfObject:first] : NSNotFound;
    let top = place == NSNotFound ? 0 : place;
    [next scrollToIndex:top showing:focused == NSNotFound ? top : focused];
    last.hidden = YES;
    if (self.didSwitch) self.didSwitch(showsGrid);
}

- (void)refresh {
    let podcasts = self.source.podcasts;
    let seen = self.seen;
    let isReady = self.source.supply == LWShelfSupplyReady;
    if (!_sorted.count || (isReady && !_isSettled)) seen.podcasts = [LWShelfLists podcasts:podcasts orderedBy:self.order];
    else {
        let known = [NSMutableDictionary<NSString *, LWShelfPodcast *> dictionaryWithCapacity:podcasts.count];
        for (LWShelfPodcast *podcast in podcasts) known[podcast.identifier] = podcast;
        let list = [NSMutableArray<LWShelfPodcast *> arrayWithCapacity:podcasts.count];
        for (NSString *identifier in _sorted) {
            let podcast = known[identifier];
            if (!podcast) continue;
            [list addObject:podcast];
            [known removeObjectForKey:identifier];
        }
        [list addObjectsFromArray:[LWShelfLists podcasts:known.allValues orderedBy:self.order]];
        seen.podcasts = list;
    }
    _isSettled |= isReady && podcasts.count;
    _sorted = [seen.podcasts valueForKey:@"identifier"];
    _choice.hidden = _switch.hidden = seen.hidden = !podcasts.count;
    [self place];
}

- (void)place {
    let size = self.bounds.size;
    if (size.width <= 0) return;

    let room = size.width - 2 * LWSpineSheetMargin;
    let hasList = !self.seen.isHidden;
    let sign = _switch.intrinsicContentSize;
    let words = room + 2 * LWChoiceReach - sign.width;
    _choice.frame = NSMakeRect(LWSpineSheetMargin - LWChoiceReach, kOrderTop, words, [_choice heightForWidth:words]);
    _switch.frame = NSMakeRect(NSMaxX(_choice.frame), kOrderTop, sign.width, sign.height);
    var top = hasList ? MAX(kListTop, NSMaxY(_choice.frame) + 6) : LWSpineSheetTop;
    NSArray<NSString *> *missing = hasList ? nil : self.wordsWhenCutOff;
    [self showEmptyPage:missing in:NSMakeRect(0, top, size.width, size.height - top)];
    if (missing) return;
    let text = [self supplyTextWhenUnreachable:NSLocalizedString(@"Playable cannot reach its server right now.", @"Sheet without the server")];
    // A list that is there needs no word about loading.
    let isWorthIt = !hasList || self.source.supply != LWShelfSupplyLoading;
    let bottom = [self showNotice:isWorthIt ? text : nil top:top + (hasList ? 8 : 0) in:self];
    if (text && isWorthIt) top = bottom + 10;
    self.seen.frame = NSMakeRect(0, top, size.width, MAX(0, size.height - top));
}

@end
