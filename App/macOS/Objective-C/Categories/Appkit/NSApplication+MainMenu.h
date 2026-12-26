//
//  Created by Frank Gregor on 04.12.17.
//  Copyright © 2017 LAYERED. All rights reserved.
//

#import <AppKit/AppKit.h>

@class LWShelfInterface;

NS_ASSUME_NONNULL_BEGIN

@interface NSApplication (MainMenu)

/**
 Builds the menu bar in the current language, in place of the one there is.

 @param shelf Gets what the menu bar asks for. Its commands stand in there.
 */
- (void)populateMainMenuForShelf:(LWShelfInterface *)shelf;

@end

NS_ASSUME_NONNULL_END
