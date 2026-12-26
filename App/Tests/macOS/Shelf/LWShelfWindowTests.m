//
//  LWShelfWindowTests.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <XCTest/XCTest.h>
#import "LWShelfExample.h"
#import "LWShelfLayout.h"
#import "LWShelfStage.h"
#import "LWShelfView.h"
#import "LWShelfWindow.h"
#import "LWSpineView.h"
#import "Macros.h"

/// The window and its fixed spines, with no window of the app in front and none activated.
@interface LWShelfWindowTests : XCTestCase
@property (nonatomic, strong) LWShelfWindow *window;
@property (nonatomic, strong) LWShelfView *shelf;
@end

@implementation LWShelfWindowTests

- (void)setUp {
    [NSUserDefaults.standardUserDefaults removeObjectForKey:@"NSWindow Frame ShelfTest"];
    self.shelf = [[LWShelfView alloc] initWithSource:[LWShelfExample exampleWithSubscriptions:0]];
    // Whatever the Mac that runs the tests prefers.
    self.shelf.prefersNoMotion = NO;
    self.window = [[LWShelfWindow alloc] initWithShelf:self.shelf autosaveName:@"ShelfTest"];
}

- (void)tearDown {
    [self.window close];
    [NSUserDefaults.standardUserDefaults removeObjectForKey:@"NSWindow Frame ShelfTest"];
}

- (LWSpineView *)spineOf:(LWShelfPage)page {
    for (NSView *view in self.shelf.subviews) {
        if ([view isKindOfClass:LWSpineView.class] && ((LWSpineView *)view).page == page) return (LWSpineView *)view;
    }
    return nil;
}

- (void)waitForMotion {
    [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.75]];
}

- (void)testTheContentFillsAWindowThatStartsAt1480By900 {
    let screen = self.window.screen.visibleFrame.size;
    if (screen.width >= 1480 && screen.height >= 900) {
        XCTAssertEqualObjects(NSStringFromSize(self.window.frame.size), NSStringFromSize(NSMakeSize(1480, 900)));
    }
    XCTAssertEqualObjects(NSStringFromSize(self.shelf.frame.size), NSStringFromSize(self.window.frame.size));
    XCTAssertEqualObjects(NSStringFromSize(self.window.contentMinSize), NSStringFromSize(NSMakeSize(1080, 680)));
    XCTAssertTrue(self.window.collectionBehavior & NSWindowCollectionBehaviorFullScreenPrimary);
}

- (void)testTheWindowComesBackWhereItWas {
    [self.window setFrame:NSMakeRect(40, 60, 1200, 700) display:NO];
    [self.window saveFrameUsingName:@"ShelfTest"];
    self.window.frameAutosaveName = @"";

    let other = [[LWShelfWindow alloc] initWithShelf:[[LWShelfView alloc] initWithSource:[LWShelfExample exampleWithSubscriptions:0]] autosaveName:@"ShelfTest"];

    XCTAssertEqualObjects(NSStringFromSize(other.frame.size), NSStringFromSize(NSMakeSize(1200, 700)));
    [other close];
}

- (void)testTheWindowButtonsStandInTheSpineOfTodayAndCanBeClicked {
    [self.window setContentSize:NSMakeSize(1100, 700)];
    NSButton *last = nil;
    for (NSNumber *kind in @[@(NSWindowCloseButton), @(NSWindowMiniaturizeButton), @(NSWindowZoomButton)]) {
        let button = [self.window standardWindowButton:kind.unsignedIntegerValue];
        let place = [button convertRect:button.bounds toView:nil];
        XCTAssertGreaterThanOrEqual(NSMinX(place), 12);
        XCTAssertLessThanOrEqual(NSMaxX(place), 72 - 12);
        XCTAssertEqualWithAccuracy(NSHeight(self.window.frame) - NSMaxY(place), 18, 0.5);
        let hit = [self.window.contentView.superview hitTest:NSMakePoint(NSMidX(place), NSMidY(place))];
        XCTAssertTrue([hit isDescendantOf:button]);
        if (last) XCTAssertEqualWithAccuracy(NSMinX(place) - NSMinX([last convertRect:last.bounds toView:nil]), 17, 0.5, @"The step from one button to the next");
        last = button;
    }
}

/// The spines have different widths, and what is laid out for the width of another one would stand beside the middle.
- (void)testEverythingOnASpineStandsInItsMiddle {
    for (NSNumber *number in @[@(LWShelfPageToday), @(LWShelfPageAllPodcasts), @(LWShelfPageBrowse)]) {
        let page = (LWShelfPage)number.integerValue;
        let spine = [self spineOf:page];
        let middle = LWShelfSpineWidthOfPage(page) / 2;
        for (NSString *state in @[@"closed", @"open"]) {
            if ([state isEqualToString:@"open"]) [self.shelf togglePage:page];
            CALayer *name = [spine valueForKey:@"name"];
            XCTAssertGreaterThan(CGRectGetWidth(name.frame), 0);
            XCTAssertEqualWithAccuracy(CGRectGetMidX(name.frame), middle, 0.5, @"The name on page %@, %@", number, state);
            for (NSView *hotspot in spine.hotspots) XCTAssertEqual(NSMidX(hotspot.frame), middle, @"%@ on page %@, %@", hotspot.accessibilityLabel, number, state);
            XCTAssertEqual(CGRectGetMidX(spine.freeRoom), middle, @"The room for the badge on page %@, %@", number, state);
        }
    }
}

