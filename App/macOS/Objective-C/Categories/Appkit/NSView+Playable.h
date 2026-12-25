//
//  Created by Frank Gregor on 05.01.15.
//  Copyright (c) 2015 LAYERED. All rights reserved.
//

@interface NSView (Playable)

/**
 Takes the colour out of everything this view draws whilst its window stands behind another.

 Call it from -viewDidMoveToWindow. It listens to the window the view is in at that moment, so a view
 that is recycled into another window takes the arrangement with it, and it sets the state once on the
 way in. Nothing is copied: the same drawing goes through a filter on its way to the screen.
 */
- (void)desaturateWhilstWindowIsInactive;

@property (nullable, nonatomic, strong) NSColor *backgroundColor;

@end
