//
//  LWShelfHotspotTests.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <XCTest/XCTest.h>
#import "LWShelfHotspot.h"
#import "Macros.h"

@interface LWShelfHotspotTests : XCTestCase
@property (nonatomic, strong) NSWindow *window;
@property (nonatomic, strong) LWShelfHotspot *hotspot;
@property (nonatomic) NSUInteger actions;
@end

@implementation LWShelfHotspotTests

- (void)setUp {
    self.window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 100, 100) styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:NO];
    self.window.releasedWhenClosed = NO;
    self.hotspot = [[LWShelfHotspot alloc] initWithFrame:NSMakeRect(20, 20, 40, 40)];
    [self.window.contentView addSubview:self.hotspot];
    __weak typeof(self) me = self;
    self.hotspot.action = ^{ me.actions++; };
}

- (void)tearDown { [self.window close]; }

- (void)send:(NSEventType)type x:(CGFloat)x y:(CGFloat)y {
    // Straight to the view, because a window that was never on screen delivers no clicks.
    let event = [NSEvent mouseEventWithType:type location:NSMakePoint(x, y) modifierFlags:0 timestamp:0
                               windowNumber:self.window.windowNumber context:nil eventNumber:0 clickCount:1 pressure:1];
    if (type == NSEventTypeLeftMouseDown) [self.hotspot mouseDown:event];
    else if (type == NSEventTypeLeftMouseUp) [self.hotspot mouseUp:event];
    else [self.hotspot mouseDragged:event];
}

- (void)testAClickCountsOnlyWhereThePointerIsStillInside {
    [self send:NSEventTypeLeftMouseDown x:30 y:30];
    [self send:NSEventTypeLeftMouseUp x:31 y:30];
    XCTAssertEqual(self.actions, 1U);

    [self send:NSEventTypeLeftMouseDown x:30 y:30];
    [self send:NSEventTypeLeftMouseDragged x:90 y:30];
    [self send:NSEventTypeLeftMouseUp x:90 y:30];
    XCTAssertEqual(self.actions, 1U);
}

- (void)testTheLookFollowsThePointer {
    let looks = [NSMutableArray<NSString *> new];
    self.hotspot.look = ^(BOOL over, BOOL down) { [looks addObject:[NSString stringWithFormat:@"%d%d", over, down]]; };
    [self send:NSEventTypeLeftMouseDown x:30 y:30];
    [self send:NSEventTypeLeftMouseDragged x:90 y:30];
    [self send:NSEventTypeLeftMouseUp x:90 y:30];
    XCTAssertEqualObjects(looks, (@[@"11", @"00", @"00"]));
}

- (void)testVoiceOverFindsAButton {
    XCTAssertEqualObjects(self.hotspot.accessibilityRole, NSAccessibilityButtonRole);
    XCTAssertTrue([self.hotspot accessibilityPerformPress]);
    XCTAssertEqual(self.actions, 1U);
}

@end
