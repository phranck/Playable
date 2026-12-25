//
//  LWPodcastGrid.h
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWPodcastCell.h"
#import "LWShelfGrid.h"

NS_ASSUME_NONNULL_BEGIN

/// Shows any number of podcasts in columns, but has cells only for those that are seen and for one row above and below.
@interface LWPodcastGrid : LWShelfGrid

/// What is shown, in this order. Setting it leaves the place where it was scrolled to.
@property (nonatomic, copy) NSArray<LWShelfPodcast *> *podcasts;

/// Called for a cell after it got its podcast and before it is seen.
@property (nonatomic, copy, nullable) void (^prepare)(__kindof LWPodcastCell *cell);

@end

NS_ASSUME_NONNULL_END
