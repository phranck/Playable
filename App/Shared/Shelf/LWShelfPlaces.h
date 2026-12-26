//
//  LWShelfPlaces.h
//  Where a book can be carried to.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWShelfRow.h"

NS_ASSUME_NONNULL_BEGIN

/**
 Every place one book of a row can take among the others, without any view.

 The places count from left to right through both groups: before and behind each book of the left one, then before and
 behind each book of the right one. The numbers stay the same wherever the book stands, as long as the others stay.
 */
@interface LWShelfPlaces : NSObject

/**
 The places in a row.

 @param row  The row.
 @param book The permanent ID of a book in it.
 */
- (instancetype)initWithRow:(LWShelfRow *)row book:(NSString *)book NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

/// The other books of both groups, from left to right.
@property (nonatomic, copy, readonly) NSArray<NSString *> *left, *right;

/// Where the book stands in the row.
@property (nonatomic, readonly) NSUInteger present;

/**
 The place whose middle is closest.

 @param middle Where the middle of the book is, in points from the left edge of the row.
 @param last   The place it had before. Another one has to be closer than this.
 */
- (NSUInteger)placeNearestTo:(CGFloat)middle after:(NSUInteger)last;

/**
 The next place that looks different.

 @param step `-1` for the left, `1` for the right.
 @return The place, or `NSNotFound` at the end of the row.
 */
- (NSUInteger)placeBeside:(NSInteger)step;

/// Both groups with the book at a place, the left one first.
- (NSArray<NSArray<NSString *> *> *)groupsAtPlace:(NSUInteger)place;

@end

NS_ASSUME_NONNULL_END
