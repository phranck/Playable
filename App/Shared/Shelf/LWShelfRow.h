//
//  LWShelfRow.h
//  How the books stand: their widths, their two groups and who leans.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// The group a book stands in.
typedef NS_ENUM(NSInteger, LWShelfSide) {
    LWShelfSideLeft,
    LWShelfSideRight
};

/**
 The places of all books at rest, without any view.

 A book is found by the ID of its podcast, but its width and its lean follow from the ID its look is computed from. Up to three books stand at the left. More of them stand in two
 groups, unless somebody arranged them otherwise, with all free room between them, and the innermost book of each group leans against its neighbor. Books that
 need more room than there is stand close together and overflow at the right.

 The order comes from outside, and the groups are handed over from one row to the next, so any order and any division
 can be shown. Places are in points and count from the left edge of the row. A row never changes.
 */
@interface LWShelfRow : NSObject

/**
 The width of a book, the same in every row and in every state.

 @param bookID The ID the look of the book is computed from, `bookID` of its podcast.
 @return Whole points.
 */
+ (CGFloat)widthOfBook:(NSString *)bookID;

/**
 Computes all places of an order that leaves the groups to the row.

 It is the same as with `exactly` `NO`.
 */
- (instancetype)initWithBooks:(NSArray<NSString *> *)books
                      bookIDs:(NSArray<NSString *> *)bookIDs
                      upright:(NSSet<NSString *> *)upright
                        sides:(NSDictionary<NSString *, NSNumber *> *)sides
                         size:(CGSize)size;

/**
 Computes all places.

 @param books   The permanent IDs of the podcasts from left to right, each once.
 @param bookIDs The IDs their books are computed from, in the same order and as many. Two podcasts may share one.
 @param upright The books that must not lean, such as one on air or one that is about to be pulled out. All places
                stay as if they leaned.
 @param sides   The groups of an earlier row, each an `LWShelfSide`. Books keep theirs as long as the right group
                holds between a fifth and a half of all books.
 @param isExact Whether `sides` divides the books as somebody arranged them, however many stand in each group. It has
                to know every book then, those at the left first.
 @param size    The room between the rails and the height of the books.
 @return The row.
 */
- (instancetype)initWithBooks:(NSArray<NSString *> *)books
                      bookIDs:(NSArray<NSString *> *)bookIDs
                      upright:(NSSet<NSString *> *)upright
                        sides:(NSDictionary<NSString *, NSNumber *> *)sides
                      exactly:(BOOL)isExact
                         size:(CGSize)size NS_DESIGNATED_INITIALIZER;

/// Not available, because there is no place without room.
- (instancetype)init NS_UNAVAILABLE;

/// The permanent IDs of the podcasts from left to right.
@property (nonatomic, copy, readonly) NSArray<NSString *> *books;

/// The group of every book, each an `LWShelfSide`, for the next row.
@property (nonatomic, copy, readonly) NSDictionary<NSString *, NSNumber *> *sides;

/// The room between the rails and the height of the books.
@property (nonatomic, readonly) CGSize size;

/// How far the books reach beyond the room, `0` where all of them fit.
@property (nonatomic, readonly) CGFloat overflow;

/**
 The width of a book.

 @param index The position from the left, below the number of books.
 @return Whole points.
 */
- (CGFloat)widthOfBookAtIndex:(NSUInteger)index;

/**
 The left edge of a book as long as it stands upright.

 @param index The position from the left, below the number of books.
 @return Points from the left edge of the row.
 */
- (CGFloat)leftOfBookAtIndex:(NSUInteger)index;

/**
 How far a book leans.

 @param index The position from the left, below the number of books.
 @return Radians, negative to the left, `0` for an upright one.
 */
- (CGFloat)angleOfBookAtIndex:(NSUInteger)index;

/**
 The shortest way to show a whole book together with a part of the neighbor that would be hidden.

 @param index  The position from the left, below the number of books.
 @param scroll How far the row is scrolled now.
 @return How far it has to be scrolled, from `0` to `overflow`.
 */
- (CGFloat)scrollShowingBookAtIndex:(NSUInteger)index from:(CGFloat)scroll;

@end

NS_ASSUME_NONNULL_END
