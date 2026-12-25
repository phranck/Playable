//
//  LWShelfScrollView.h
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

/// Scrolls up and down inside a sheet without a ground of its own. Its document is as wide as itself and counts from the top.
@interface LWShelfScrollView : NSScrollView

/// The height of the document in points. It never becomes lower than the view.
@property (nonatomic) CGFloat contentHeight;

/// Called before the keyboard looks for the next cell. A view that puts off cells whilst somebody scrolls creates them now.
- (void)completeRows;

/**
 Scrolls by one page.

 @param isDown Whether it goes down.
 @return `NO` at the end.
 */
- (BOOL)turnPageDown:(BOOL)isDown;

@end

NS_ASSUME_NONNULL_END
