//
//  LWSearchSheet.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWSearchSheet.h"
#import "LWPillButton.h"
#import "LWPodcastRow.h"
#import "LWPodcastTile.h"
#import "LWShelfSearch.h"
#import "LWShelfWords.h"
#import "Macros.h"
#import "NSColor+Shelf.h"
#import "NSTextField+Shelf.h"

/// How many covers, people and rows are shown before somebody asks for more, and how many follow each time.
static const NSUInteger kTiles = 6, kPeople = 4, kRows = 3, kMoreTiles = 42, kMoreRows = 20;
static const CGFloat kPersonGap = 8;
/// Room above the covers for their marks, which the scroll view would cut off.
static const CGFloat kFirstTop = 4;
/// The symbol the system's own search field clears itself with, and the area it can be clicked in, which is larger.
static NSString *const kClearSymbolName = @"xmark.circle.fill";
static const CGFloat kClearHitSize = 24, kClearGap = 8;

/// Shows its text like a title and puts the caret behind it.
@interface LWSearchField : NSTextField
@end

@implementation LWSearchField

- (BOOL)becomeFirstResponder {
    let isOwner = [super becomeFirstResponder];
    let editor = (NSTextView *)self.currentEditor;
    editor.selectedRange = NSMakeRange(editor.string.length, 0);
    if ([editor isKindOfClass:NSTextView.class]) editor.insertionPointColor = NSColor.shelfFocusColor;
    return isOwner;
}

@end

@interface LWSearchSheet () <NSTextFieldDelegate>
@end

@implementation LWSearchSheet {
    LWShelfScrollView *_scroll;
    NSButton *_clear;
    NSTextField *_hint, *_yoursTitle, *_peopleTitle, *_othersTitle;
    LWPillButton *_moreYours, *_moreOthers;
    NSMutableArray<LWPodcastTile *> *_tiles;
    NSMutableArray<LWPodcastRow *> *_rows;
    NSArray<LWPillButton *> *_people;
    /// What was found last, by ID. A subscription moves nothing between the two.
    NSArray<NSString *> *_yours, *_others;
    NSString *_best, *_text;
    NSUInteger _tileLimit, _rowLimit;
    LWShelfSearch *_search;
    /// What the search was prepared with.
    NSArray<LWShelfPodcast *> *_searched;
}

- (instancetype)initWithShelf:(LWShelfView *)shelf source:(id<LWShelfSource>)source text:(NSString *)text {
    if (!(self = [super initWithShelf:shelf source:source])) return nil;

    let sample = [NSTextField shelfHeadlineWithText:@"M"];
    let look = [sample.attributedStringValue attributesAtIndex:0 effectiveRange:NULL];
    _field = [LWSearchField new];
    _field.bordered = NO;
    _field.drawsBackground = NO;
    _field.focusRingType = NSFocusRingTypeNone;
    _field.font = look[NSFontAttributeName];
    _field.textColor = NSColor.shelfTextColor;
    _field.cell.scrollable = YES;
    _field.cell.wraps = NO;
    _field.frame = sample.frame;
    let pale = [look mutableCopy];
    pale[NSForegroundColorAttributeName] = [NSColor colorWithName:nil dynamicProvider:^NSColor *(NSAppearance *appearance) {
        __block NSColor *color;
        let isStrong = NSWorkspace.sharedWorkspace.accessibilityDisplayShouldIncreaseContrast;
        [appearance performAsCurrentDrawingAppearance:^{ color = [[NSColor.shelfTextColor colorUsingColorSpace:NSColorSpace.sRGBColorSpace] colorWithAlphaComponent:isStrong ? 1 : 0.4]; }];
        return color;
    }];
    _field.placeholderAttributedString = [[NSAttributedString alloc] initWithString:NSLocalizedString(@"Just start typing", @"Empty search") attributes:pale];
    _field.cell.accessibilityLabel = [LWShelfWords nameOfPage:LWShelfPageSearch];
    _field.delegate = self;
    [self addSubview:_field];
    [self addClearButton];

    _scroll = [LWShelfScrollView new];
    [self addSubview:_scroll];
    _tiles = NSMutableArray.new;
    _rows = NSMutableArray.new;
    _people = @[];
    _yours = _others = @[];
    _hint = [NSTextField shelfTextWithSize:17 color:NSColor.shelfSecondaryTextColor];
    [self addSubview:_hint];
    _yoursTitle = [self addTitle:NSLocalizedString(@"Your podcasts", @"Section of the search")];
    _peopleTitle = [self addTitle:NSLocalizedString(@"People", @"Section of the search")];
    _othersTitle = [self addTitle:NSLocalizedString(@"Not subscribed yet", @"Section of the search")];
    @weakify(self);
    _moreYours = [self addMore:^{ @strongify(self); self->_tileLimit += kMoreTiles; }];
    _moreOthers = [self addMore:^{ @strongify(self); self->_rowLimit += kMoreRows; }];

    [self searchFor:text];
    return self;
}

