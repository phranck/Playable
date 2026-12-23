//
//  Created by Frank Gregor on 18/09/2026.
//  Copyright © 2026 LAYERED. All rights reserved.
//

/**
 Playable's place in the menu bar: the symbol, the number of podcasts on air beside it, and the panel
 that opens underneath.

 One of these is made at launch and kept for as long as the app runs, which is what puts the item in the
 bar. Nothing has to reach it afterwards, because everything the panel offers belongs either to the
 player, which is shared, or to the application delegate.
 */
@interface LWStatusItemController : NSObject

/**
 Takes the item out of the menu bar and shuts the panel if it stands open.

 Called before letting go of the controller, because a status bar keeps what it was handed and an item
 nobody holds any more would otherwise sit there until the app quits.
 */
- (void)removeFromMenuBar;

@end
