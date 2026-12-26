//
//  LWShelfStage.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <Carbon/Carbon.h>
#import <dlfcn.h>
#import <objc/runtime.h>
#import "LWShelfStage.h"
#import "Macros.h"

/// Stays where it is put, even where no screen is.
@interface LWShelfStageWindow : LWShelfWindow
@property (nonatomic) BOOL pretendsToBeWatched;
@property (nonatomic) BOOL isInBackground;
@property (nonatomic) BOOL pretendsToFillTheScreen;
/// Whether the system treats it as a window that could become key and is not, as in an app behind another one. It never becomes key.
@property (nonatomic) BOOL pretendsToWaitBehind;
@property (nonatomic, readonly) NSMutableArray<NSString *> *announcements;
@property (nonatomic, readonly) NSMutableArray<NSEvent *> *drags;
@end

@implementation LWShelfStageWindow
- (NSRect)constrainFrameRect:(NSRect)frame toScreen:(NSScreen *)screen { return frame; }
- (BOOL)isWatched { return self.pretendsToBeWatched && !self.isInBackground; }
- (BOOL)isSeen { return self.pretendsToBeWatched; }
- (BOOL)canBecomeKeyWindow { return self.pretendsToWaitBehind; }
- (void)makeKeyWindow { if (!self.pretendsToWaitBehind) [super makeKeyWindow]; }
/// Shown behind all others, because a window that comes to the front ends any drag at this Mac.
- (void)makeKeyAndOrderFront:(id)sender { if (!self.pretendsToWaitBehind) [self orderBack:sender]; }
- (NSWindowStyleMask)styleMask { return super.styleMask | (self.pretendsToFillTheScreen ? NSWindowStyleMaskFullScreen : 0); }

- (void)announce:(NSString *)text {
    if (!_announcements) _announcements = NSMutableArray.new;
    [_announcements addObject:text];
}
- (BOOL)canBecomeMainWindow { return NO; }

/// A press brings a window to the front, even one that nobody sees, and that ends any drag at this Mac. The views delay it, and here it is called off.
+ (void)initialize {
    if (self != LWShelfStageWindow.class) return;

    let method = class_getInstanceMethod(NSView.class, @selector(shouldDelayWindowOrderingForEvent:));
    let original = (BOOL (*)(NSView *, SEL, NSEvent *))method_getImplementation(method);
    method_setImplementation(method, imp_implementationWithBlock(^BOOL(NSView *view, NSEvent *event) {
        return [view.window isKindOfClass:LWShelfStageWindow.class] || original(view, @selector(shouldDelayWindowOrderingForEvent:), event);
    }));
}

- (void)sendEvent:(NSEvent *)event {
    [super sendEvent:event];
    if (event.type == NSEventTypeLeftMouseDown) [NSApp preventWindowOrdering];
}

/// The real one would follow the pointer of whoever sits at this Mac.
- (void)performWindowDragWithEvent:(NSEvent *)event {
    if (!_drags) _drags = NSMutableArray.new;
    [_drags addObject:event];
}
@end

@implementation LWShelfStage

- (BOOL)isWatched { return self.window.isWatched; }

- (void)setWatched:(BOOL)watched {
    ((LWShelfStageWindow *)self.window).pretendsToBeWatched = watched;
    [NSNotificationCenter.defaultCenter postNotificationName:NSWindowDidChangeOcclusionStateNotification object:self.window];
}

- (BOOL)isInBackground { return ((LWShelfStageWindow *)self.window).isInBackground; }

- (void)setIsInBackground:(BOOL)isInBackground {
    ((LWShelfStageWindow *)self.window).isInBackground = isInBackground;
    [NSNotificationCenter.defaultCenter postNotificationName:NSApplicationDidResignActiveNotification object:NSApp];
}

- (LWBookSpineView *)spineOf:(NSString *)identifier {
    for (LWBookSpineView *spine in self.bookSpines) if ([spine.podcast.identifier isEqualToString:identifier]) return spine;
    return nil;
}