- (void)addClearButton {
    let label = NSLocalizedString(@"Clear search", @"Search field clear button");
    let symbol = [[NSImage imageWithSystemSymbolName:kClearSymbolName accessibilityDescription:label]
                  imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPointSize:17 weight:NSFontWeightRegular]];
    _clear = [NSButton buttonWithImage:symbol target:self action:@selector(clearText:)];
    _clear.bordered = NO;
    _clear.imagePosition = NSImageOnly;
    _clear.imageScaling = NSImageScaleNone;
    _clear.contentTintColor = NSColor.shelfSecondaryTextColor;
    _clear.accessibilityLabel = _clear.toolTip = label;
    // A click leaves the caret in the field.
    _clear.refusesFirstResponder = YES;
    [self addSubview:_clear];
}

- (void)clearText:(id)sender {
    [self searchFor:@""];
    if (!_field.currentEditor) [self focusField];
}

- (NSTextField *)addTitle:(NSString *)text {
    let title = [NSTextField shelfLabelWithSize:17 weight:NSFontWeightSemibold color:NSColor.shelfTextColor];
    title.stringValue = text;
    title.accessibilityRole = @"AXHeading";
    [_scroll.documentView addSubview:title];
    return title;
}

- (LWPillButton *)addMore:(dispatch_block_t)change {
    let pill = [[LWPillButton alloc] initWithTitle:NSLocalizedString(@"Show more", @"Button below the hits of a search") height:LWPillHeight];
    @weakify(self);
    pill.action = ^{
        @strongify(self);
        change();
        [self refresh];
    };
    [_scroll.documentView addSubview:pill];
    return pill;
}

- (NSView *)heading { return _field; }

/// The field takes the place of a heading, and an empty one would be read out.
- (NSArray *)accessibilityChildren {
    let children = [super.accessibilityChildren mutableCopy];
    [children removeObject:super.heading];
    return children;
}

- (void)focusField { [self.window makeFirstResponder:_field]; }

// MARK: - Searching

- (void)searchFor:(NSString *)typed {
    let text = [LWShelfSearch searchableText:typed];
    if (![_field.stringValue isEqualToString:text]) {
        _field.stringValue = text;
        _field.currentEditor.selectedRange = NSMakeRange(text.length, 0);
    }
    _text = [text copy];
    // Whoever types goes on in the field.
    [self forgetOpenedBook];
    _tileLimit = kTiles;
    _rowLimit = kRows;
    [self find];
    [_scroll.contentView scrollToPoint:NSZeroPoint];
    [self refresh];
    if (self.didSearch) self.didSearch(text);
}

- (void)find {
    let podcasts = self.source.podcasts;
    if (podcasts != _searched) {
        _searched = podcasts;
        _search = [[LWShelfSearch alloc] initWithPodcasts:podcasts];
    }
    let hits = [_search podcastsMatching:_text];
    let yours = [NSMutableArray<NSString *> new], others = [NSMutableArray<NSString *> new];
    for (LWShelfPodcast *podcast in hits) [podcast.isSubscribed ? yours : others addObject:podcast.identifier];
    _yours = yours;
    _others = others;
    _best = hits.firstObject.identifier;
    [self findPeopleAmong:hits];
}

