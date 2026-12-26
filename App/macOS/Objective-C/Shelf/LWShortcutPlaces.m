//
//  LWShortcutPlaces.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWShortcutPlaces.h"
#import "LWBookSpineView.h"
#import "LWBookView.h"
#import "LWPlayerHost.h"
#import "LWSettingsView.h"
#import "LWShelfMotion.h"
#import "LWShelfRowView.h"
#import "LWShelfView.h"
#import "LWSpineView.h"
#import "Macros.h"

/// The least distance between two badges.
static const CGFloat kGap = 4;
/// How far a badge beside a sign reaches over its button, in points.
static const CGFloat kBesideSign = 6;
/// The least part of a spine that has to be seen where something lies over the rest.
static const CGFloat kLeastSeen = 14;
static const CGFloat kBelowCover = 6;

@implementation LWShortcutPlaces {
    LWShelfView *_shelf;
    LWPlayerHost *_player;
    NSString *(^_digits)(NSInteger);
    NSMutableArray<LWShortcutSpot *> *_spots;
    /// Whether anything that decides about a place is in the middle of a motion.
    BOOL _moves;
}

- (instancetype)initWithShelf:(LWShelfView *)shelf player:(LWPlayerHost *)player digits:(NSString *(^)(NSInteger digit))digits {
    if (!(self = [super init])) return nil;

    _shelf = shelf;
    _player = player.isShown && !player.isReleased ? player : nil;
    _digits = [digits copy];
    _spots = NSMutableArray.new;
    return self;
}

- (NSArray<LWShortcutSpot *> *)spotsForShortcuts:(NSArray<LWShortcut *> *)shortcuts {
    [_spots removeAllObjects];
    // Whilst the shelf glides nothing is where its keys would be shown, so they wait until it is at rest.
    _moves = _shelf.isGliding;
    for (LWShortcut *shortcut in shortcuts) [self place:shortcut];
    return _moves ? @[] : [_spots copy];
}

- (void)place:(LWShortcut *)shortcut {
    let spines = [self spineViews];
    let open = _shelf.openSpineIndex;
    switch (shortcut.command) {
        case LWShortcutCommandOpenPage:
            if (shortcut.number == LWShelfPageSearch || shortcut.number == LWShelfPageSettings) [self place:shortcut besideSignIn:spines.firstObject];
            else [self place:shortcut onSpine:[self spineIn:spines where:^BOOL(NSView *view) {
                return [view isKindOfClass:LWSpineView.class] && ((LWSpineView *)view).page == shortcut.number;
            }]];
            break;
        case LWShortcutCommandOpenPodcast: {
            let podcast = _digits(shortcut.number);
            [self place:shortcut onSpine:[self spineIn:spines where:^BOOL(NSView *view) {
                return [view isKindOfClass:LWBookSpineView.class] && [((LWBookSpineView *)view).podcast.identifier isEqualToString:podcast];
            }]];
            break;
        }
        case LWShortcutCommandOpenSection: {
            let settings = (LWSettingsView *)_shelf.openContent;
            if ([settings isKindOfClass:LWSettingsView.class] && shortcut.number <= (NSInteger)settings.rooms.count) [self place:shortcut onSpine:settings.rooms[(NSUInteger)shortcut.number - 1]];
            break;
        }
        case LWShortcutCommandPreviousSpine:
            if (open != NSNotFound && open > 0) [self place:shortcut onSpine:spines[open - 1]];
            break;
        case LWShortcutCommandNextSpine:
            // With nothing open it leads to the first spine, which has its own digit already.
            if (open != NSNotFound && open + 1 < spines.count) [self place:shortcut onSpine:spines[open + 1]];
            break;
        case LWShortcutCommandTogglePlayer:
        case LWShortcutCommandToggleSpeakers:
        case LWShortcutCommandSkipBack:
        case LWShortcutCommandSkipAhead:
        case LWShortcutCommandToggleSound: [self placeAtPlayer:shortcut]; break;
        case LWShortcutCommandGoBack:
            if (_player && _shelf.topmostLevel == _player.slot) [self placeAtPlayer:shortcut];
            else if (open != NSNotFound) [self place:shortcut toClose:spines[open]];
            break;
        // These move something that has no place of its own.
        case LWShortcutCommandFocusPrevious:
        case LWShortcutCommandFocusNext:
        case LWShortcutCommandMoveBookLeft:
        case LWShortcutCommandMoveBookRight:
        case LWShortcutCommandPreviousSection:
        case LWShortcutCommandNextSection: break;
    }
}

// MARK: - Where things are seen

