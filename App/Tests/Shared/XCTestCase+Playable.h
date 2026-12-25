//
//  XCTestCase+Playable.h
//  What several test classes need to control their surroundings.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <XCTest/XCTest.h>
#import <objc/runtime.h>

NS_ASSUME_NONNULL_BEGIN

@interface XCTestCase (Playable)

/**
 Puts a block in place of a method until the test ends.

 @param method The method to replace, for every instance of its class.
 @param block  Takes the receiver first and then the arguments of the method.
 */
- (void)replaceMethod:(Method)method withBlock:(id)block;

/**
 Returns a limit for how long work may take on this Mac.

 The limits in the tests hold for the development Mac. TIME_FACTOR widens them on a slower one.

 @param seconds The limit on the development Mac.
 */
- (NSTimeInterval)timeLimit:(NSTimeInterval)seconds;

/**
 Runs what is queued for the main thread, and what that queues in turn, however slow this Mac is.

 It takes at least 20 milliseconds, so that a test can also tell that something did not happen.
 */
- (void)runQueuedWork;

#if TARGET_OS_OSX
/// Answers for the Reduce Motion setting of this Mac until the test ends.
- (void)reduceMotion:(BOOL)reduced;

/// Turns Increase Contrast of this Mac on or off for the test, and tells everybody as the system does.
- (void)increaseContrast:(BOOL)increased;
#endif

@end

NS_ASSUME_NONNULL_END
