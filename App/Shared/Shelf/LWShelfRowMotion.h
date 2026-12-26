//
//  LWShelfRowMotion.h
//  Where every book is whilst the row changes.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWShelfRow.h"

NS_ASSUME_NONNULL_BEGIN

/// How a book is seen at one moment.
typedef struct {
    /// The middle of the book, in points. It counts from the same edge as `left` of the row and from the top of the books.
    CGPoint middle;
    /// Radians, negative to the left.
    CGFloat angle;
    /// Points.
    CGFloat width;
    /// From `0` for a book that is not there to `1`.
    CGFloat presence;
} LWShelfPose;

/**
 The way of all books from one row to the next, computed for any moment and without any view.

 A new row can begin at any time. Every book goes on from where it is seen, so nothing ever jumps. Books that stay
 glide to their places. A book straightens at once, and it leans only after the others made room. A new book comes
 out from behind its neighbor, and one that left fades where it stood.

 Times are in seconds of any clock that only goes forward.
 */
@interface LWShelfRowMotion : NSObject

/// The last row, or `nil` before the first.
@property (nonatomic, strong, readonly, nullable) LWShelfRow *row;

/// Every book that has a place, also those that left and are not forgotten yet.
@property (nonatomic, copy, readonly) NSSet<NSString *> *books;

/**
 Starts the way to a new row.

 @param row        The new row.
 @param left       The left edge of the row, in points.
 @param time       The present moment.
 @param isAnimated `NO` puts every book to its place at once, as the very first row does.
 */
- (void)moveToRow:(LWShelfRow *)row left:(CGFloat)left at:(NSTimeInterval)time animated:(BOOL)isAnimated;

/**
 Tells how a book is seen.

 @param identifier A book from `books`.
 @param time       A moment since the last row began.
 @return Its pose. Zero for a book without a place.
 */
- (LWShelfPose)poseOfBook:(NSString *)identifier at:(NSTimeInterval)time;

/**
 Tells how long anything still moves.

 @param time The present moment.
 @return `0` once all books are at rest.
 */
- (NSTimeInterval)timeLeftAt:(NSTimeInterval)time;

/**
 Tells how long a book takes to stand upright.

 @param identifier A book the last row asked to be upright.
 @param time       The present moment.
 @return `0` where it stands upright already.
 */
- (NSTimeInterval)timeUntilUpright:(NSString *)identifier at:(NSTimeInterval)time;

/// Forgets a book that left. It has no pose from then on.
- (void)forgetBook:(NSString *)identifier;

@end

NS_ASSUME_NONNULL_END
