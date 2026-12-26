//
//  LWShelfPages.h
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWShelfView.h"

NS_ASSUME_NONNULL_BEGIN

/**
 Fills the sheets of today, the subscribed podcasts, browsing and searching, and looks after a listener who has no podcasts yet.

 The shelf keeps it. What was filtered, sorted and searched last stays as long as the window.
 */
@interface LWShelfPages : NSObject

/**
 Gives a shelf its pages.

 @param shelf    The shelf.
 @param source   The source of the shelf.
 @param defaults Keeps whether Browse shows a list or a grid.
 @param last     The pages of the shelf before this one, whose filter, order and search go on, or `nil`.
 @return The pages.
 */
+ (instancetype)fillShelf:(LWShelfView *)shelf source:(id<LWShelfSource>)source defaults:(NSUserDefaults *)defaults after:(nullable LWShelfPages *)last;

- (instancetype)init NS_UNAVAILABLE;

@end

NS_ASSUME_NONNULL_END
