//
//  LWSearchSheet.h
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWShelfSheetView.h"

NS_ASSUME_NONNULL_BEGIN

/// Finds podcasts by name and by who makes them. What is typed stands where other sheets have their title.
@interface LWSearchSheet : LWShelfSheetView

/**
 The page without a size.

 @param shelf  Opens books and pages.
 @param source Delivers the podcasts.
 @param text   What is searched for at first.
 @return The page.
 */
- (instancetype)initWithShelf:(LWShelfView *)shelf source:(id<LWShelfSource>)source text:(NSString *)text NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithShelf:(LWShelfView *)shelf source:(id<LWShelfSource>)source NS_UNAVAILABLE;

/// Where the listener types.
@property (nonatomic, readonly) NSTextField *field;

/// Called with the text after every search.
@property (nonatomic, copy, nullable) void (^didSearch)(NSString *text);

/**
 Puts a text into the field and searches for it.

 @param text The text. An empty one shows what can be searched for.
 */
- (void)searchFor:(NSString *)text;

/// Puts the keyboard into the field.
- (void)focusField;

@end

NS_ASSUME_NONNULL_END
