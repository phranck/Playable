//
//  LWPodcastGrid.h
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWPodcastCell.h"
#import "LWShelfScrollView.h"

NS_ASSUME_NONNULL_BEGIN

/**
 Shows any number of podcasts in columns, but has cells only for those that are seen and for one row above and below.

 Whilst somebody scrolls, the row ahead fills step by step, and as soon as they pause both rows are whole.
 */
@interface LWPodcastGrid : LWShelfScrollView

/**
 A grid without podcasts.

 @param columns How many cells stand side by side. A single one is as wide as the insets allow.
 @param size    The size of a cell, whose height is the distance from row to row.
 @param gap     The distance between two columns in points.
 @param insets  The free room around all cells.
 @param make    Creates an empty cell.
 @return The grid without a size.
 */
- (instancetype)initWithColumns:(NSUInteger)columns cellSize:(NSSize)size gap:(CGFloat)gap insets:(NSEdgeInsets)insets
                           cell:(LWPodcastCell *(^)(void))make NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithFrame:(NSRect)frame NS_UNAVAILABLE;
- (nullable instancetype)initWithCoder:(NSCoder *)coder NS_UNAVAILABLE;

/**
 A grid without podcasts whose cells fill the width: as many columns as fit, all of the same width.

 @param size   The smallest size of a cell. A wider one is as much higher.
 @param gap    The smallest distance between two columns in points.
 @param insets The free room around all cells.
 @param make   Creates an empty cell.
 @return The grid without a size.
 */
- (instancetype)initWithLeastCellSize:(NSSize)size gap:(CGFloat)gap insets:(NSEdgeInsets)insets cell:(LWPodcastCell *(^)(void))make;

/// What is shown, in this order. Setting it leaves the place where it was scrolled to.
@property (nonatomic, copy) NSArray<LWShelfPodcast *> *podcasts;

/// Called for a cell after it got its podcast and before it is seen.
@property (nonatomic, copy, nullable) void (^prepare)(__kindof LWPodcastCell *cell);

/// Shows every visible podcast again.
- (void)refresh;

/**
 The first podcast of the uppermost row of which at least half is seen, or the one last scrolled to as long as nobody has scrolled since.
 `0` without podcasts.
 */
@property (nonatomic, readonly) NSUInteger topIndex;

/**
 Scrolls until the row of a podcast is the uppermost one, or as far as there is something below it.

 @param index The place of the podcast in `podcasts`.
 */
- (void)scrollToIndex:(NSUInteger)index;

/**
 Does the same, but goes only so far that another podcast is in sight as well.

 @param index The place of the podcast in `podcasts` that is to be at the top.
 @param other The place of the one that has to be in sight.
 */
- (void)scrollToIndex:(NSUInteger)index showing:(NSUInteger)other;

/// The cell that has the keyboard focus, or that contains what has it.
@property (nonatomic, readonly, nullable) __kindof LWPodcastCell *focusedCell;

/**
 The cell of a podcast, also of one out of sight. Such a cell stays only if it gets the keyboard focus at once.

 @param index The place of the podcast in `podcasts`.
 */
- (__kindof LWPodcastCell *)cellAtIndex:(NSUInteger)index;

@end

NS_ASSUME_NONNULL_END
