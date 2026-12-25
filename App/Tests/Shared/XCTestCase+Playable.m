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

#if TARGET_OS_OSX
- (void)reduceMotion:(BOOL)reduced {
    [self replaceMethod:class_getInstanceMethod(NSWorkspace.class, @selector(accessibilityDisplayShouldReduceMotion))
              withBlock:^BOOL(NSWorkspace *workspace) { return reduced; }];
}
#endif

@end
