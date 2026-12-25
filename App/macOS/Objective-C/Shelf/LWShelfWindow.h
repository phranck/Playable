//
//  LWShelfWindow.h
//  The window whose whole content is the shelf.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

/**
 A window without a title bar. It remembers its place, and its buttons stand in the spine of today.

 It appears neither by itself nor in front of anything. Whoever creates it orders it in.
 */
@interface LWShelfWindow : NSWindow

/**
 The window at its remembered place, or in the middle of the screen for the first time.

 @param shelf    Fills the whole window.
 @param autosave The name its place is kept under.
 @return The window, not yet on screen.
 */
- (instancetype)initWithShelf:(NSView *)shelf autosaveName:(NSString *)autosave;

/// Whether the tabulator key was used since the last click. Only then the focus is visible.
@property (nonatomic, readonly, getter=isKeyboardInUse) BOOL keyboardInUse;

/// Whether somebody can see the window and works with the app. Otherwise everything in it stands still.
@property (nonatomic, readonly, getter=isWatched) BOOL watched;

/// Whether at least a part of the window is on screen, also behind the active app.
@property (nonatomic, readonly, getter=isSeen) BOOL seen;

/// Asked about every key press before any view sees it. The answer `YES` means that it was used.
@property (nonatomic, copy, nullable) BOOL (^keyFilter)(NSEvent *event);

@end

NS_ASSUME_NONNULL_END
