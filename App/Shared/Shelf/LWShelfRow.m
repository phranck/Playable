//
//  LWShelfRow.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWShelfRow.h"
#import "Macros.h"
@import LWBooks;

/// Up to this many books stand in one group.
static const NSUInteger kOneGroup = 3;
/// The part of all books at the right, and the least and the most it may become before books change their side.
static const double kRightPart = 0.36, kLeastRightPart = 0.2;
/// The free room that is left between two leaning books.
static const CGFloat kLeastGap = 36;
/// How much of a hidden neighbor is shown beside a book that is scrolled into view.
static const CGFloat kSeenNeighbor = 34;
/// How much further than its balance a book leans, in degrees, and how much of that is different for every book.
static const double kLeastLean = 0.9, kOwnLean = 0.8;

/// How far a book of this size leans. Only beyond its balance it rests on its neighbor.
static CGFloat Lean(NSString *bookID, CGFloat width, CGFloat height) {
    uint32_t hash = 2166136261U;
    for (const char *c = bookID.UTF8String; c && *c; c++) hash = (hash ^ (uint8_t)*c) * 16777619U;
    let own = (hash ^ hash >> 15) % 1000 / 1000.0;
    return atan(width / height) + (kLeastLean + kOwnLean * own) * M_PI / 180;
}

@implementation LWShelfRow {
    NSArray<NSNumber *> *_widths, *_lefts, *_angles;
}

+ (CGFloat)widthOfBook:(NSString *)bookID { return book_width(bookID.UTF8String); }

- (instancetype)initWithBooks:(NSArray<NSString *> *)books
                      bookIDs:(NSArray<NSString *> *)bookIDs
                      upright:(NSSet<NSString *> *)upright
                        sides:(NSDictionary<NSString *, NSNumber *> *)sides
                         size:(CGSize)size {
    return [self initWithBooks:books bookIDs:bookIDs upright:upright sides:sides exactly:NO size:size];
}

- (instancetype)initWithBooks:(NSArray<NSString *> *)books
                      bookIDs:(NSArray<NSString *> *)bookIDs
                      upright:(NSSet<NSString *> *)upright
                        sides:(NSDictionary<NSString *, NSNumber *> *)sides
                      exactly:(BOOL)isExact
                         size:(CGSize)size {
    if (!(self = [super init])) return nil;

    _books = [books copy];
    _size = size;
    let widths = [NSMutableArray<NSNumber *> arrayWithCapacity:books.count];
    let angles = [NSMutableArray<NSNumber *> arrayWithCapacity:books.count];
    var free = size.width;
    for (NSString *bookID in bookIDs) {
        let width = [LWShelfRow widthOfBook:bookID];
        free -= width;
        [widths addObject:@(width)];
        [angles addObject:@0];
    }
    _widths = widths;
    _overflow = MAX(0, -free);

    let left = isExact ? [sides allKeysForObject:@(LWShelfSideLeft)].count : [self leftCountWithSides:sides];
    var room = free - kLeastGap;
    // The left one leans first where there is room for only one of them.
    for (NSNumber *side in @[@(LWShelfSideLeft), @(LWShelfSideRight)]) {
        let isLeft = side.integerValue == LWShelfSideLeft;
        if ((isLeft ? left : books.count - left) < 2) continue;
        let index = isLeft ? left - 1 : left;
        let lean = Lean(bookIDs[index], widths[index].doubleValue, size.height);
        let reach = size.height * sin(lean);
        if (reach > room) continue;
        room -= reach;
        if (![upright containsObject:books[index]]) angles[index] = @(isLeft ? -lean : lean);
    }
    _angles = angles;

    let lefts = [NSMutableArray<NSNumber *> arrayWithCapacity:books.count];
    let newSides = [NSMutableDictionary<NSString *, NSNumber *> dictionaryWithCapacity:books.count];
    var x = 0.0;
    for (NSUInteger i = 0; i < books.count; i++) {
        if (i == left) x += MAX(0, free);
        [lefts addObject:@(x)];
        x += widths[i].doubleValue;
        newSides[books[i]] = @(i < left ? LWShelfSideLeft : LWShelfSideRight);
    }
    _lefts = lefts;
    _sides = newSides;

    return self;
}

/// How many books stand at the left.
- (NSUInteger)leftCountWithSides:(NSDictionary<NSString *, NSNumber *> *)sides {
    let count = self.books.count;
    if (count <= kOneGroup) return count;

    // Whoever stood at the left before ends in front of this, and whoever stood at the right begins behind it.
    NSUInteger known = 0, right = count;
    for (NSUInteger i = 0; i < count; i++) {
        let side = sides[self.books[i]];
        if (!side) continue;
        if (side.integerValue == LWShelfSideLeft) known = i + 1;
        else right = MIN(right, i);
    }
    // Another order mixed them, so they say nothing any more.
    if (known > right) {
        known = 0;
        right = count;
    }
    let usual = count - MAX(2U, (NSUInteger)lround(count * kRightPart));
    let kept = MAX(known, MIN(MAX(known, right), usual));
    let most = count - MAX(1U, (NSUInteger)ceil(count * kLeastRightPart));
    return MAX(count - count / 2, MIN(most, kept));
}

- (CGFloat)widthOfBookAtIndex:(NSUInteger)index { return _widths[index].doubleValue; }
- (CGFloat)leftOfBookAtIndex:(NSUInteger)index { return _lefts[index].doubleValue; }
- (CGFloat)angleOfBookAtIndex:(NSUInteger)index { return _angles[index].doubleValue; }

- (CGFloat)scrollShowingBookAtIndex:(NSUInteger)index from:(CGFloat)scroll {
    let isOutermost = index == 0 || index + 1 == self.books.count;
    let margin = isOutermost ? 0 : kSeenNeighbor;
    let left = [self leftOfBookAtIndex:index];
    let shown = MAX(MIN(scroll, left - margin), left + [self widthOfBookAtIndex:index] + margin - self.size.width);
    return MAX(0, MIN(self.overflow, shown));
}

@end