/// The spines from left to right. A book that is out is its `LWBookView`.
- (NSArray<NSView *> *)spineViews {
    let views = [NSMutableArray<NSView *> new];
    for (NSView *spine in _shelf.spines) {
        var view = spine;
        while (view.superview && view.superview != _shelf && ![view isKindOfClass:LWBookSpineView.class]) view = view.superview;
        [views addObject:view];
    }
    return views;
}

- (NSView *)spineIn:(NSArray<NSView *> *)spines where:(BOOL (^)(NSView *view))test {
    for (NSView *view in spines) if (test(view)) return view;
    return nil;
}

/// An area of a view in points of the shelf. It notices where the view is still on its way.
- (CGRect)seen:(CGRect)area of:(NSView *)view {
    for (NSView *above = view; above && above != _shelf; above = above.superview) _moves |= LWShelfMoves(above.layer);
    return [view convertRect:area toView:_shelf];
}

/// What is left of an area beside the open front and the player.
- (CGRect)uncovered:(CGRect)area {
    let whole = CGRectGetWidth(area);
    let covers = [NSMutableArray<NSValue *> new];
    if (_player) [covers addObject:@([self seenOnPlayer:_player.device.plate])];
    for (NSView *view in _shelf.subviews) {
        if (![view isKindOfClass:LWBookView.class]) continue;
        // A book on its way out or home flies over everything else.
        _moves |= !((LWBookView *)view).isStanding;
        [covers addObject:@([self seen:((LWBookView *)view).place of:view])];
    }
    for (NSValue *value in covers) {
        let cover = value.rectValue;
        if (!CGRectIntersectsRect(CGRectInset(cover, 0, -1), area)) continue;
        let left = MAX(0, CGRectGetMinX(cover) - CGRectGetMinX(area)), right = MAX(0, CGRectGetMaxX(area) - CGRectGetMaxX(cover));
        if (right > left) area.origin.x = CGRectGetMaxX(area) - right;
        area.size.width = MAX(left, right);
    }
    return CGRectGetWidth(area) < whole && CGRectGetWidth(area) < kLeastSeen ? CGRectZero : area;
}

// MARK: - Placing

- (void)add:(LWShortcut *)shortcut frame:(CGRect)frame upright:(BOOL)isUpright {
    let scale = _shelf.window.backingScaleFactor ?: 1;
    frame.origin = CGPointMake(round(frame.origin.x * scale) / scale, round(frame.origin.y * scale) / scale);
    [_spots addObject:[[LWShortcutSpot alloc] initWithShortcut:shortcut frame:frame upright:isUpright]];
}

/// The part of a spine that has room for a badge, in points of the shelf.
- (CGRect)roomOnSpine:(NSView<LWShortcutRoom> *)view {
    let free = view.freeRoom;
    let room = [self seen:free of:view];
    if (![view isKindOfClass:LWBookSpineView.class] || CGRectIsEmpty(free)) return room;

    // A rail or a page may cover a part of a scrolled book.
    LWShelfRowView *row = (LWShelfRowView *)view.superview.superview;
    let seen = CGRectIntersection(room, row.room);
    return CGRectIsNull(seen) || (CGRectGetWidth(seen) < CGRectGetWidth(room) && CGRectGetWidth(seen) < kLeastSeen) ? CGRectZero : seen;
}

/// Where the middle of a leaning book is at some height, in points of the shelf.
- (CGFloat)middleOfSpine:(NSView *)view at:(CGFloat)height {
    let top = [view convertPoint:NSMakePoint(NSMidX(view.bounds), 0) toView:_shelf];
    let foot = [view convertPoint:NSMakePoint(NSMidX(view.bounds), NSMaxY(view.bounds)) toView:_shelf];
    return top.x + (foot.x - top.x) * (height - top.y) / (foot.y - top.y);
}