- (LWShelfRowView *)row {
    for (NSView *view in self.shelf.subviews) if ([view isKindOfClass:LWShelfRowView.class]) return (LWShelfRowView *)view;
    return nil;
}

- (NSArray<LWBookSpineView *> *)bookSpines { return (NSArray<LWBookSpineView *> *)self.row.subviews.firstObject.subviews; }

- (NSArray<LWBookView *> *)booksOutside {
    return [self.shelf.subviews filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSView *view, NSDictionary *bindings) {
        return [view isKindOfClass:LWBookView.class];
    }]];
}

- (LWShelfSheetView *)sheet { return [self viewsOfClass:LWShelfSheetView.class in:self.shelf].firstObject; }

- (NSArray<NSView *> *)viewsOfClass:(Class)viewClass in:(NSView *)view {
    let found = [NSMutableArray<NSView *> new];
    for (NSView *child in view.subviews) {
        if (child.isHidden) continue;
        if ([child isKindOfClass:viewClass]) [found addObject:child];
        [found addObjectsFromArray:[self viewsOfClass:viewClass in:child]];
    }
    return [found sortedArrayWithOptions:NSSortStable usingComparator:^NSComparisonResult(NSView *a, NSView *b) {
        let first = [a convertRect:a.bounds toView:self.shelf].origin, second = [b convertRect:b.bounds toView:self.shelf].origin;
        return [@(first.y) compare:@(second.y)] ?: [@(first.x) compare:@(second.x)];
    }];
}

- (NSArray<NSString *> *)announcements { return ((LWShelfStageWindow *)self.window).announcements ?: @[]; }

- (void)gatherElementsBelow:(id<NSAccessibility>)element into:(NSMutableArray *)found {
    for (id child in element.accessibilityChildren) {
        [found addObject:child];
        [self gatherElementsBelow:child into:found];
    }
}

- (NSArray<id<NSAccessibility>> *)elements {
    let found = NSMutableArray.new;
    [self gatherElementsBelow:self.shelf into:found];
    return found;
}

- (void)hold:(NSEventModifierFlags)modifiers {
    [self.window sendEvent:[NSEvent keyEventWithType:NSEventTypeFlagsChanged location:NSZeroPoint modifierFlags:modifiers timestamp:0 windowNumber:self.window.windowNumber
                                             context:nil characters:@"" charactersIgnoringModifiers:@"" isARepeat:NO keyCode:55]];
}

- (void)press:(NSString *)characters modifiers:(NSEventModifierFlags)modifiers {
    let event = [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:modifiers timestamp:0 windowNumber:self.window.windowNumber
                                  context:nil characters:characters charactersIgnoringModifiers:characters isARepeat:NO
                                     keyCode:[@[@"\t", @"\x19"] containsObject:characters] ? kVK_Tab : 0];
    // The order in which the system asks.
    if (![self.window performKeyEquivalent:event]) [self.window sendEvent:event];
}

- (NSArray<NSEvent *> *)drags { return ((LWShelfStageWindow *)self.window).drags ?: @[]; }

- (NSEvent *)event:(NSEventType)type at:(NSPoint)point {
    return [NSEvent mouseEventWithType:type location:point modifierFlags:0 timestamp:NSProcessInfo.processInfo.systemUptime
                          windowNumber:self.window.windowNumber context:nil eventNumber:0 clickCount:1 pressure:type == NSEventTypeLeftMouseUp ? 0 : 1];
}

- (void)send:(NSEventType)type at:(NSPoint)point { [self.window sendEvent:[self event:type at:point]]; }

- (void)clickAt:(NSPoint)point {
    [self send:NSEventTypeLeftMouseDown at:point];
    [self send:NSEventTypeLeftMouseUp at:point];
}

