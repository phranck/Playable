//
//  LWShelfLayout.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWShelfLayout.h"
#import "Macros.h"

const CGFloat LWShelfSpineWidth = 58;
const CGFloat LWShelfPlayerWidth = 104;

static const CGFloat kSpineWidthOfToday = 72;
static const CGFloat kRailWidth = 20;
static const CGFloat kFloorHeight = 7;
/// How much of the wall shows above the books.
static const CGFloat kOpenTop = 6;
static const CGFloat kFrontWidth = 580;
/// How far a front stays away from the upper and the lower edge of the window.
static const CGFloat kFrontMargin = 4;
/// The least room for the books beside an open sheet: the widest one and a part of its neighbor.
static const CGFloat kLeastShelf = 80;
/// The second sheet: its width and how much lower and shorter than the front it is.
static const CGFloat kEpisodeWidth = 372, kEpisodeTop = 9, kEpisodeBottom = 7;
/// How far it reaches beyond the front where it lies over the right half of the list.
static const CGFloat kEpisodeOverhang = 92;
/// Below this width an episode takes the place of the list.
static const CGFloat kNarrowWindow = 1200;
/// Below this width the topics of the browser become narrower.
static const CGFloat kRoomyWindow = 1360;

CGFloat LWShelfSpineWidthOfPage(LWShelfPage page) { return page == LWShelfPageToday ? kSpineWidthOfToday : LWShelfSpineWidth; }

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
    CGFloat _width, _height, _scale;
}

- (instancetype)initWithSize:(CGSize)size
                        page:(LWShelfPage)page
                 playerWidth:(CGFloat)playerWidth
                       books:(BOOL)hasBooks
                       scale:(CGFloat)scale {
    return [self initWithSize:size page:page playerWidth:playerWidth books:hasBooks scale:scale hidesAllPodcasts:NO];
}

- (instancetype)initWithSize:(CGSize)size
                        page:(LWShelfPage)page
                 playerWidth:(CGFloat)playerWidth
                       books:(BOOL)hasBooks
                       scale:(CGFloat)scale
            hidesAllPodcasts:(BOOL)hidesAll {
    if (!(self = [super init])) return nil;

    _width = size.width;
    _height = size.height;
    _scale = scale;
    let railWidth = hasBooks ? kRailWidth : 0;
    let rightRailWidth = playerWidth > 0 ? railWidth : 0;

    var room = size.width - railWidth - rightRailWidth - playerWidth - (hasBooks ? kLeastShelf : 0);
    for (LWShelfPage p = LWShelfPageToday; p <= LWShelfPageSearch; p++) {
        if (p == page || IsAlwaysThere(p, hidesAll)) room -= LWShelfSpineWidthOfPage(p);
    }
    let sheet = floor(MAX(0, MIN(room, SheetWidth(page, size.width))));

    var x = 0.0;
    for (LWShelfPage p = LWShelfPageToday; p <= LWShelfPageSearch; p++) {
        _pages[p - 1] = x;
        if (p == page || IsAlwaysThere(p, hidesAll)) x += LWShelfSpineWidthOfPage(p);
        if (p == page) x += sheet;
    }
    _pages[LWShelfPageSearch] = x;

    _leftRail = CGRectMake(x, 0, railWidth, size.height);
    _player = CGRectMake(size.width - playerWidth, 0, playerWidth, size.height);
    _rightRail = CGRectMake(CGRectGetMinX(_player) - rightRailWidth, 0, rightRailWidth, size.height);
    _shelf = CGRectMake(CGRectGetMaxX(_leftRail), 0, CGRectGetMinX(_rightRail) - CGRectGetMaxX(_leftRail), size.height);
    _floor = CGRectMake(_shelf.origin.x, size.height - kFloorHeight, _shelf.size.width, kFloorHeight);

    _books = CGRectMake(_shelf.origin.x, kOpenTop, _shelf.size.width, _height - kOpenTop - kFloorHeight);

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

- (CGRect)frontAround:(CGFloat)middle { return [self frontAround:middle withEpisode:NO]; }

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

- (CGRect)frontAround:(CGFloat)middle withEpisode:(BOOL)hasEpisode {
    let place = self.episodePlace;
    let beside = !hasEpisode || place == LWShelfEpisodePlaceInsteadOfList ? 0 : place == LWShelfEpisodePlaceBeside ? kEpisodeWidth : kEpisodeOverhang;
    let last = CGRectGetMaxX(_shelf) - kFrontWidth - beside;
    let left = MAX(CGRectGetMinX(_shelf), MIN(last, middle - kFrontWidth / 2));
    return CGRectMake([self aligned:left], kFrontMargin, kFrontWidth, _height - 2 * kFrontMargin);
}

@end
