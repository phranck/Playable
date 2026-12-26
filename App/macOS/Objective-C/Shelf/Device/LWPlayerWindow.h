//
//  LWPlayerWindow.h
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <AppKit/AppKit.h>
#import "LWShelfWindow.h"

NS_ASSUME_NONNULL_BEGIN

/**
 The window of the player outside of the shelf.

 It is a titled window with an unseen title bar, because the system gives only such a window its full shadow. The shadow
 follows what is drawn, so the clear rim is not part of it. The system may not push it back from the edges of the screen.
 */
@interface LWPlayerWindow : NSWindow <LWSeenWindow>

/// An empty window that is not on screen yet.
- (instancetype)init;

/// Whether the listener moves it right now, and not the app or the system.
@property (nonatomic, readonly) BOOL isMovedByHand;

@end

NS_ASSUME_NONNULL_END
