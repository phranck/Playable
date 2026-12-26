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

 @param shelf  The shelf.
 @param source The source of the shelf.
 */
+ (void)fillShelf:(LWShelfView *)shelf source:(id<LWShelfSource>)source;

- (instancetype)init NS_UNAVAILABLE;

@end

NS_ASSUME_NONNULL_END
