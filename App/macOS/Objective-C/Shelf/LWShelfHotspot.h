//
//  LWShelfHotspot.h
//  An invisible area that notices the pointer, a click and VoiceOver.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

/**
 Lies above painted layers and draws nothing itself.

 To VoiceOver it is a button with its `accessibilityLabel`. A click counts where the pointer is still inside
 when the mouse button comes up. The tabulator key reaches it, and space and return press it. It shows its blue
 frame only in a window that says the keyboard is in use, see `LWShelfWindow`.
 */
@interface LWShelfHotspot : NSView

/// Called for a click and for the press action of VoiceOver.
@property (nonatomic, copy, nullable) dispatch_block_t action;

/// Called when the button is held on the area and the pointer stays, with the press. Whoever has a use for it takes the press from the window.
@property (nonatomic, copy, nullable) void (^hold)(NSEvent *press);

/// Called for the return key where it does something else than a click. `nil` lets it press like space.
@property (nonatomic, copy, nullable) dispatch_block_t returnAction;

/// Called when the area takes the focus, unless a click gave it.
@property (nonatomic, copy, nullable) dispatch_block_t didFocus;

/// Called when the look below has to change: whether the pointer is over the area and whether it presses.
@property (nonatomic, copy, nullable) void (^look)(BOOL over, BOOL down);

/// Called when the blue frame of the keyboard appears or goes.
@property (nonatomic, copy, nullable) void (^frameDidChange)(BOOL isShown);

/// Whether the pointer is over the area.
@property (nonatomic, readonly, getter=isOver) BOOL over;

/// Creates the menu for a right click and for the matching action of VoiceOver.
@property (nonatomic, copy, nullable) NSMenu *_Nullable (^contextMenu)(void);

/// Shows the frame of the focus if the keyboard is in use, and takes it away otherwise.
- (void)showFocus;

/// Takes over where the pointer is now, for areas that appeared or moved below it.
- (void)refreshPointer;

/**
 Sets the state of the pointer. Events call it, and nothing else should outside of tests.

 @param over Whether the pointer is over the area.
 @param down Whether the mouse button is held since it went down inside.
 */
- (void)pointerIsOver:(BOOL)over down:(BOOL)down;

@end

NS_ASSUME_NONNULL_END
