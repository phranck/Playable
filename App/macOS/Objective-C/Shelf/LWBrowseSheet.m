//
//  LWBrowseSheet.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWBrowseSheet.h"
#import "LWChoiceControl.h"
#import "LWPodcastGrid.h"
#import "LWPodcastRow.h"
#import "LWShelfWords.h"
#import "Macros.h"

static const CGFloat kOrderTop = 88, kListTop = 128;

@implementation LWBrowseSheet {
    LWChoiceControl *_choice;
    LWPodcastGrid *_list;
    /// What was sorted last. Whoever is new since then follows at the end.
    NSArray<NSString *> *_sorted;
    /// Whether a list of a server that answered was shown. From then on only the listener moves the rows.
    BOOL _isSettled;
}

- (instancetype)initWithShelf:(LWShelfView *)shelf source:(id<LWShelfSource>)source order:(LWShelfOrder)order {
    if (!(self = [super initWithShelf:shelf source:source])) return nil;

    _order = order;
    self.title = [LWShelfWords nameOfPage:LWShelfPageBrowse];
    _choice = [[LWChoiceControl alloc] initWithName:NSLocalizedString(@"Sort By", @"Toolbar label and menu title, the order of the podcasts") options:@[
        NSLocalizedString(@"Last active", @"Order of the podcasts"), NSLocalizedString(@"By name", @"Order of the podcasts"),
        NSLocalizedString(@"Most followed", @"Order of the podcasts")
    ]];
    _choice.chosenIndex = order;
    _choice.underlined = YES;
    [self addSubview:_choice];

    @weakify(self);
    let side = LWSpineSheetMargin - LWPodcastRowReach;
    _list = [[LWPodcastGrid alloc] initWithColumns:1 cellSize:NSMakeSize(0, LWPodcastRowHeight) gap:0
                                            insets:NSEdgeInsetsMake(0, side, LWSpineSheetMargin - 10, side) cell:^LWPodcastCell *{
        @strongify(self);
        let row = [[LWPodcastRow alloc] initWithWidth:400 source:self.source compact:NO];
        row.open = ^(NSString *identifier) { @strongify(self); [self openBook:identifier]; };
        @weakify(row);
        row.hotspot.returnAction = ^{
            @strongify(self, row);
            let podcast = row.podcast;
            if (podcast.isSubscribed) [self openBook:podcast.identifier];
            else if (podcast) [self.source toggleSubscription:podcast.identifier];
        };
        return row;
    }];
    _choice.choose = ^(NSInteger index) {
        @strongify(self);
        self->_order = index;
        self->_choice.chosenIndex = index;
        self->_sorted = nil;
        [self refresh];
        [self->_list.contentView scrollToPoint:NSZeroPoint];
        [self->_list reflectScrolledClipView:self->_list.contentView];
        if (self.didOrder) self.didOrder(index);
    };
    [self addSubview:_list];
    [self refresh];
    return self;
}

- (void)refresh {
    let podcasts = self.source.podcasts;
    let isReady = self.source.supply == LWShelfSupplyReady;
    if (!_sorted.count || (isReady && !_isSettled)) _list.podcasts = [LWShelfLists podcasts:podcasts orderedBy:self.order];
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
        _list.podcasts = list;
    }
    _isSettled |= isReady && podcasts.count;
    _sorted = [_list.podcasts valueForKey:@"identifier"];
    _choice.hidden = _list.hidden = !podcasts.count;
    [self place];
}

- (void)place {
    let size = self.bounds.size;
    if (size.width <= 0) return;

    let room = size.width - 2 * LWSpineSheetMargin;
    let hasList = !_list.isHidden;
    _choice.frame = NSMakeRect(LWSpineSheetMargin - LWChoiceReach, kOrderTop, room + 2 * LWChoiceReach, [_choice heightForWidth:room + 2 * LWChoiceReach]);
    var top = hasList ? MAX(kListTop, NSMaxY(_choice.frame) + 6) : LWSpineSheetTop;
    let text = [self supplyTextWhenUnreachable:NSLocalizedString(@"Playable cannot reach its server right now.", @"Sheet without the server")];
    // A list that is there needs no word about loading.
    let isWorthIt = !hasList || self.source.supply != LWShelfSupplyLoading;
    let bottom = [self showNotice:isWorthIt ? text : nil top:top + (hasList ? 8 : 0) in:self];
    if (text && isWorthIt) top = bottom + 10;
    _list.frame = NSMakeRect(0, top, size.width, MAX(0, size.height - top));
}

@end
