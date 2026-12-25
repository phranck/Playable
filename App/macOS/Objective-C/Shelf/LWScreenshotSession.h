//
//  LWScreenshotSession.h
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <Foundation/Foundation.h>

@class LWShelfInterface, LWStatusItemController;

NS_ASSUME_NONNULL_BEGIN

#if DEBUG
/// Puts the app into every state a store picture is made from. `Scripts/screenshots/capture.py` starts it and takes them.
@interface LWScreenshotSession : NSObject

/**
 Announces one state after another on standard output, waits for `SIGUSR1` after each and quits at the end.

 @param shelf      The interface.
 @param statusItem The menu bar item, or `nil` where there is none.
 */
+ (void)runWithShelf:(LWShelfInterface *)shelf statusItem:(nullable LWStatusItemController *)statusItem;

@end
#endif

NS_ASSUME_NONNULL_END
