//
//  LWShelfWindow.h
//  The window whose whole content is the shelf.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

/// A window the player can stand in.
@protocol LWSeenWindow <NSObject>

/// Whether any part of it can be seen, also behind the windows of another app.
@property (nonatomic, readonly, getter=isSeen) BOOL seen;

/// Lets VoiceOver say something.
- (void)announce:(NSString *)text;

@end

/**
 A window without a title bar. It remembers its place, and its buttons stand in the spine of today.

 A press that moves further than a click moves the window, wherever it began, and triggers nothing. Views with a use
 of their own for a drag say so with `-keepsDragOfPress:`, see `NSView+WindowDrag.h`.

 It appears neither by itself nor in front of anything. Whoever creates it orders it in.
 */
@interface LWShelfWindow : NSWindow <LWSeenWindow>

/**
 The window at its remembered place, or in the middle of the screen for the first time.

 @param shelf    Fills the whole window.
 @param autosave The name its place is kept under.
 @return The window, not yet on screen.
 */
- (instancetype)initWithShelf:(NSView *)shelf autosaveName:(NSString *)autosave;

/// Shows the window in front of all others. A closed one fades in, one in the Dock comes back from there.
- (void)comeForward;

/// Lets VoiceOver say something that nobody has the focus on.
- (void)announce:(NSString *)text;

/// Whether the tabulator key or an arrow was used since the last click. Only then the focus is visible.
@property (nonatomic, readonly, getter=isKeyboardInUse) BOOL keyboardInUse;

/// Whether somebody can see the window and works with the app. Otherwise everything in it stands still.
@property (nonatomic, readonly, getter=isWatched) BOOL watched;

/// Whether at least a part of the window is on screen, also behind the active app.
@property (nonatomic, readonly, getter=isSeen) BOOL seen;

/**
 Decides about every key, first before anything else gets it and once more after nothing wanted it.

 The block returns whether it used the key. `isLeft` tells that whatever holds the focus had no use for it.
 */
@property (nonatomic, copy, nullable) BOOL (^keyFilter)(NSEvent *event, BOOL isLeft);

/// Told of every change of the modifier keys, and with `nil` of everything that ends holding them.
@property (nonatomic, copy, nullable) void (^modifiersDidChange)(NSEvent *_Nullable event);

/// Told of every press of a button of the mouse, before anything gets it.
@property (nonatomic, copy, nullable) dispatch_block_t mouseWasPressed;

/**
 Hands the press that is held to somebody who carries a book with it. The window stays where it is then, and whatever was pressed
 hears that the press was taken.

 @param taker Gets every movement and the end of the press. `nil` in place of an event tells that the end got lost. Without a taker
              nobody hears of the rest.
 */
- (void)givePressTo:(nullable void (^)(NSEvent *_Nullable event))taker;

/// Told of everything the listener does: every key, every press of the mouse, and what VoiceOver or the menu bar carries out.
@property (nonatomic, copy, nullable) dispatch_block_t listenerDidAct;

@end

/// Lets VoiceOver say something on behalf of a window.
FOUNDATION_EXPORT void LWPostAnnouncement(NSString *text, NSWindow *window);

/// Lets VoiceOver say something about a view. Only a window of the shelf or of the player says it.
FOUNDATION_EXPORT void LWShelfAnnounce(NSString *text, NSView *view);

/// Tells the shelf window of a view that the listener asked for something. Not for what the app does by itself.
FOUNDATION_EXPORT void LWShelfNoteAction(NSView *view);

NS_ASSUME_NONNULL_END
