//
//  LWAllPodcastsSheet.h
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWShelfLists.h"
#import "LWShelfSheetView.h"

NS_ASSUME_NONNULL_BEGIN

/// Every subscription as a wall of covers. A filter fades the others out and moves nothing.
@interface LWAllPodcastsSheet : LWShelfSheetView

/**
 The page without a size.

 @param shelf  Opens books and pages.
 @param source Delivers the podcasts.
 @param filter What stays visible at first.
 @return The page.
 */
- (instancetype)initWithShelf:(LWShelfView *)shelf source:(id<LWShelfSource>)source filter:(LWShelfFilter)filter NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithShelf:(LWShelfView *)shelf source:(id<LWShelfSource>)source NS_UNAVAILABLE;

/// What stays visible.
@property (nonatomic, readonly) LWShelfFilter filter;

/// Called after the listener chose another filter.
@property (nonatomic, copy, nullable) void (^didFilter)(LWShelfFilter filter);

@end

NS_ASSUME_NONNULL_END
