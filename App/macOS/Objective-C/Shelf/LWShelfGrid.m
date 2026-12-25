//
//  LWShelfGrid.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWShelfGrid.h"
#import "Macros.h"

@implementation LWShelfGrid {
    NSUInteger _columns;
    NSSize _size;
    CGFloat _gap;
    NSEdgeInsets _insets;
    NSView *(^_make)(void);
    /// The cells in use by the index of what they show, and those that wait for something.
    NSMutableDictionary<NSNumber *, NSView *> *_shown;
    NSMutableArray<NSView *> *_spare;
    /// The key of what each cell shows.
    NSMapTable<NSView *, id> *_keys;
}

- (instancetype)initWithColumns:(NSUInteger)columns cellSize:(NSSize)size gap:(CGFloat)gap insets:(NSEdgeInsets)insets cell:(NSView *(^)(void))make {
    if (!(self = [super initWithFrame:NSZeroRect])) return nil;

    _columns = columns;
    _size = size;
    _gap = gap;
    _insets = insets;
    _make = [make copy];
    _items = @[];
    _shown = NSMutableDictionary.new;
    _spare = NSMutableArray.new;
    _keys = NSMapTable.strongToStrongObjectsMapTable;
    self.contentView.postsBoundsChangedNotifications = YES;
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(fill) name:NSViewBoundsDidChangeNotification object:self.contentView];
    return self;
}

- (void)setItems:(NSArray *)items {
    _items = [items copy];
    let rows = (items.count + _columns - 1) / _columns;
    self.contentHeight = _insets.top + rows * _size.height + _insets.bottom;
    [self matchCells];
}

/// Everything keeps its cell, so the keyboard focus and the pointer follow it to its new place.
- (void)matchCells {
    let cells = [NSMutableDictionary<id, NSView *> new];
    NSNumber *focused = nil;
    for (NSNumber *index in _shown) {
        cells[[_keys objectForKey:_shown[index]]] = _shown[index];
        if ([self hasFocus:_shown[index]]) focused = index;
    }
    let owner = focused ? _shown[focused] : nil;
    [_shown removeAllObjects];
    if (cells.count) [self.items enumerateObjectsUsingBlock:^(id item, NSUInteger index, BOOL *stop) {
        let key = [self keyOfItem:item];
        let cell = cells[key];
        if (!cell) return;

        [cells removeObjectForKey:key];
        self->_shown[@(index)] = cell;
        cell.frame = [self frameOf:index];
        [self show:index in:cell];
        *stop = !cells.count;
    }];
    let isOrphaned = owner && [cells.allValues containsObject:owner];
    // The focus leaves before its cell is hidden, or AppKit would send it somewhere else.
    if (isOrphaned) [self.window makeFirstResponder:nil];
    for (NSView *cell in cells.allValues) [self spareCell:cell];
    [self fill];
    if (!isOrphaned || !self.items.count) return;

    // Whoever took its place takes the focus as well.
    let heir = _shown[@(MIN(focused.unsignedIntegerValue, self.items.count - 1))];
    let target = heir ? [self focusTargetOf:heir] : nil;
    if (target && !target.isHidden) [self.window makeFirstResponder:target];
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
    [_shown enumerateKeysAndObjectsUsingBlock:^(NSNumber *index, NSView *cell, BOOL *stop) { cell.frame = [self frameOf:index.unsignedIntegerValue]; }];
    [self fill];
}

- (NSRect)frameOf:(NSUInteger)index {
    let width = _columns > 1 ? _size.width : self.contentSize.width - _insets.left - _insets.right;
    return NSMakeRect(_insets.left + index % _columns * (width + _gap), _insets.top + index / _columns * _size.height, width, _size.height);
}

- (void)show:(NSUInteger)index in:(NSView *)cell {
    [_keys setObject:[self keyOfItem:self.items[index]] forKey:cell];
    [self showItem:self.items[index] in:cell];
}

- (void)spareCell:(NSView *)cell {
    cell.hidden = YES;
    [_spare addObject:cell];
}

/// Gives everything in sight a cell.
- (void)fill {
    let seen = self.contentView.bounds;
    if (NSHeight(seen) <= 0 || !_shown) return;

    let first = MAX(0, floor((NSMinY(seen) - _insets.top) / _size.height) - 1);
    let last = MAX(0, ceil((NSMaxY(seen) - _insets.top) / _size.height) + 1);
    let from = (NSUInteger)first * _columns, to = MIN((NSUInteger)last * _columns, self.items.count);

    // The cell with the keyboard focus keeps what it shows even out of sight.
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

- (NSView *)cellAt:(NSUInteger)index { return _shown[@(index)]; }

- (NSUInteger)topIndex {
    if (!self.items.count) return NSNotFound;
    let row = MAX(0, floor((NSMinY(self.contentView.bounds) - _insets.top) / _size.height));
    return MIN((NSUInteger)row * _columns, self.items.count - 1);
}

- (void)showFrom:(CGFloat)top {
    let last = NSHeight(self.documentView.frame) - NSHeight(self.contentView.bounds);
    [self.contentView scrollToPoint:NSMakePoint(0, MAX(0, MIN(last, top)))];
    [self reflectScrolledClipView:self.contentView];
}

// MARK: - For a subclass

- (id<NSCopying>)keyOfItem:(id)item { return item; }
- (void)showItem:(id)item in:(NSView *)cell {}
- (NSView *)focusTargetOf:(NSView *)cell { return cell; }

@end
