//
//  Created by Frank Gregor on 18/09/2026.
//  Copyright © 2026 LAYERED. All rights reserved.
//

/**
 What the menu bar item opens: the podcasts on air, one row each, and underneath them the things the
 panel can do.

 It is the grid read as a list. A menu is narrow, and a row has room for the name, who makes it and how
 many are listening at once, where a cover of that width has room for none of them.
 */
@interface LWStatusMenuViewController : NSViewController

/** Run when the panel has done what was asked of it and should close. */
@property (nullable, nonatomic, copy) void (^dismissHandler)(void);

/**
 Builds the panel afresh from the podcasts on air.

 Called before the panel is shown, and again whilst it stands open and a podcast goes on or off air.
 A figure changing inside a row does not come through here, because the rows keep their own figures
 current and rebuilding would take a row out from under the pointer.
 */
- (void)reload;

@end
