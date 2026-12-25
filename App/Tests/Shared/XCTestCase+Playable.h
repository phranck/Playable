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

#if TARGET_OS_OSX
/// Answers for the Reduce Motion setting of this Mac until the test ends. GitHub's runners have it turned on.
- (void)reduceMotion:(BOOL)reduced;

/// Turns Increase Contrast of this Mac on or off for the test, and tells everybody as the system does.
- (void)increaseContrast:(BOOL)increased;
#endif

@end

NS_ASSUME_NONNULL_END
