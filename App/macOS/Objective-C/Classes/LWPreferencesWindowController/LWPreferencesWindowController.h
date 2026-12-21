//
//  Created by Frank Gregor on 16.01.15.
//  Copyright (c) 2015 LAYERED. All rights reserved.
//

/*
 The MIT License (MIT)
 Copyright © 2014 Frank Gregor, <phranck@cocoanaut.com>
 http://cocoanaut.mit-license.org

 Permission is hereby granted, free of charge, to any person obtaining a copy
 of this software and associated documentation files (the “Software”), to deal
 in the Software without restriction, including without limitation the rights
 to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
 copies of the Software, and to permit persons to whom the Software is
 furnished to do so, subject to the following conditions:

 The above copyright notice and this permission notice shall be included in
 all copies or substantial portions of the Software.

 THE SOFTWARE IS PROVIDED “AS IS”, WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
 IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
 FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
 AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
 LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
 OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
 THE SOFTWARE.
 */

#import <AppKit/AppKit.h>
#import "LWPreferencesWindowControllerProtocol.h"

NS_ASSUME_NONNULL_BEGIN

/**
 A preferences window in the shape macOS gives one: a centred row of toolbar items, one per pane, the
 name of the open pane as the window title, and a window that takes the size of whichever pane shows.

 The window remembers where it was left and comes back there. Its size is not remembered, because each
 pane states its own.
 */
@interface LWPreferencesWindowController : NSWindowController

/**
 Fills the window with one pane per view controller, in the order given, and opens the first of them.

 Calling this a second time replaces the panes.

 @param viewControllers The panes. Each one names and illustrates its own toolbar item through
                        LWPreferencesWindowControllerProtocol.
 */
- (void)setPreferencesViewControllers:(NSArray<NSViewController<LWPreferencesWindowControllerProtocol> *> *)viewControllers;

/**
 Brings the window up and the application to the front with it.

 Safe to call whilst the window is already open, which is what the Preferences menu item does.
 */
- (void)showPreferencesWindow;

@end

NS_ASSUME_NONNULL_END
