//
//  Created by Frank Gregor on 28/02/2017.
//  Copyright © 2017 LAYERED. All rights reserved.
//

#import "LWActivitySections.h"

@interface LWChannelGridViewController : NSViewController

/**
 Where the grid remembers which sections are expanded and how they are sorted.

 Nothing is remembered whilst this is nil, which is how tests and previews stay out of the app's own
 preferences. Set before the view is loaded.
 */
@property (nullable, nonatomic, strong) NSUserDefaults *defaults;

/**
 How the podcasts of every section are sorted, in a search as well. The favorites keep the published order.

 Setting another one remembers it and lets the podcasts travel to their new places. An open panel closes
 first, and a movement in hand ends before the new one begins.
 */
@property (nonatomic, assign) LWActivityOrder sortOrder;

@property (nonatomic, readonly) NSScrollView *scrollView;

/**
 Leaves this much room to scroll the first and the last row clear of whatever floats over them.

 The grid fills the window, so the podcasts pass behind the title bar, the search bar and the player,
 and all three have something to frost. Only the room to scroll past them changes here, and nothing
 moves on screen when it does.

 The caller works the figures out, because it is the one that knows what is floating and how tall it
 is. Reading the title bar's height from the window here would mean guessing when it has settled, and
 it settles late: it reports zero, then 32, then 52.

 @param topInset    Room above the first row, in points.
 @param bottomInset Room below the last row, in points.
 */
- (void)setTopInset:(CGFloat)topInset bottomInset:(CGFloat)bottomInset;

/**
 Collapses the expanded channel detail view and deselects its item.

 @return YES when a detail view was open and is now closing. A caller handling Escape uses this to tell
         whether the key was spent here or still belongs to whatever else is open.
 */
- (BOOL)collapseOpenDetailView;

@end