- (void)testTheTopOfTheWindowBelongsToWhatStandsThere {
    let point = NSMakePoint(LWShelfSpineWidth * 1.5, NSHeight(self.window.frame) - 4);
    let hit = [self.window.contentView.superview hitTest:point];
    XCTAssertEqual(hit, [self spineOf:LWShelfPageAllPodcasts].hotspots.firstObject);
    XCTAssertFalse(hit.mouseDownCanMoveWindow);
}

- (void)testOnlyOneSheetIsOpenAtATime {
    let today = [self spineOf:LWShelfPageToday], browse = [self spineOf:LWShelfPageBrowse];
    XCTAssertTrue([today.hotspots.firstObject accessibilityPerformPress]);
    XCTAssertEqual(NSWidth(today.frame), 554);
    XCTAssertTrue(today.hotspots.firstObject.accessibilityExpanded);
    XCTAssertNotNil(today.heading);

    [browse.hotspots.firstObject accessibilityPerformPress];
    XCTAssertEqual(NSWidth(today.frame), 72);
    XCTAssertFalse(today.hotspots.firstObject.accessibilityExpanded);
    XCTAssertNil(today.heading);
    XCTAssertGreaterThan(NSWidth(browse.frame), 600);
}

- (void)testTheFootOfTodayOpensSearchAndSettings {
    let today = [self spineOf:LWShelfPageToday], search = [self spineOf:LWShelfPageSearch], settings = [self spineOf:LWShelfPageSettings];
    [today.hotspots[1] accessibilityPerformPress];
    XCTAssertEqual(NSWidth(search.frame), 758);
    XCTAssertFalse(search.isHidden);

    [today.hotspots[2] accessibilityPerformPress];
    XCTAssertEqual(NSWidth(search.frame), 0);
    XCTAssertEqual(NSWidth(settings.frame), 862);
    [self waitForMotion];
    XCTAssertTrue(search.isHidden);
}

- (void)testAProviderFillsTheSheetAndIsAskedAgainForEveryOpening {
    __block NSUInteger asked = 0;
    __block __weak NSView *last;
    [self.shelf setContentProvider:^NSView *{ asked++; let view = NSView.new; last = view; return view; } forPage:LWShelfPageAllPodcasts];

    @autoreleasepool {
        [self.shelf togglePage:LWShelfPageAllPodcasts];
        XCTAssertEqual(asked, 1U);
        XCTAssertEqual(NSWidth(last.frame), 768);
        [self.shelf togglePage:LWShelfPageAllPodcasts];
        XCTAssertNotNil(last.window);
        [self waitForMotion];
        XCTAssertNil(last.window);
    }
    [self.shelf togglePage:LWShelfPageAllPodcasts];
    XCTAssertEqual(asked, 2U);
}

- (void)testReducedMotionRemovesTheSheetAtOnce {
    self.shelf.prefersNoMotion = YES;
    let content = NSView.new;
    [self.shelf setContentProvider:^NSView *{ return content; } forPage:LWShelfPageAllPodcasts];
    [self.shelf togglePage:LWShelfPageAllPodcasts];
    XCTAssertEqual(content.window, self.window);

    [self.shelf togglePage:LWShelfPageAllPodcasts];
    XCTAssertNil(content.window);
}

- (void)testThePlayerTakesItsRoomAtTheRightEdge {
    let player = NSView.new;
    [self.shelf setPlayer:player width:LWShelfPlayerWidth];
    XCTAssertEqual(NSMaxX(player.frame), NSWidth(self.shelf.bounds));
    XCTAssertEqual(NSWidth(player.frame), LWShelfPlayerWidth);

    [self.shelf setPlayer:nil width:0];
    XCTAssertNil(player.superview);
}

- (void)testTheWindowAsksAboutKeysBeforeAnyView {
    let stage = [[LWShelfStage alloc] initWithSize:CGSizeMake(1080, 680) subscriptions:3 dark:NO];
    let asked = [NSMutableArray<NSString *> new];
    stage.window.keyFilter = ^BOOL(NSEvent *event, BOOL isLeft) {
        [asked addObject:isLeft ? [event.characters stringByAppendingString:@" left"] : event.characters];
        return isLeft || [event.characters isEqualToString:@"\x1b"];
    };
    [stage.shelf togglePage:LWShelfPageToday];
    for (NSString *key in @[@"\x1b", @"x"]) {
        [stage.window sendEvent:[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:0 timestamp:0
                                             windowNumber:stage.window.windowNumber context:nil characters:key
                              charactersIgnoringModifiers:key isARepeat:NO keyCode:0]];
    }
    XCTAssertEqualObjects(asked, (@[@"\x1b", @"x", @"x left"]));
    XCTAssertEqual(stage.shelf.state.openPage, LWShelfPageToday, @"The shelf must not see a key that was used");
    [stage close];
}

- (void)testTheShelfTellsWhatTheListenerOpens {
    let stage = [[LWShelfStage alloc] initWithSize:CGSizeMake(1080, 680) subscriptions:3 dark:NO];
    __block NSUInteger opened = 0;
    stage.shelf.didOpen = ^{ opened++; };
    [stage.shelf togglePage:LWShelfPageToday];
    XCTAssertEqual(opened, 1U);
    [stage.shelf togglePage:LWShelfPageToday];
    XCTAssertEqual(opened, 1U, @"Closing opens nothing");
    [stage.shelf toggleBook:stage.example.podcasts.firstObject.identifier];
    XCTAssertEqual(opened, 2U);
    [stage close];
}

@end
