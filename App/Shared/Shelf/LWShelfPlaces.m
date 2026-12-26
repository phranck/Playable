//
//  LWShelfPlaces.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWShelfPlaces.h"
#import "Macros.h"

@implementation LWShelfPlaces {
    NSString *_book;
    /// Where the middle of the book is at each place, in points from the left edge of the row.
    NSArray<NSNumber *> *_middles;
}

- (instancetype)initWithRow:(LWShelfRow *)row book:(NSString *)book {
    if (!(self = [super init])) return nil;

    _book = [book copy];
    let index = [row.books indexOfObject:book];
    let half = [row widthOfBookAtIndex:index] / 2;
    let left = [NSMutableArray<NSString *> new], right = [NSMutableArray<NSString *> new];
    let before = [NSMutableArray<NSNumber *> new], behind = [NSMutableArray<NSNumber *> new];
    var x = half;
    [before addObject:@(x)];
    for (NSUInteger i = 0; i < row.books.count; i++) {
        if (i == index || row.sides[row.books[i]].integerValue != LWShelfSideLeft) continue;
        [left addObject:row.books[i]];
        [before addObject:@(x += [row widthOfBookAtIndex:i])];
    }
    x = row.size.width + row.overflow - half;
    [behind addObject:@(x)];
    for (NSUInteger i = row.books.count; i-- > 0;) {
        if (i == index || row.sides[row.books[i]].integerValue != LWShelfSideRight) continue;
        [right insertObject:row.books[i] atIndex:0];
        [behind insertObject:@(x -= [row widthOfBookAtIndex:i]) atIndex:0];
    }
    _left = left;
    _right = right;
    _middles = [before arrayByAddingObjectsFromArray:behind];
    _present = row.sides[book].integerValue == LWShelfSideLeft ? index : index + 1;
    return self;
}

- (NSUInteger)placeNearestTo:(CGFloat)middle after:(NSUInteger)last {
    var nearest = last;
    for (NSUInteger place = 0; place < _middles.count; place++) {
        // In a full row the last place at the left and the first one at the right are the same.
        if (fabs(_middles[place].doubleValue - middle) < fabs(_middles[nearest].doubleValue - middle) - 0.5) nearest = place;
    }
    return nearest;
}

- (NSUInteger)placeBeside:(NSInteger)step {
    for (NSInteger place = (NSInteger)self.present + step; place >= 0 && place < (NSInteger)_middles.count; place += step) {
        if (fabs(_middles[(NSUInteger)place].doubleValue - _middles[self.present].doubleValue) > 0.5) return (NSUInteger)place;
    }
    return NSNotFound;
}

- (NSArray<NSArray<NSString *> *> *)groupsAtPlace:(NSUInteger)place {
    let isLeft = place <= self.left.count;
    let group = [isLeft ? self.left : self.right mutableCopy];
    [group insertObject:_book atIndex:isLeft ? place : place - self.left.count - 1];
    return isLeft ? @[group, self.right] : @[self.left, group];
}

@end
