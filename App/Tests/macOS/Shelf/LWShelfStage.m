//
//  LWShelfStage.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <dlfcn.h>
#import "LWShelfStage.h"
#import "Macros.h"

/// Stays where it is put, even where no screen is.
@interface LWShelfStageWindow : LWShelfWindow
@end

@implementation LWShelfStageWindow
- (NSRect)constrainFrameRect:(NSRect)frame toScreen:(NSScreen *)screen { return frame; }
- (BOOL)canBecomeKeyWindow { return NO; }
- (BOOL)canBecomeMainWindow { return NO; }
@end

@implementation LWShelfStage

- (instancetype)initWithSize:(CGSize)size subscriptions:(NSUInteger)count dark:(BOOL)isDark {
    if (!(self = [super init])) return nil;

    _example = [LWShelfExample exampleWithSubscriptions:count];
    _shelf = [[LWShelfView alloc] initWithSource:_example];
    [NSUserDefaults.standardUserDefaults removeObjectForKey:@"NSWindow Frame ShelfStage"];
    _window = [[LWShelfStageWindow alloc] initWithShelf:_shelf autosaveName:@"ShelfStage"];
    _window.frameAutosaveName = @"";
    _window.animationBehavior = NSWindowAnimationBehaviorNone;
    _window.ignoresMouseEvents = YES;
    _window.appearance = [NSAppearance appearanceNamed:isDark ? NSAppearanceNameDarkAqua : NSAppearanceNameAqua];
    [_window setFrame:NSMakeRect(-9000, 0, size.width, size.height) display:YES];
    [_window orderBack:nil];
    [self wait:1.2];
    return self;
}

- (void)wait:(NSTimeInterval)duration {
    [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:duration]];
}

- (NSBitmapImageRep *)picture {
    // The successor of this function captures asynchronously and asks for permission, even for windows of one's own.
    CGImageRef (*capture)(CGRect, uint32_t, uint32_t, uint32_t) = dlsym(RTLD_DEFAULT, "CGWindowListCreateImage");
    let image = capture(CGRectNull, kCGWindowListOptionIncludingWindow, (uint32_t)self.window.windowNumber, kCGWindowImageBoundsIgnoreFraming);
    let map = [[NSBitmapImageRep alloc] initWithCGImage:image];
    CGImageRelease(image);
    return map;
}

- (void)keep:(NSString *)name {
    let folder = [NSTemporaryDirectory() stringByAppendingPathComponent:@"Shelf"];
    [NSFileManager.defaultManager createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:nil];
    [[self.picture representationUsingType:NSBitmapImageFileTypePNG properties:@{}]
        writeToFile:[folder stringByAppendingFormat:@"/%@.png", name] atomically:YES];
}

- (void)close {
    [self.window orderOut:nil];
    [self.window close];
}

@end
