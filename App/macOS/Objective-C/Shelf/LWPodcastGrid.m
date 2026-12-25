//
//  LWPodcastGrid.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWPodcastGrid.h"
#import "Macros.h"

@implementation LWPodcastGrid {
    NSUInteger _columns;
    NSSize _size;
    CGFloat _gap;
    NSEdgeInsets _insets;
    LWPodcastCell *(^_make)(void);
    /// The cells in use by the index of their podcast, and those that wait for one.
    NSMutableDictionary<NSNumber *, LWPodcastCell *> *_shown;
    NSMutableArray<LWPodcastCell *> *_spare;
}

- (instancetype)initWithColumns:(NSUInteger)columns cellSize:(NSSize)size gap:(CGFloat)gap insets:(NSEdgeInsets)insets cell:(LWPodcastCell *(^)(void))make {
    if (!(self = [super initWithFrame:NSZeroRect])) return nil;

    _columns = columns;
    _size = size;
    _gap = gap;
    _insets = insets;
    _make = [make copy];
    _podcasts = @[];
    _shown = NSMutableDictionary.new;
    _spare = NSMutableArray.new;
    self.contentView.postsBoundsChangedNotifications = YES;
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(fill) name:NSViewBoundsDidChangeNotification object:self.contentView];
    return self;
}

- (void)setPodcasts:(NSArray<LWShelfPodcast *> *)podcasts {
    _podcasts = [podcasts copy];
    let rows = (podcasts.count + _columns - 1) / _columns;
    self.contentHeight = _insets.top + rows * _size.height + _insets.bottom;
    [self matchCells];
}

/// Every podcast keeps its cell, so the keyboard focus and the pointer follow it to its new place.
- (void)matchCells {
    let cells = [NSMutableDictionary<NSString *, LWPodcastCell *> new];
    NSNumber *focused = nil;
    for (NSNumber *index in _shown) {
        cells[_shown[index].podcast.identifier] = _shown[index];
        if ([self hasFocus:_shown[index]]) focused = index;
    }
    let owner = focused ? _shown[focused] : nil;
    [_shown removeAllObjects];
    [self.podcasts enumerateObjectsUsingBlock:^(LWShelfPodcast *podcast, NSUInteger index, BOOL *stop) {
        let cell = cells[podcast.identifier];
        if (!cell) return;

        [cells removeObjectForKey:podcast.identifier];
        self->_shown[@(index)] = cell;
        cell.frame = [self frameOf:index];
        [self show:index in:cell];
        *stop = !cells.count;
    }];
    let isOrphaned = owner && cells[owner.podcast.identifier] == owner;
    // The focus leaves before its cell is hidden, or AppKit would send it somewhere else.
    if (isOrphaned) [self.window makeFirstResponder:nil];
    for (LWPodcastCell *cell in cells.allValues) [self spareCell:cell];
    [self fill];
    if (!isOrphaned || !self.podcasts.count) return;

    // Whoever took its place takes the focus as well.
    let heir = _shown[@(MIN(focused.unsignedIntegerValue, self.podcasts.count - 1))];
    if (heir && !heir.hotspot.isHidden) [self.window makeFirstResponder:heir.hotspot];
}

- (BOOL)hasFocus:(NSView *)cell {
    let owner = self.window.firstResponder;
    return [owner isKindOfClass:NSView.class] && [(NSView *)owner isDescendantOf:cell];
}

- (void)refresh {
    for (NSNumber *index in _shown) [self show:index.unsignedIntegerValue in:_shown[index]];
}

- (void)setFrameSize:(NSSize)size {
    [super setFrameSize:size];
    [_shown enumerateKeysAndObjectsUsingBlock:^(NSNumber *index, LWPodcastCell *cell, BOOL *stop) { cell.frame = [self frameOf:index.unsignedIntegerValue]; }];
    [self fill];
}

- (NSRect)frameOf:(NSUInteger)index {
    let width = _columns > 1 ? _size.width : self.contentSize.width - _insets.left - _insets.right;
    return NSMakeRect(_insets.left + index % _columns * (width + _gap), _insets.top + index / _columns * _size.height, width, _size.height);
}

- (void)show:(NSUInteger)index in:(LWPodcastCell *)cell {
    cell.podcast = self.podcasts[index];
    if (self.prepare) self.prepare(cell);
}

- (void)spareCell:(LWPodcastCell *)cell {
    cell.hidden = YES;
    [_spare addObject:cell];
}

/// Gives every podcast in sight a cell.
- (void)fill {
    let seen = self.contentView.bounds;
    if (NSHeight(seen) <= 0 || !_shown) return;

    let first = MAX(0, floor((NSMinY(seen) - _insets.top) / _size.height) - 1);
    let last = MAX(0, ceil((NSMaxY(seen) - _insets.top) / _size.height) + 1);
    let from = (NSUInteger)first * _columns, to = MIN((NSUInteger)last * _columns, self.podcasts.count);

    // The cell with the keyboard focus keeps its podcast even out of sight.
    for (NSNumber *index in _shown.allKeys) {
        let i = index.unsignedIntegerValue;
        if ((i >= from && i < to) || [self hasFocus:_shown[index]]) continue;
        [self spareCell:_shown[index]];
        [_shown removeObjectForKey:index];
    }
    for (NSUInteger i = from; i < to; i++) {
        if (_shown[@(i)]) continue;

        var cell = _spare.lastObject;
        if (cell) [_spare removeLastObject];
        else {
            cell = _make();
            cell.hidden = YES;
            [self.documentView addSubview:cell];
        }
        _shown[@(i)] = cell;
        cell.frame = [self frameOf:i];
        [self show:i in:cell];
        cell.hidden = NO;
    }
}

@end