/// Puts a badge to the lower end of the free room of a spine, or above the badges that stand there already.
- (void)place:(LWShortcut *)shortcut onSpine:(NSView *)view {
    if (![view conformsToProtocol:@protocol(LWShortcutRoom)]) return;

    let isUpright = shortcut.command != LWShortcutCommandGoBack;
    let room = [self uncovered:[self roomOnSpine:(NSView<LWShortcutRoom> *)view]];
    let size = [LWShortcutBadge sizeForShortcut:shortcut upright:isUpright];
    var frame = CGRectMake(CGRectGetMidX(room) - size.width / 2, CGRectGetMaxY(room) - size.height, size.width, size.height);
    var isFree = CGRectGetWidth(room) > 0;
    while (isFree && CGRectGetMinY(frame) >= CGRectGetMinY(room)) {
        isFree = NO;
        if (view.frameCenterRotation != 0) {
            // On a leaning book it follows the middle, and what covers a part of the book must not cover that.
            frame.origin.x = [self middleOfSpine:view at:CGRectGetMidY(frame)] - size.width / 2;
            if (CGRectGetMinX(frame) < CGRectGetMinX(room) || CGRectGetMaxX(frame) > CGRectGetMaxX(room)) return;
        }
        for (LWShortcutSpot *spot in _spots) {
            if (!CGRectIntersectsRect(CGRectInset(spot.frame, -kGap / 2, -kGap / 2), frame)) continue;
            frame.origin.y = CGRectGetMinY(spot.frame) - kGap - size.height;
            isFree = YES;
            break;
        }
        if (isFree) continue;
        [self add:shortcut frame:frame upright:isUpright];
        return;
    }
}

- (void)place:(LWShortcut *)shortcut besideSignIn:(NSView *)today {
    if (![today isKindOfClass:LWSpineView.class]) return;

    let hotspots = ((LWSpineView *)today).hotspots;
    let index = shortcut.number == LWShelfPageSearch ? 1U : 2U;
    if (index >= hotspots.count) return;
    let sign = [self seen:hotspots[index].bounds of:hotspots[index]];
    let size = [LWShortcutBadge sizeForShortcut:shortcut upright:NO];
    [self add:shortcut frame:CGRectMake(CGRectGetMaxX(sign) - kBesideSign, CGRectGetMidY(sign) - size.height / 2, size.width, size.height) upright:NO];
}

/// A page closes at its spine and a book at its cross.
- (void)place:(LWShortcut *)shortcut toClose:(NSView *)view {
    if (![view isKindOfClass:LWBookView.class]) {
        [self place:shortcut onSpine:view];
        return;
    }
    let cross = ((LWBookView *)view).hotspots.lastObject;
    if (!cross) return;
    let size = [LWShortcutBadge sizeForShortcut:shortcut upright:NO];
    let place = [self seen:cross.bounds of:cross];
    [self add:shortcut frame:CGRectMake(CGRectGetMinX(place) - size.width, CGRectGetMidY(place) - size.height / 2, size.width, size.height) upright:NO];
}

- (void)placeAtPlayer:(LWShortcut *)shortcut {
    if (!_player) return;

    let device = _player.device;
    let size = [LWShortcutBadge sizeForShortcut:shortcut upright:NO];
    let isBack = shortcut.command == LWShortcutCommandSkipBack, isAhead = shortcut.command == LWShortcutCommandSkipAhead;
    let isSpeakers = shortcut.command == LWShortcutCommandToggleSpeakers;
    if (isBack || isAhead || shortcut.command == LWShortcutCommandToggleSound || (isSpeakers && _player.isOpen)) {
        // It lies over the lower edge of the key. Only an episode has keys to go back and ahead.
        let key = [device areaOfPart:isBack ? LWDevicePartBack : isAhead ? LWDevicePartAhead : isSpeakers ? LWDevicePartAirPlay : LWDevicePartPlay];
        if (CGRectIsNull(key)) return;
        let place = [self seenOnPlayer:key];
        [self add:shortcut frame:CGRectMake(CGRectGetMidX(place) - size.width / 2, CGRectGetMaxY(place) - size.height / 2, size.width, size.height) upright:NO];
        return;
    }
    let cover = [self seenOnPlayer:[device areaOfPart:LWDevicePartCover]];
    if (!_player.isOpen) {
        // The small one has no key for the speakers, so both ways to the large one stand below each other.
        let top = CGRectGetMaxY(cover) + kBelowCover + (isSpeakers ? size.height + kGap : 0);
        [self add:shortcut frame:CGRectMake(CGRectGetMidX(cover) - size.width / 2, top, size.width, size.height) upright:NO];
        return;
    }
    // Both ways to make it small stand in the upper right corner of the cover, which is what a click makes small.
    let top = CGRectGetMinY(cover) + kGap;
    var right = CGRectGetMaxX(cover) - kGap;
    for (LWShortcutSpot *spot in _spots) if (CGRectContainsRect(cover, spot.frame)) right = MIN(right, CGRectGetMinX(spot.frame) - kGap);
    [self add:shortcut frame:CGRectMake(right - size.width, top, size.width, size.height) upright:NO];
}

/// An area of the device, which counts from the top left, in points of the shelf.
- (CGRect)seenOnPlayer:(CGRect)area {
    let device = _player.device;
    area.origin.y = NSHeight(device.bounds) - CGRectGetMaxY(area);
    return [self seen:area of:device];
}

@end
