//
//  NSView+ShelfOrder.h
//  The one order of everything in the shelf, for VoiceOver and for the tabulator key.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <Cocoa/Cocoa.h>

NS_ASSUME_NONNULL_BEGIN

@interface NSView (ShelfOrder)

/// What VoiceOver finds in the views below this one, from top to bottom and within a line from left to right.
@property (nonatomic, readonly) NSArray *shelfElementsInOrder;

/// Every view below this one that VoiceOver finds, in its order.
@property (nonatomic, readonly) NSArray<NSView *> *shelfViewsInOrder;

@end

NS_ASSUME_NONNULL_END
