//
//  LWShelfSorting.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWShelfSorting.h"
#import "LWCoverColors.h"
#import "Macros.h"

NSNotificationName const LWShelfSortingDidChangeNotification = @"LWShelfSortingDidChangeNotification";

static NSString *const kKindKey = @"LWShelfOrderKind", *const kOwnKey = @"LWShelfOwnOrder";
static NSString *const kLeft = @"left", *const kRight = @"right";

@implementation LWShelfSorting {
    NSUserDefaults *_defaults;
    /// What `-revert` returns to.
    LWShelfOrderKind _keptKind;
    NSDictionary<NSString *, NSArray<NSString *> *> *_keptOrder;
}

- (instancetype)initWithDefaults:(NSUserDefaults *)defaults {
    if (!(self = [super init])) return nil;

    _defaults = defaults;
    NSNumber *kind = [defaults objectForKey:kKindKey];
    let isKnown = [kind isKindOfClass:NSNumber.class] && kind.integerValue >= LWShelfOrderKindAlphabet && kind.integerValue <= LWShelfOrderKindOwn;
    _kind = _keptKind = isKnown ? kind.integerValue : LWShelfOrderKindAlphabet;

    let kept = [defaults dictionaryForKey:kOwnKey];
    let seen = [NSMutableSet<NSString *> new];
    let order = [NSMutableDictionary<NSString *, NSArray<NSString *> *> new];
    for (NSString *side in @[kLeft, kRight]) {
        let books = [NSMutableArray<NSString *> new];
        NSArray *list = kept[side];
        for (id book in [list isKindOfClass:NSArray.class] ? list : @[]) {
            if (![book isKindOfClass:NSString.class] || [seen containsObject:book]) continue;
            [seen addObject:book];
            [books addObject:book];
        }
        order[side] = books;
    }
    _ownOrder = _keptOrder = [order copy];
    return self;
}

- (void)setKind:(LWShelfOrderKind)kind {
    [self revert];
    _kind = kind;
    [self commit];
}

// MARK: - Sorting

static NSComparisonResult CompareNames(LWShelfPodcast *a, LWShelfPodcast *b) {
    return [a.name localizedStandardCompare:b.name] ?: [a.identifier compare:b.identifier];
}

- (NSDictionary<NSString *, NSString *> *)namesOfBooks:(NSArray<LWShelfPodcast *> *)podcasts {
    let names = [NSMutableDictionary<NSString *, NSString *> new];
    let taken = [NSMutableSet<NSString *> new];
    for (LWShelfPodcast *podcast in [podcasts sortedArrayUsingDescriptors:@[[NSSortDescriptor sortDescriptorWithKey:@"identifier" ascending:YES]]]) {
        let isShared = [taken containsObject:podcast.bookID];
        names[podcast.identifier] = isShared ? [NSString stringWithFormat:@"%@ %@", podcast.bookID, podcast.identifier] : podcast.bookID;
        [taken addObject:podcast.bookID];
    }
    return names;
}

- (NSArray<LWShelfPodcast *> *)sort:(NSArray<LWShelfPodcast *> *)podcasts {
    let colors = [NSMutableDictionary<NSString *, NSNumber *> new];
    let places = [NSMutableDictionary<NSString *, NSNumber *> new];
    if (self.kind == LWShelfOrderKindColor && self.colorOfBook) {
        for (LWShelfPodcast *podcast in podcasts) colors[podcast.bookID] = @(self.colorOfBook(podcast));
    }
    if (self.kind == LWShelfOrderKindOwn) {
        for (NSString *book in [self.ownOrder[kLeft] arrayByAddingObjectsFromArray:self.ownOrder[kRight]]) places[book] = @(places.count);
    }
    let names = places.count ? [self namesOfBooks:podcasts] : nil;
    return [podcasts sortedArrayUsingComparator:^NSComparisonResult(LWShelfPodcast *a, LWShelfPodcast *b) {
        let place = [places[names[a.identifier]] ?: @(NSIntegerMax) compare:places[names[b.identifier]] ?: @(NSIntegerMax)];
        let color = LWCoverColorsCompare(colors[a.bookID].unsignedIntValue, colors[b.bookID].unsignedIntValue);
        return place ?: color ?: CompareNames(a, b);
    }];
}

- (NSDictionary<NSString *, NSNumber *> *)sidesOfBooks:(NSArray<LWShelfPodcast *> *)podcasts {
    if (self.kind != LWShelfOrderKindOwn) return nil;

    let sides = [NSMutableDictionary<NSString *, NSNumber *> new];
    let names = [self namesOfBooks:podcasts];
    for (LWShelfPodcast *podcast in podcasts) {
        let isLeft = !self.ownOrder[kRight].count || [self.ownOrder[kLeft] containsObject:names[podcast.identifier]];
        sides[podcast.identifier] = @(isLeft ? LWShelfSideLeft : LWShelfSideRight);
    }
    return sides;
}

// MARK: - The own order

- (void)arrangeLeft:(NSArray<NSString *> *)left right:(NSArray<NSString *> *)right moved:(NSString *)moved {
    NSDictionary<NSString *, NSMutableArray<NSString *> *> *order = @{kLeft: [left mutableCopy], kRight: [right mutableCopy]};
    let shown = [NSSet setWithArray:[left arrayByAddingObjectsFromArray:right]];
    // Whatever was tried since the last commit leaves no trace.
    for (NSString *side in @[kLeft, kRight]) {
        NSString *neighbor = nil;
        for (NSString *book in _keptOrder[side]) {
            if (![shown containsObject:book]) {
                let group = neighbor && [order[kRight] containsObject:neighbor] ? order[kRight] : neighbor ? order[kLeft] : order[side];
                [group insertObject:book atIndex:neighbor ? [group indexOfObject:neighbor] + 1 : 0];
            }
            if (![book isEqualToString:moved]) neighbor = book;
        }
    }
    _kind = LWShelfOrderKindOwn;
    _ownOrder = @{kLeft: [order[kLeft] copy], kRight: [order[kRight] copy]};
}

- (void)commit {
    _keptKind = _kind;
    _keptOrder = _ownOrder;
    [_defaults setInteger:_kind forKey:kKindKey];
    [_defaults setObject:_ownOrder forKey:kOwnKey];
    [NSNotificationCenter.defaultCenter postNotificationName:LWShelfSortingDidChangeNotification object:self];
}

- (void)revert {
    _kind = _keptKind;
    _ownOrder = _keptOrder;
}

@end
