//
//  Created by Frank Gregor on 18/09/2026.
//  Copyright © 2026 LAYERED. All rights reserved.
//

/**
 The window the menu bar item opens, which carries nothing of its own.

 A window rather than an NSPopover, because a popover draws its own background and its arrow and offers
 no way to be without them. The panel is transparent and the cards inside it carry the material, which
 is what makes them read as floating over whatever is behind.

 It does not take the keyboard and does not bring Playable to the front, so opening it leaves whatever
 was in front exactly where it was. A click anywhere else puts it away, the way a menu goes away.
 */
@interface LWStatusMenuPanel : NSPanel

/**
 A panel showing this controller's view.

 @param contentViewController What the panel shows. Its view decides how large the panel is, so it has
                              to carry constraints that answer for its own size.
 @return The panel, not yet on screen.
 */
+ (nonnull instancetype)panelWithContentViewController:(nonnull NSViewController *)contentViewController;

/**
 Puts the panel under the menu bar item.

 It hangs from the middle of the item and is brought back onto the screen where the item sits too near
 an edge for it.

 @param button The menu bar item's button.
 */
- (void)showBelowStatusItemButton:(nonnull NSStatusBarButton *)button;

/** Takes it off the screen. Doing this twice is no error. */
- (void)dismiss;

@end
