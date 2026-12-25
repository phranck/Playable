//
//  LWBrowseSheet.h
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWShelfLists.h"
#import "LWShelfSheetView.h"

NS_ASSUME_NONNULL_BEGIN

/**
 Every podcast of the live server, as a list or as a grid of covers, in an order the listener chooses.

 The podcasts stay where they are until they are sorted again.
 */
@interface LWBrowseSheet : LWShelfSheetView

/**
 The page without a size.

 @param shelf     Opens books and pages.
 @param source    Delivers the podcasts.
 @param order     How it is sorted at first.
 @param showsGrid Whether it begins with the grid.
 @return The page.
 */
- (instancetype)initWithShelf:(LWShelfView *)shelf source:(id<LWShelfSource>)source order:(LWShelfOrder)order grid:(BOOL)showsGrid NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithShelf:(LWShelfView *)shelf source:(id<LWShelfSource>)source NS_UNAVAILABLE;

/// How it is sorted.
@property (nonatomic, readonly) LWShelfOrder order;

/// Called after the listener chose another order.
@property (nonatomic, copy, nullable) void (^didOrder)(LWShelfOrder order);

/// Whether the grid is seen instead of the list.
@property (nonatomic, readonly) BOOL showsGrid;

/// Called after the listener went from the list to the grid or back.
@property (nonatomic, copy, nullable) void (^didSwitch)(BOOL showsGrid);

@end

NS_ASSUME_NONNULL_END