/// Whoever makes one of the hits and has a name that begins like the text.
- (void)findPeopleAmong:(NSArray<LWShelfPodcast *> *)hits {
    for (LWPillButton *pill in _people) [pill removeFromSuperview];
    let options = NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch;
    let text = [_text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    let names = [NSMutableOrderedSet<NSString *> new];
    if (text.length) for (LWShelfPodcast *podcast in hits) {
        let name = podcast.creator;
        let place = [name rangeOfString:text options:options];
        let isStart = place.location == 0 || (place.location != NSNotFound && [name characterAtIndex:place.location - 1] == ' ');
        // Somebody whose whole name is typed already needs no button.
        if (isStart && place.length < name.length) [names addObject:name];
        if (names.count == kPeople) break;
    }

    @weakify(self);
    let people = [NSMutableArray<LWPillButton *> new];
    for (NSString *name in names) {
        let pill = [[LWPillButton alloc] initWithTitle:name height:LWPillHeightLarge];
        pill.action = ^{
            @strongify(self);
            [self searchFor:name];
            [self focusField];
        };
        pill.markedRange = [LWShelfSearch rangeOfText:_text inName:name];
        [_scroll.documentView addSubview:pill];
        [people addObject:pill];
    }
    _people = people;
}

- (void)refresh {
    if (!_text) return;

    var known = self.knownHits;
    // The first answer of the server may arrive after somebody typed, and hits may leave and return.
    if (!known.count && self.source.podcasts != _searched) {
        [self find];
        known = self.knownHits;
    }
    let allYours = [self podcastsOf:_yours among:known], allOthers = [self podcastsOf:_others among:known];
    let yours = [allYours subarrayWithRange:NSMakeRange(0, MIN(_tileLimit, allYours.count))];
    let others = [allOthers subarrayWithRange:NSMakeRange(0, MIN(_rowLimit, allOthers.count))];
    if (_best && !known[_best]) _best = (yours.firstObject ?: others.firstObject).identifier;

    @weakify(self);
    void (^open)(NSString *) = ^(NSString *identifier) { @strongify(self); [self openBook:identifier]; };
    while (_tiles.count < yours.count) {
        let tile = [[LWPodcastTile alloc] initWithSource:self.source];
        tile.open = open;
        [_tiles addObject:tile];
        [_scroll.documentView addSubview:tile];
    }
    while (_rows.count < others.count) {
        let row = [[LWPodcastRow alloc] initWithWidth:400 source:self.source compact:YES];
        row.open = open;
        [_rows addObject:row];
        [_scroll.documentView addSubview:row];
    }
    [self fill:_tiles with:yours];
    [self fill:_rows with:others];
    _yoursTitle.hidden = !yours.count;
    _othersTitle.hidden = !others.count;
    _peopleTitle.hidden = !_people.count;
    _moreYours.hidden = allYours.count <= _tileLimit;
    _moreOthers.hidden = allOthers.count <= _rowLimit;
    [self place];
}

/// What was found and is still there, by ID.
- (NSDictionary<NSString *, LWShelfPodcast *> *)knownHits {
    let known = [NSMutableDictionary<NSString *, LWShelfPodcast *> new];
    let wanted = [NSSet setWithArray:[_yours arrayByAddingObjectsFromArray:_others]];
    if (wanted.count) for (LWShelfPodcast *podcast in self.source.podcasts) if ([wanted containsObject:podcast.identifier]) known[podcast.identifier] = podcast;
    return known;
}

- (NSArray<LWShelfPodcast *> *)podcastsOf:(NSArray<NSString *> *)identifiers among:(NSDictionary<NSString *, LWShelfPodcast *> *)known {
    let podcasts = [NSMutableArray<LWShelfPodcast *> new];
    for (NSString *identifier in identifiers) if (known[identifier]) [podcasts addObject:known[identifier]];
    return podcasts;
}

/// Every podcast that has a cell keeps it, and with it the keyboard focus.
- (void)fill:(NSMutableArray<LWPodcastCell *> *)cells with:(NSArray<LWShelfPodcast *> *)podcasts {
    let kept = [NSMutableDictionary<NSString *, LWPodcastCell *> new];
    for (LWPodcastCell *cell in cells) if (cell.podcast) kept[cell.podcast.identifier] = cell;
    [podcasts enumerateObjectsUsingBlock:^(LWShelfPodcast *podcast, NSUInteger index, BOOL *stop) {
        let cell = kept[podcast.identifier];
        if (cell) [cells exchangeObjectAtIndex:index withObjectAtIndex:[cells indexOfObjectIdenticalTo:cell]];
    }];
    [cells enumerateObjectsUsingBlock:^(LWPodcastCell *cell, NSUInteger index, BOOL *stop) {
        cell.hidden = index >= podcasts.count;
        if (cell.isHidden) return;
        cell.searchedText = self->_text;
        cell.podcast = podcasts[index];
    }];
}

// MARK: - Places

- (void)place {
    let size = self.bounds.size;
    if (size.width <= 0) return;

    let left = LWSpineSheetMargin, room = size.width - 2 * left;
    _clear.hidden = !_text.length;
    // The mark ends where the covers end, and the text stops before it.
    let mark = _clear.image.size.width;
    let end = _clear.isHidden ? left + room : left + room - (mark + kClearHitSize) / 2 - kClearGap;
    _clear.frame = NSMakeRect(left + room - (mark + kClearHitSize) / 2, NSMidY(_field.frame) - kClearHitSize / 2, kClearHitSize, kClearHitSize);
    _field.frame = NSMakeRect(NSMinX(_field.frame), NSMinY(_field.frame), end - NSMinX(_field.frame), NSHeight(_field.frame));
    let hasHits = !_yoursTitle.isHidden || !_othersTitle.isHidden;
    let isEmpty = !_text.length;
    _scroll.hidden = !hasHits;
    _hint.hidden = !isEmpty;
    _hint.stringValue = NSLocalizedString(@"Podcasts or people", @"What the search finds");
    [_hint placeAtLeft:left top:93 width:room];
    NSArray<NSString *> *words = isEmpty || hasHits ? nil : self.wordsWhenCutOff;
    if (!isEmpty && !hasHits && self.source.supply == LWShelfSupplyReady) {
        words = @[@"magnifyingglass", NSLocalizedString(@"Nothing found", @"Search without a hit"),
                  NSLocalizedString(@"The search looks for the names of podcasts and of the people who make them.", @"Search without a hit, explanation")];
    }
    [self showEmptyPage:words in:NSMakeRect(0, LWSpineSheetTop, size.width, size.height - LWSpineSheetTop)];
    if (words) return;
    let missing = [self supplyTextWhenUnreachable:NSLocalizedString(@"Playable cannot reach its server right now.", @"Sheet without the server")];
    NSString *notice = missing;
    // Hits need a word only where others may be missing.
    if (isEmpty || (hasHits && !self.isCutOff)) notice = nil;
    let bottom = [self showNotice:notice top:LWSpineSheetTop in:self];
    let top = notice ? bottom + 14 : LWSpineSheetTop;
    _scroll.frame = NSMakeRect(0, top, size.width, MAX(0, size.height - top));

    var y = kFirstTop;
    if (!_yoursTitle.isHidden) {
        [_yoursTitle placeAtLeft:left top:y width:room];
        y += LWShelfSectionHead;
        // Six covers fill the width exactly. A narrower sheet gets fewer of them.
        let columns = MAX(1, (NSUInteger)floor((room + 9) / (LWPodcastTileWidth + 9)));
        let across = MIN(columns, kTiles);
        let gap = across > 1 ? MIN(16, (room - across * LWPodcastTileWidth) / (across - 1)) : 0;
        NSUInteger shown = 0;
        for (LWPodcastTile *tile in _tiles) {
            if (tile.isHidden) break;
            [tile setFrameOrigin:NSMakePoint(left + shown % across * (LWPodcastTileWidth + gap), y + shown / across * LWPodcastTileHeight)];
            shown++;
        }
        y += (shown + across - 1) / across * LWPodcastTileHeight;
        y = [self placeMore:_moreYours top:y] + LWShelfSectionGap - 6;
    }
    if (_people.count) {
        [_peopleTitle placeAtLeft:left top:y width:room];
        y += LWShelfSectionHead - 4;
        var x = left;
        for (LWPillButton *pill in _people) {
            let width = MIN(room, pill.intrinsicContentSize.width);
            if (x > left && x + width > left + room) {
                x = left;
                y += LWPillHeightLarge + kPersonGap;
            }
            pill.frame = NSMakeRect(x, y, width, LWPillHeightLarge);
            x += width + kPersonGap;
        }
        y += LWPillHeightLarge + LWShelfSectionGap;
    }
    if (!_othersTitle.isHidden) {
        [_othersTitle placeAtLeft:left top:y width:room];
        y += LWShelfSectionHead;
        for (LWPodcastRow *row in _rows) {
            if (row.isHidden) break;
            row.frame = NSMakeRect(left - LWPodcastRowReach, y, room + 2 * LWPodcastRowReach, LWPodcastRowHeightCompact);
            y += LWPodcastRowHeightCompact;
        }
        y = [self placeMore:_moreOthers top:y];
    }
    _scroll.contentHeight = y + LWSpineSheetMargin;
}

- (CGFloat)placeMore:(LWPillButton *)pill top:(CGFloat)top {
    if (pill.isHidden) return top;
    [pill setFrameOrigin:NSMakePoint(LWSpineSheetMargin, top + 8)];
    return NSMaxY(pill.frame);
}

// MARK: - Keyboard

/// Above the first hit lies the field.
- (BOOL)moveFocusWithArrow:(unichar)key {
    if ([super moveFocusWithArrow:key]) return YES;
    if (key != NSUpArrowFunctionKey) return NO;

    [self focusField];
    return YES;
}

- (void)controlTextDidChange:(NSNotification *)notification { [self searchFor:_field.stringValue]; }

- (BOOL)control:(NSControl *)control textView:(NSTextView *)textView doCommandBySelector:(SEL)command {
    if (command == @selector(insertNewline:)) {
        if (_best) [self openBook:_best];
        return YES;
    }
    if (command == @selector(cancelOperation:)) {
        [self.shelf goBack];
        return YES;
    }
    if (command == @selector(moveDown:)) return [self moveFocusWithArrow:NSDownArrowFunctionKey];
    return NO;
}

@end
