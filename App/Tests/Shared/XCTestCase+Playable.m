//
//  XCTestCase+Playable.m
//  What several test classes need to control their surroundings.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "XCTestCase+Playable.h"
#if TARGET_OS_OSX
#import <AppKit/AppKit.h>
#endif

@implementation XCTestCase (Playable)

- (void)replaceMethod:(Method)method withBlock:(id)block {
    IMP original = method_setImplementation(method, imp_implementationWithBlock(block));
    [self addTeardownBlock:^{ imp_removeBlock(method_setImplementation(method, original)); }];
}

- (NSTimeInterval)timeLimit:(NSTimeInterval)seconds {
    NSString *factor = NSProcessInfo.processInfo.environment[@"TIME_FACTOR"];
    return factor ? seconds * factor.doubleValue : seconds;
}

- (void)runQueuedWork {
    // Queued behind everything else, and once more behind what that queued.
    __block BOOL hasRun = NO;
    dispatch_async(dispatch_get_main_queue(), ^{
        dispatch_async(dispatch_get_main_queue(), ^{ hasRun = YES; });
    });
    NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:[self timeLimit:5]];
    [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
    while (!hasRun && limit.timeIntervalSinceNow > 0) [NSRunLoop.currentRunLoop runMode:NSDefaultRunLoopMode beforeDate:limit];
    XCTAssertTrue(hasRun, @"The main thread did not get through its work in time");
}

#if TARGET_OS_OSX
- (void)reduceMotion:(BOOL)reduced {
    [self replaceMethod:class_getInstanceMethod(NSWorkspace.class, @selector(accessibilityDisplayShouldReduceMotion))
              withBlock:^BOOL(NSWorkspace *workspace) { return reduced; }];
}

- (void)increaseContrast:(BOOL)increased {
    [self replaceMethod:class_getInstanceMethod(NSWorkspace.class, @selector(accessibilityDisplayShouldIncreaseContrast))
              withBlock:^BOOL(NSWorkspace *workspace) { return increased; }];
    [NSWorkspace.sharedWorkspace.notificationCenter postNotificationName:NSWorkspaceAccessibilityDisplayOptionsDidChangeNotification object:nil];
}
#endif

@end
