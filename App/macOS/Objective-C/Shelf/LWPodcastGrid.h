//
//  LWPodcastGrid.h
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWPodcastCell.h"
#import "LWShelfGrid.h"

NS_ASSUME_NONNULL_BEGIN

/// Shows any number of podcasts in columns. Its cells are podcast cells.
@interface LWPodcastGrid : LWShelfGrid

/// What is shown, in this order.
@property (nonatomic, copy) NSArray<LWShelfPodcast *> *podcasts;

/// Called for a cell after it got its podcast and before it is seen.
@property (nonatomic, copy, nullable) void (^prepare)(__kindof LWPodcastCell *cell);

@end

NS_ASSUME_NONNULL_END
