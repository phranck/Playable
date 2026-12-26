//
//  NSView+WindowDrag.h
//  Who gets a drag: the window or the view it began on.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

/// Dragging moves the window from everywhere, see `LWShelfWindow`. A view with a use of its own for it says so here.
@interface NSView (WindowDrag)

/**
 Whether a drag that begins with this press belongs to the view, such as one that sets a level, selects text or moves a row.

 The window asks the view below the pointer and everything it lies in, before the press is delivered. One `YES` is enough.
 `NO` by default, and `YES` for scroll bars and for text that can be selected.

 @param press The left mouse button going down.
 */
- (BOOL)keepsDragOfPress:(NSEvent *)press;

/**
 Tells the view that a press became a drag of the window or lifted a book. It goes back to its resting look and does nothing when the button comes up.

 The view below the pointer hears it and everything it lies in. Does nothing by default.
 */
- (void)pressWasTaken;

@end

NS_ASSUME_NONNULL_END
