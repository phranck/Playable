//
//  LWBrowseSheet.h
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWShelfLists.h"
#import "LWShelfSheetView.h"

NS_ASSUME_NONNULL_BEGIN

/// Every podcast of the live server in a list the listener can sort. Rows stay where they are until it is sorted again.
@interface LWBrowseSheet : LWShelfSheetView

/**
 The page without a size.

 @param shelf  Opens books and pages.
 @param source Delivers the podcasts.
 @param order  How it is sorted at first.
 @return The page.
 */
- (instancetype)initWithShelf:(LWShelfView *)shelf source:(id<LWShelfSource>)source order:(LWShelfOrder)order NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithShelf:(LWShelfView *)shelf source:(id<LWShelfSource>)source NS_UNAVAILABLE;

/// How it is sorted.
@property (nonatomic, readonly) LWShelfOrder order;

/// Called after the listener chose another order.
@property (nonatomic, copy, nullable) void (^didOrder)(LWShelfOrder order);

@end

NS_ASSUME_NONNULL_END
