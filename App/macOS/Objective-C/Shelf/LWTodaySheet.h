//
//  LWTodaySheet.h
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWShelfSheetView.h"

NS_ASSUME_NONNULL_BEGIN

/**
 Everything on air as cards, then the episodes that were started and the new ones.

 Where nothing is left to hear, three podcasts are suggested.

 For a listener without podcasts it asks what they like instead, whilst the shelf shows suggestions.
 */
@interface LWTodaySheet : LWShelfSheetView

/**
 The page without a size.

 @param shelf  Opens books and pages.
 @param source Delivers the podcasts.
 @return The page.
 */
- (instancetype)initWithShelf:(LWShelfView *)shelf source:(id<LWShelfSource>)source NS_DESIGNATED_INITIALIZER;

@end

NS_ASSUME_NONNULL_END
