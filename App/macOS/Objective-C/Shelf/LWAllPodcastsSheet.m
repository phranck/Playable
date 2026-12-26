//
//  LWAllPodcastsSheet.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWAllPodcastsSheet.h"
#import "LWAppLanguage.h"
#import "LWChoiceControl.h"
#import "LWPodcastGrid.h"
#import "LWPodcastTile.h"
#import "LWShelfWords.h"
#import "Macros.h"

static const CGFloat kFilterTop = 88, kGridTop = 126;
/// The smallest gap between two covers. Seven of them fill the page where the window is wide enough.
static const CGFloat kColumnGap = 9;
/// Room for the marks that reach over the first covers.
static const CGFloat kTopInset = 8;

@implementation LWAllPodcastsSheet {
    LWChoiceControl *_choice;
    LWPodcastGrid *_grid;
}

- (instancetype)initWithShelf:(LWShelfView *)shelf source:(id<LWShelfSource>)source filter:(LWShelfFilter)filter {
    if (!(self = [super initWithShelf:shelf source:source])) return nil;

    _filter = filter;
    _choice = [[LWChoiceControl alloc] initWithName:NSLocalizedString(@"Show", @"What the filters above the covers do, for VoiceOver") options:@[
        NSLocalizedString(@"All", @"Filter above the covers"), NSLocalizedString(@"Live", @"State of a podcast"), NSLocalizedString(@"In Shelf", @"Button on a front")
    ]];
    _choice.hints = @[
        NSLocalizedString(@"Every podcast you subscribed to", @"Tooltip of a filter"), NSLocalizedString(@"Only podcasts that are live now", @"Tooltip of a filter"),
        NSLocalizedString(@"Only podcasts that stand in your shelf", @"Tooltip of a filter")
    ];
    _choice.chosenIndex = filter;
    _choice.underlined = YES;
    [self addSubview:_choice];

    @weakify(self);
    _grid = [[LWPodcastGrid alloc] initWithLeastCellSize:NSMakeSize(LWPodcastTileWidth, LWPodcastTileHeight) gap:kColumnGap
                                                  insets:NSEdgeInsetsMake(kTopInset, LWSpineSheetMargin, LWSpineSheetMargin - 10, LWSpineSheetMargin) cell:^LWPodcastCell *{
        @strongify(self);
        let tile = [[LWPodcastTile alloc] initWithSource:self.source];
        tile.open = ^(NSString *identifier) { @strongify(self); [self openBook:identifier]; };
        return tile;
    }];
    _grid.prepare = ^(LWPodcastTile *tile) { @strongify(self); tile.faded = ![LWShelfLists filter:self.filter keeps:tile.podcast]; };
    _choice.choose = ^(NSInteger index) {
        @strongify(self);
        self->_filter = index;
        self->_choice.chosenIndex = index;
        [self->_grid refresh];
        if (self.didFilter) self.didFilter(index);
    };
    [self addSubview:_grid];
    [self refresh];
    return self;
}

- (void)refresh {
    let podcasts = [LWShelfLists subscriptionsAmong:self.source.podcasts];
    let count = [LWAppLanguage textOfNumber:@(podcasts.count) style:NSNumberFormatterDecimalStyle];
    self.title = podcasts.count == 0 ? [LWShelfWords nameOfPage:LWShelfPageAllPodcasts]
               : podcasts.count == 1 ? NSLocalizedString(@"1 Podcast", @"Title above the covers")
                                     : [NSString stringWithFormat:NSLocalizedString(@"%@ Podcasts", @"Title above the covers"), count];
    _grid.podcasts = podcasts;
    _choice.hidden = _grid.hidden = !podcasts.count;
    [self place];
}

- (void)place {
    let size = self.bounds.size;
    if (size.width <= 0) return;

    let room = size.width - 2 * LWSpineSheetMargin;
    _choice.frame = NSMakeRect(LWSpineSheetMargin - LWChoiceReach, kFilterTop, room + 2 * LWChoiceReach, [_choice heightForWidth:room + 2 * LWChoiceReach]);
    _grid.frame = NSMakeRect(0, kGridTop, size.width, size.height - kGridTop);

    let isEmpty = !_grid.podcasts.count;
    NSArray<NSString *> *words = isEmpty ? self.wordsWhenCutOff : nil;
    if (isEmpty && self.source.supply == LWShelfSupplyReady) {
        words = @[@"hand.thumbsup.slash", NSLocalizedString(@"No subscriptions yet", @"All podcasts without any"),
                  NSLocalizedString(@"Podcasts you subscribe to appear here, live or not.", @"All podcasts without any, explanation")];
    }
    [self showEmptyPage:words in:NSMakeRect(0, LWSpineSheetTop, size.width, size.height - LWSpineSheetTop)];
    // Only the first moments are left for a sentence.
    if (!words) [self showNotice:isEmpty ? [self supplyTextWhenUnreachable:@""] : nil top:LWSpineSheetTop in:self];
}

@end
