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

@end

NS_ASSUME_NONNULL_END
