//
//  Created by Frank Gregor on 30/04/16.
//  Copyright © 2016 LAYERED. All rights reserved.
//

@interface LWApplicationViewController : NSViewController  <NSWindowDelegate>

/**
 The three orders the podcasts can be sorted by, for the toolbar and for the main menu.

 @param target Who receives the choice, or nil for whichever window's controller is in the responder chain.
 @return One item for each `LWActivityOrder`. The receiver checks the current one.
 */
+ (NSArray<NSMenuItem *> *)sortOrderMenuItemsWithTarget:(nullable id)target;

- (void)showAvailablePodcasts;
- (void)showSubscribedPodcasts;

@end
