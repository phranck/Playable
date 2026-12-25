//
//  LWShelfStage.h
//  A shelf window far outside of every screen, for looking at it.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWShelfExample.h"
#import "LWShelfView.h"
#import "LWShelfWindow.h"

NS_ASSUME_NONNULL_BEGIN

/// Shows the shelf to the window server without showing it to anybody. It never becomes active or key.
@interface LWShelfStage : NSObject

/**
 Opens the window behind all others, left of every screen.

 @param size   The size of the window in points.
 @param count  How many podcasts the listener follows.
 @param isDark Whether the appearance is dark.
 @return The stage with everything painted.
 */
- (instancetype)initWithSize:(CGSize)size subscriptions:(NSUInteger)count dark:(BOOL)isDark NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

@property (nonatomic, readonly) LWShelfExample *example;
@property (nonatomic, readonly) LWShelfView *shelf;
@property (nonatomic, readonly) LWShelfWindow *window;

/// Lets the run loop work for a while.
- (void)wait:(NSTimeInterval)duration;

/// What the window server shows right now, also in the middle of a motion.
- (NSBitmapImageRep *)picture;

/**
 Keeps the current picture in the temporary folder of the test host, below `Shelf`.

 @param name The file name without extension.
 */
- (void)keep:(NSString *)name;

/// Closes the window.
- (void)close;

@end

NS_ASSUME_NONNULL_END
