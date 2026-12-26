//
//  LWShelfRowView.h
//  The books between the rails, with their shadows on the wall.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <AppKit/AppKit.h>
#import "LWBookSpineView.h"
#import "LWShelfRow.h"

NS_ASSUME_NONNULL_BEGIN

/**
 Lets the books stand, lean, glide and scroll.

 The view is as large as the shelf and lies below its pages, its rails and its player. They cover whatever is
 scrolled away, so nothing has to be cut off.

 `LWShelfRow` decides where the books stand. Every way there is computed before it starts and played by Core Animation,
 and nothing is painted meanwhile.
 */
@interface LWShelfRowView : NSView

/**
 Shows books at their places. A motion under way goes on from what is seen.

 @param spines     The spines from left to right. A new one is added, and one that is missing fades where it stands.
 @param upright    The IDs of the books that must not lean.
 @param sides      The group of every book, each an `LWShelfSide`, where somebody arranged them. With `nil` the row divides
                   them itself.
 @param room       The area between the rails, in points of the shelf.
 @param books      Where the books stand in it, in points of the shelf.
 @param shown      The ID of a book that has to be seen completely, or `nil`. It is scrolled into view once, not again
                   as long as it stays the same.
 @param isAnimated `NO` puts everything there at once.
 */
- (void)arrangeSpines:(NSArray<LWBookSpineView *> *)spines
              upright:(NSSet<NSString *> *)upright
                sides:(nullable NSDictionary<NSString *, NSNumber *> *)sides
                 room:(CGRect)room
                books:(CGRect)books
              showing:(nullable NSString *)shown
             animated:(BOOL)isAnimated;

/**
 Removes a book that left. The shelf calls it once nothing needs the spine any more.

 @param spine The spine, which must not be among the ones that were arranged last.
 */
- (void)removeSpine:(LWBookSpineView *)spine;

/**
 Scrolls until a book is seen completely, together with a part of its neighbor. Nothing happens where it is.

 @param identifier The ID of the podcast.
 @param isAnimated Whether the row glides there.
 */
- (void)showBook:(NSString *)identifier animated:(BOOL)isAnimated;

/// The time in seconds until the whole row is at rest.
@property (nonatomic, readonly) NSTimeInterval timeLeft;

/**
 The time until a book that must not lean stands upright.

 @param identifier The ID of the podcast.
 @return Seconds, `0` where it stands upright already.
 */
- (NSTimeInterval)timeUntilUpright:(NSString *)identifier;

/**
 Tells where a book stands in the shelf, whatever moves right now.

 @param identifier The ID of the podcast.
 @return The horizontal middle in points of the shelf.
 */
- (CGFloat)middleOfBook:(NSString *)identifier;

/// Where a spine that stands upright is seen right now: its left edge in points of the shelf.
- (CGFloat)seenLeftOfSpine:(LWBookSpineView *)spine;

/// The places as they were arranged last, or `nil` before that.
@property (nonatomic, readonly, nullable) LWShelfRow *row;

/// Scrolls a little way, as far as the row goes, for a book that is carried to its edge.
- (void)scrollBy:(CGFloat)way;

/// Remembers how the row divides the books, until the end of a carry that may turn out to change nothing.
@property (nonatomic) BOOL remembersSides;

/// The area between the rails, in points of the shelf.
@property (nonatomic, readonly) CGRect room;

/// How far the row is scrolled and how far it can be, in points. Both are `0` where all books fit.
@property (nonatomic, readonly) CGFloat scroll, overflow;

/// Called after the row was scrolled, with whether it glides.
@property (nonatomic, copy, nullable) void (^didScroll)(BOOL isGliding);

/// Whether nothing glides whilst a book is scrolled into view.
@property (nonatomic) BOOL prefersNoMotion;

/**
 Paints the floor and the shadows for the current appearance.

 @param scale Pixels per point.
 */
- (void)paintWithScale:(CGFloat)scale;

@end

NS_ASSUME_NONNULL_END
