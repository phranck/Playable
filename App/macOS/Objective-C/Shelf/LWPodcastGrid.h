//
//  LWPodcastGrid.h
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWPodcastCell.h"
#import "LWShelfScrollView.h"

NS_ASSUME_NONNULL_BEGIN

/// Shows any number of podcasts in columns, but has cells only for those that are seen and for one row above and below.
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

/// What is shown, in this order. Setting it leaves the place where it was scrolled to.
@property (nonatomic, copy) NSArray<LWShelfPodcast *> *podcasts;

/// Called for a cell after it got its podcast and before it is seen.
@property (nonatomic, copy, nullable) void (^prepare)(__kindof LWPodcastCell *cell);

/// Shows every visible podcast again.
- (void)refresh;

@end

NS_ASSUME_NONNULL_END
