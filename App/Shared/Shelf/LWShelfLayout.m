//
//  LWShelfLayout.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWShelfLayout.h"
#import "Macros.h"

const CGFloat LWShelfSpineWidth = 58;
const CGFloat LWShelfPlayerWidth = 104;
const CGFloat LWShelfNoteWidth = 38;
const CGFloat LWShelfLetteringWidth = 20;

static const CGFloat kRailWidth = 20;
static const CGFloat kFloorHeight = 7;
/// How much of the dark ground shows above the books.
static const CGFloat kOpenTop = 6;
static const CGFloat kFrontWidth = 580;
/// How far a front stays away from the upper and the lower edge of the window.
static const CGFloat kFrontMargin = 4;
/// How often a wide book counts.
static const CGFloat kWideShare = 2.3;
/// The narrowest color stripe of a normal book beside an open sheet.
static const CGFloat kSmallestShare = 3;
/// The second sheet: its width and how much lower and shorter than the front it is.
static const CGFloat kEpisodeWidth = 372, kEpisodeTop = 9, kEpisodeBottom = 7;
/// How far it reaches beyond the front where it lies over the right half of the list.
static const CGFloat kEpisodeOverhang = 92;
/// Below this width an episode takes the place of the list.
static const CGFloat kNarrowWindow = 1200;
/// Below this width the topics of the browser become narrower.
static const CGFloat kRoomyWindow = 1360;

/// The width of a sheet without its spine.
static CGFloat SheetWidth(LWShelfPage page, CGFloat windowWidth) {
    switch (page) {
        case LWShelfPageNone: return 0;
        case LWShelfPageToday: return 482;
        case LWShelfPageSettings: return 496 + 7 * 44;
        case LWShelfPageAllPodcasts: return 768;
        case LWShelfPageBrowse: return windowWidth < kRoomyWindow ? 616 + 16 * 22 : 616 + 16 * 29;
        case LWShelfPageSearch: return 700;
    }
}

/// Whether a spine stands there even whilst its sheet is closed.
static BOOL IsAlwaysThere(LWShelfPage page, BOOL hidesAll) {
    return page == LWShelfPageToday || (page == LWShelfPageAllPodcasts && !hidesAll) || page == LWShelfPageBrowse;
}

@implementation LWShelfLayout {
    /// The left edges of all pages and, last, the right edge of the search.
    CGFloat _pages[LWShelfPageSearch + 1];
    /// The left edges of all books and, last, the right edge of the shelf.
    NSArray<NSNumber *> *_books;
    CGFloat _width, _height, _scale;
}

- (instancetype)initWithSize:(CGSize)size
                        page:(LWShelfPage)page
                 playerWidth:(CGFloat)playerWidth
                        wide:(NSArray<NSNumber *> *)wide
                       scale:(CGFloat)scale {
    return [self initWithSize:size page:page playerWidth:playerWidth wide:wide scale:scale hidesAllPodcasts:NO];
}