- (NSPoint)freePoint {
    let size = self.window.contentView.bounds.size;
    for (CGFloat y = 4; y < size.height; y += 8) for (CGFloat x = 4; x < size.width; x += 8) {
        if ([self.shelf.superview hitTest:NSMakePoint(x, y)] == self.shelf) return NSMakePoint(x, y);
    }
    [NSException raise:NSInternalInconsistencyException format:@"The shelf has no free point"];
    return NSZeroPoint;
}

- (void)dragFrom:(NSPoint)point {
    [self send:NSEventTypeLeftMouseDown at:point];
    for (NSNumber *way in @[@2, @5, @9]) [self send:NSEventTypeLeftMouseDragged at:NSMakePoint(point.x + way.doubleValue, point.y)];
    [self send:NSEventTypeLeftMouseUp at:NSMakePoint(point.x + 9, point.y)];
}

- (instancetype)initWithSize:(CGSize)size subscriptions:(NSUInteger)count dark:(BOOL)isDark {
    return [self initWithSize:size example:[LWShelfExample exampleWithSubscriptions:count] dark:isDark];
}

- (instancetype)initWithSize:(CGSize)size example:(LWShelfExample *)example dark:(BOOL)isDark {
    if (!(self = [super init])) return nil;

    _example = example;
    _defaults = [[NSUserDefaults alloc] initWithSuiteName:self.className];
    [_defaults removePersistentDomainForName:self.className];
    _shelf = [[LWShelfView alloc] initWithSource:_example];
    if (example.providesPages) [LWShelfPages fillShelf:_shelf source:_example defaults:_defaults after:nil];
    [NSUserDefaults.standardUserDefaults removeObjectForKey:@"NSWindow Frame ShelfStage"];
    _window = [[LWShelfStageWindow alloc] initWithShelf:_shelf autosaveName:@"ShelfStage"];
    _window.frameAutosaveName = @"";
    _window.animationBehavior = NSWindowAnimationBehaviorNone;
    _window.ignoresMouseEvents = YES;
    _window.appearance = [NSAppearance appearanceNamed:isDark ? NSAppearanceNameDarkAqua : NSAppearanceNameAqua];
    _commands = [[LWShelfCommands alloc] initWithWindow:_window source:_example];
    [_window setFrame:NSMakeRect(-9000, 0, size.width, size.height) display:YES];
    [_window orderBack:nil];
    self.watched = YES;
    [self wait:1.2];
    return self;
}

- (void)wait:(NSTimeInterval)duration {
    [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:duration]];
}

- (BOOL)waitFor:(BOOL (^)(void))condition {
    let end = [NSDate dateWithTimeIntervalSinceNow:10];
    while (!condition() && end.timeIntervalSinceNow > 0) [self wait:0.01];
    return condition();
}

- (NSBitmapImageRep *)picture { return [self.class pictureOfWindow:self.window]; }

+ (NSBitmapImageRep *)pictureOfWindow:(NSWindow *)window {
    // The successor of this function captures asynchronously and asks for permission, even for windows of one's own.
    CGImageRef (*capture)(CGRect, uint32_t, uint32_t, uint32_t) = dlsym(RTLD_DEFAULT, "CGWindowListCreateImage");
    let image = capture(CGRectNull, kCGWindowListOptionIncludingWindow, (uint32_t)window.windowNumber, kCGWindowImageBoundsIgnoreFraming);
    let map = [[NSBitmapImageRep alloc] initWithCGImage:image];
    CGImageRelease(image);
    return map;
}

- (void)keep:(NSString *)name { [self.class keepPicture:self.picture named:name]; }

+ (void)keepPicture:(NSBitmapImageRep *)picture named:(NSString *)name {
    let folder = [NSTemporaryDirectory() stringByAppendingPathComponent:@"Shelf"];
    [NSFileManager.defaultManager createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:nil];
    [[picture representationUsingType:NSBitmapImageFileTypePNG properties:@{}]
        writeToFile:[folder stringByAppendingFormat:@"/%@.png", name] atomically:YES];
}

- (void)close {
    [self.defaults removePersistentDomainForName:self.className];
    [self.window orderOut:nil];
    [self.window close];
}

@end