- (instancetype)initWithSize:(CGSize)size
                        page:(LWShelfPage)page
                 playerWidth:(CGFloat)playerWidth
                        wide:(NSArray<NSNumber *> *)wide
                       scale:(CGFloat)scale
            hidesAllPodcasts:(BOOL)hidesAll {
    if (!(self = [super init])) return nil;

    _width = size.width;
    _height = size.height;
    _scale = scale;
    let railWidth = wide.count ? kRailWidth : 0;
    let rightRailWidth = playerWidth > 0 ? railWidth : 0;
    var shares = 0.0;
    for (NSNumber *isWide in wide) shares += isWide.boolValue ? kWideShare : 1;

    var room = size.width - railWidth - rightRailWidth - playerWidth - shares * kSmallestShare;
    for (LWShelfPage p = LWShelfPageToday; p <= LWShelfPageSearch; p++) {
        if (p == page || IsAlwaysThere(p, hidesAll)) room -= LWShelfSpineWidth;
    }
    let sheet = floor(MAX(0, MIN(room, SheetWidth(page, size.width))));

    var x = 0.0;
    for (LWShelfPage p = LWShelfPageToday; p <= LWShelfPageSearch; p++) {
        _pages[p - 1] = x;
        if (p == page || IsAlwaysThere(p, hidesAll)) x += LWShelfSpineWidth;
        if (p == page) x += sheet;
    }
    _pages[LWShelfPageSearch] = x;

    _leftRail = CGRectMake(x, 0, railWidth, size.height);
    _player = CGRectMake(size.width - playerWidth, 0, playerWidth, size.height);
    _rightRail = CGRectMake(CGRectGetMinX(_player) - rightRailWidth, 0, rightRailWidth, size.height);
    _shelf = CGRectMake(CGRectGetMaxX(_leftRail), 0, CGRectGetMinX(_rightRail) - CGRectGetMaxX(_leftRail), size.height);
    _floor = CGRectMake(_shelf.origin.x, size.height - kFloorHeight, _shelf.size.width, kFloorHeight);

    let edges = [NSMutableArray<NSNumber *> arrayWithObject:@(_shelf.origin.x)];
    var before = 0.0;
    for (NSNumber *isWide in wide) {
        before += isWide.boolValue ? kWideShare : 1;
        [edges addObject:@([self aligned:_shelf.origin.x + _shelf.size.width * before / shares])];
    }
    _books = edges;

    return self;
}

/// The nearest whole pixel.
- (CGFloat)aligned:(CGFloat)x {
    return round(x * _scale) / _scale;
}

- (CGRect)frameOfPage:(LWShelfPage)page {
    if (page == LWShelfPageNone) return CGRectZero;

    return CGRectMake(_pages[page - 1], 0, _pages[page] - _pages[page - 1], _height);
}

- (CGRect)frameOfBookAtIndex:(NSUInteger)index {
    let left = _books[index].doubleValue;
    return CGRectMake(left, kOpenTop, _books[index + 1].doubleValue - left, _height - kOpenTop - kFloorHeight);
}

- (CGRect)frontOfBookAtIndex:(NSUInteger)index { return [self frontOfBookAtIndex:index withEpisode:NO]; }

- (LWShelfEpisodePlace)episodePlace {
    let room = CGRectGetWidth(_shelf);
    if (_width >= kRoomyWindow && room >= kFrontWidth + kEpisodeWidth) return LWShelfEpisodePlaceBeside;
    return _width >= kNarrowWindow && room >= kFrontWidth + kEpisodeOverhang ? LWShelfEpisodePlaceOverList : LWShelfEpisodePlaceInsteadOfList;
}

- (CGRect)frameOfEpisodeOnFront:(CGSize)front list:(CGRect)list {
    switch (self.episodePlace) {
        case LWShelfEpisodePlaceBeside: return CGRectMake(front.width, kEpisodeTop, kEpisodeWidth, front.height - kEpisodeTop - kEpisodeBottom);
        case LWShelfEpisodePlaceOverList: return CGRectMake(front.width + kEpisodeOverhang - kEpisodeWidth, CGRectGetMinY(list), kEpisodeWidth, CGRectGetHeight(list));
        case LWShelfEpisodePlaceInsteadOfList: return list;
    }
}

- (CGRect)frontOfBookAtIndex:(NSUInteger)index withEpisode:(BOOL)hasEpisode {
    let middle = CGRectGetMidX([self frameOfBookAtIndex:index]);
    let place = self.episodePlace;
    let beside = !hasEpisode || place == LWShelfEpisodePlaceInsteadOfList ? 0 : place == LWShelfEpisodePlaceBeside ? kEpisodeWidth : kEpisodeOverhang;
    let last = CGRectGetMaxX(_shelf) - kFrontWidth - beside;
    let left = MAX(CGRectGetMinX(_shelf), MIN(last, middle - kFrontWidth / 2));
    return CGRectMake([self aligned:left], kFrontMargin, kFrontWidth, _height - 2 * kFrontMargin);
}

@end
