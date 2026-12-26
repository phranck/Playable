//
//  LWShelfDragTests.m
//  Dragging moves the window from everywhere, and nothing else happens.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <XCTest/XCTest.h>
#import "LWAirPlaySpeakerSearch.h"
#import "LWInputField.h"
#import "LWLevelControl.h"
#import "LWLiveCard.h"
#import "LWShelfLayout.h"
#import "LWShelfPlayer.h"
#import "LWShelfPlayerFixture.h"
#import "LWShelfPlayerView.h"
#import "LWShelfSettings.h"
#import "LWShelfSound.h"
#import "LWShelfStage.h"
#import "LWUserManager.h"
#import "Macros.h"
#import "NSView+WindowDrag.h"

/// Notes what reaches it. In an inactive app the system keeps the first press from it.
@interface LWPressedView : NSView
@property (nonatomic) NSUInteger presses, releases;
@end

@implementation LWPressedView
- (void)mouseDown:(NSEvent *)event { self.presses++; }
- (void)pressBecameWindowDrag { self.releases++; }
@end

@interface LWShelfDragTests : XCTestCase
@property (nonatomic, strong) LWShelfStage *stage;
@end

@implementation LWShelfDragTests

- (void)setUp {
    self.stage = [[LWShelfStage alloc] initWithSize:CGSizeMake(1480, 900) example:[LWShelfExample exampleWithSubscriptions:12 others:9] dark:NO];
    self.stage.shelf.prefersNoMotion = YES;
}

- (void)tearDown {
    [self.stage close];
    self.stage = nil;
    [NSUserDefaults.standardUserDefaults removePersistentDomainForName:self.className];
}

// MARK: - Places

- (NSView *)viewAt:(NSPoint)point { return [self.stage.shelf.superview hitTest:point]; }

- (NSPoint)middleOf:(NSView *)view { return [view convertPoint:NSMakePoint(NSMidX(view.bounds), NSMidY(view.bounds)) toView:nil]; }

- (void)openPage:(LWShelfPage)page {
    [self.stage.shelf togglePage:page];
    [self.stage wait:0.6];
}

- (void)openSettings {
    let defaults = [[NSUserDefaults alloc] initWithSuiteName:self.className];
    let settings = [[LWShelfSettings alloc] initWithDefaults:defaults system:LWSettingsSystem.new users:LWUserManager.sharedManager];
    [self.stage.shelf setContentProvider:^{ return [settings makeView]; } forPage:LWShelfPageSettings];
    [self openPage:LWShelfPageSettings];
}

/// Everything a press could change.
- (NSString *)situation {
    let state = self.stage.shelf.state;
    return [NSString stringWithFormat:@"page %ld, book %@, requests %@", (long)state.openPage, state.openBook.identifier, self.stage.example.requests];
}

/// Whether dragging already means something where a press lands.
- (BOOL)isException:(NSView *)hit {
    for (NSView *view = hit; view; view = view.superview) {
        for (Class kind in @[NSScroller.class, NSTextView.class, LWInputField.class, LWLevelControl.class]) if ([view isKindOfClass:kind]) return YES;
        if ([view isKindOfClass:NSTextField.class] && ((NSTextField *)view).isSelectable) return YES;
    }
    return NO;
}

/// Drags from a grid over the whole window, below the window buttons and away from the edges.
- (void)dragFromEverywhereIn:(NSString *)place {
    let before = self.situation;
    NSUInteger tried = 0, moved = 0;
    for (CGFloat y = 20; y < 850; y += 45) {
        for (CGFloat x = 20; x < 1470; x += 45) {
            let point = NSMakePoint(x, y);
            let hit = [self viewAt:point];
            if ([self isException:hit]) continue;

            let drags = self.stage.drags.count;
            [self.stage dragFrom:point];
            tried++;
            if (self.stage.drags.count == drags + 1) moved++;
            else XCTFail(@"%@: %@ at %@ moved the window %lu times", place, hit.className, NSStringFromPoint(point), self.stage.drags.count - drags);
            if (![self.situation isEqualToString:before]) {
                XCTFail(@"%@: %@ at %@ changed %@ to %@", place, hit.className, NSStringFromPoint(point), before, self.situation);
                return;
            }
        }
    }
    XCTAssertGreaterThan(tried, 500U, @"%@", place);
    XCTAssertEqual(moved, tried, @"%@", place);
}

// MARK: - It moves the window

- (void)testEveryHeightOfTheFixedSpinesMovesTheWindow {
    // The app exchanges the shelf after a change of the language, and the title bar must not cover the new one.
    let shelf = self.stage.shelf;
    self.stage.window.contentView = NSView.new;
    self.stage.window.contentView = shelf;
    [self.stage wait:0.2];
    for (NSUInteger spine = 0; spine < 3; spine++) {
        for (CGFloat y = 20; y < 865; y += 20) {
            let before = self.stage.drags.count;
            [self.stage dragFrom:NSMakePoint(LWShelfSpineWidth * (spine + 0.5) - 5, y)];
            XCTAssertEqual(self.stage.drags.count, before + 1, @"Spine %lu, %.0f points above the foot", spine, y);
        }
    }
    XCTAssertEqual(self.stage.shelf.state.openPage, LWShelfPageNone);
}

- (void)testTheShelfMovesTheWindow { [self dragFromEverywhereIn:@"The shelf"]; }

- (void)testEveryPageMovesTheWindow {
    for (NSNumber *page in @[@(LWShelfPageToday), @(LWShelfPageAllPodcasts), @(LWShelfPageBrowse), @(LWShelfPageSearch)]) {
        [self openPage:page.integerValue];
        [self dragFromEverywhereIn:[NSString stringWithFormat:@"Page %@", page]];
    }
}

- (void)testTheSettingsMoveTheWindow {
    [self openSettings];
    [self dragFromEverywhereIn:@"The settings"];
}

- (void)testAnOpenBookMovesTheWindow {
    [self.stage.shelf toggleBook:@"p4"];
    [self.stage wait:1];
    XCTAssertTrue(self.stage.booksOutside.lastObject.isStanding);
    [self dragFromEverywhereIn:@"A book"];
}

- (void)testTheMoveStartsFromThePressAndOnlyBeyondAClick {
    let point = [self middleOf:[self.stage spineOf:@"p4"].spine];
    [self.stage send:NSEventTypeLeftMouseDown at:point];
    [self.stage send:NSEventTypeLeftMouseDragged at:NSMakePoint(point.x + 2, point.y + 2)];
    XCTAssertEqual(self.stage.drags.count, 0U);
    [self.stage send:NSEventTypeLeftMouseDragged at:NSMakePoint(point.x, point.y - 4)];
    XCTAssertEqual(self.stage.drags.count, 1U);
    XCTAssertEqual(self.stage.drags.firstObject.type, NSEventTypeLeftMouseDown);
    XCTAssertTrue(NSEqualPoints(self.stage.drags.firstObject.locationInWindow, point));
}

- (void)testTheFirstDragWorksInAnAppBehindAnother {
    let window = self.stage.window;
    [window setValue:@YES forKey:@"pretendsToWaitBehind"];
    let view = LWPressedView.new;
    [self putOnShelf:view];
    [self.stage clickAt:[self middleOf:view]];
    XCTAssertFalse(NSApp.isActive);
    XCTAssertFalse(window.isKeyWindow);
    XCTAssertEqual(view.presses, 0U, @"The system keeps the first press from the view");

    XCTAssertEqual([self drags:view], 1U);
    let hotspot = [self.stage spineOf:@"p4"].spine;
    let before = self.situation;
    XCTAssertEqual([self drags:hotspot], 1U);
    XCTAssertFalse(window.isKeyWindow);
    XCTAssertEqualObjects(self.situation, before);
}

- (void)testAMovementAfterTheButtonCameUpMovesNothing {
    let point = [self middleOf:[self.stage spineOf:@"p4"].spine];
    [self.stage clickAt:point];
    [self.stage send:NSEventTypeLeftMouseDragged at:NSMakePoint(point.x + 9, point.y)];
    XCTAssertEqual(self.stage.drags.count, 0U);
}

- (void)testAViewTakenAwayDuringThePressComesBackToRest {
    let view = LWPressedView.new;
    [self putOnShelf:view];
    let point = [self middleOf:view];
    [self.stage send:NSEventTypeLeftMouseDown at:point];
    [view removeFromSuperview];
    [self.stage send:NSEventTypeLeftMouseDragged at:NSMakePoint(point.x + 9, point.y)];
    XCTAssertEqual(view.releases, 1U);
    XCTAssertEqual(self.stage.drags.count, 1U);
}

/// A window that comes to the front ends the drag of whoever moves another one at this Mac.
- (void)testAPressInATestLeavesTheOrderOfTheWindowsAlone {
    let front = [[NSWindow alloc] initWithContentRect:NSMakeRect(-9000, 0, 100, 100) styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:NO];
    front.releasedWhenClosed = NO;
    [front orderBack:nil];
    [self.stage.window orderBack:nil];
    let order = ^{
        let numbers = [NSWindow windowNumbersWithOptions:0];
        return [numbers indexOfObject:@(front.windowNumber)] < [numbers indexOfObject:@(self.stage.window.windowNumber)];
    };
    [self.stage wait:0.2];
    XCTAssertTrue(order());
    [self.stage clickAt:self.stage.freePoint];
    [self.stage wait:0.2];
    XCTAssertTrue(order());
    [self.stage.window makeKeyAndOrderFront:nil];
    [self.stage wait:0.2];
    XCTAssertTrue(order(), @"Showing the window as the app does");
    [front close];
}

- (void)testInFullScreenNothingMovesAndNothingHappens {
    let window = self.stage.window;
    [window setValue:@YES forKey:@"pretendsToFillTheScreen"];
    let before = self.situation;
    [self.stage dragFrom:[self middleOf:[self.stage spineOf:@"p4"].spine]];
    XCTAssertEqual(self.stage.drags.count, 0U);
    XCTAssertEqualObjects(self.situation, before);
}

// MARK: - Nothing else happens

- (void)testAPressedButtonComesBackToRestAndStaysThere {
    [self openPage:LWShelfPageToday];
    LWLiveCard *card = [self.stage viewsOfClass:LWLiveCard.class in:self.stage.sheet].firstObject;
    let looks = [NSMutableArray<NSNumber *> new];
    let look = card.hotspot.look;
    card.hotspot.look = ^(BOOL over, BOOL down) {
        [looks addObject:@(down)];
        if (look) look(over, down);
    };
    let point = [self middleOf:card.hotspot];
    [self.stage send:NSEventTypeLeftMouseDown at:point];
    XCTAssertEqualObjects(looks.lastObject, @YES);
    [self.stage send:NSEventTypeLeftMouseDragged at:NSMakePoint(point.x + 5, point.y)];
    XCTAssertEqualObjects(looks.lastObject, @NO);
    // Back where it began, it still is no click.
    [self.stage send:NSEventTypeLeftMouseDragged at:point];
    [self.stage send:NSEventTypeLeftMouseUp at:point];
    XCTAssertEqualObjects(looks.lastObject, @NO);
    XCTAssertEqual(self.stage.example.requests.count, 0U);
}

- (void)testAClickStaysAClick {
    [self openPage:LWShelfPageToday];
    LWLiveCard *card = [self.stage viewsOfClass:LWLiveCard.class in:self.stage.sheet].firstObject;
    let listen = [@"listen " stringByAppendingString:card.podcast.identifier];
    [self.stage clickAt:[self middleOf:card.hotspot]];
    XCTAssertEqualObjects(self.stage.example.requests, @[listen]);
    XCTAssertEqual(self.stage.drags.count, 0U);
}

- (void)testTheShelfClosesWhenTheButtonComesUp {
    [self.stage.shelf toggleBook:@"p4"];
    [self.stage wait:1];
    let point = self.stage.freePoint;
    [self.stage send:NSEventTypeLeftMouseDown at:point];
    XCTAssertNotNil(self.stage.shelf.state.openBook);
    [self.stage send:NSEventTypeLeftMouseUp at:point];
    XCTAssertNil(self.stage.shelf.state.openBook);
}

- (void)testAPageDoesNotCloseWhereNothingCanBePressed {
    [self openSettings];
    [self.stage clickAt:NSMakePoint(700, 14)];
    XCTAssertEqual(self.stage.shelf.state.openPage, LWShelfPageSettings);
}

// MARK: - Where dragging already means something

- (void)putOnShelf:(NSView *)view {
    view.frame = NSMakeRect(700, 300, 300, NSHeight(view.frame) ?: 44);
    [self.stage.shelf addSubview:view];
}

/// Presses and drags whilst the end of the drag already waits, because the system follows some presses by itself.
- (NSUInteger)drags:(NSView *)view {
    let point = [self middleOf:view];
    let before = self.stage.drags.count;
    [NSApp postEvent:[self.stage event:NSEventTypeLeftMouseUp at:NSMakePoint(point.x + 9, point.y)] atStart:NO];
    [self.stage dragFrom:point];
    return self.stage.drags.count - before;
}

- (void)testALevelFollowsThePointer {
    let level = [[LWLevelControl alloc] initWithName:@"Volume"];
    [self putOnShelf:level];
    XCTAssertEqual([self drags:level], 0U);
    XCTAssertEqualWithAccuracy(level.level, 0.53, 0.001);
    level.enabled = NO;
    XCTAssertEqual([self drags:level], 1U, @"It has no use for the drag");
}

- (void)testTextCanBeSelected {
    let field = [[LWInputField alloc] initWithName:@"Name" kind:LWInputKindEmail];
    [self putOnShelf:field];
    XCTAssertEqual([self drags:field], 0U);
    let edge = [field convertPoint:NSMakePoint(4, 4) toView:nil];
    [self.stage dragFrom:edge];
    XCTAssertEqual(self.stage.drags.count, 0U, @"The ground of the field belongs to it");
    [field removeFromSuperview];

    let text = [[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, 300, 60)];
    text.string = @"Playable";
    [self putOnShelf:text];
    XCTAssertEqual([self drags:text], 0U);
    text.selectable = NO;
    XCTAssertEqual([self drags:text], 1U);
    [text removeFromSuperview];

    let label = [NSTextField labelWithString:@"Playable"];
    [self putOnShelf:label];
    XCTAssertEqual([self drags:label], 1U);
    label.selectable = YES;
    XCTAssertEqual([self drags:label], 0U);
}

- (void)testAScrollBarScrolls {
    let scroller = [[NSScroller alloc] initWithFrame:NSMakeRect(0, 0, 300, 16)];
    scroller.enabled = YES;
    scroller.knobProportion = 0.5;
    [self putOnShelf:scroller];
    XCTAssertEqual([self drags:scroller], 0U);
}

- (void)testTheWindowButtonsStayButtons {
    let button = [self.stage.window standardWindowButton:NSWindowZoomButton];
    button.enabled = NO;
    XCTAssertEqual([self drags:button], 0U);
}

// MARK: - The player

- (void)testThePlayerAndItsSoundPageMoveTheWindow {
    let defaults = [[NSUserDefaults alloc] initWithSuiteName:self.className];
    let transport = LWQuietPlayer.new;
    let player = [[LWShelfPlayer alloc] initWithPlayer:transport clock:^{ return CACurrentMediaTime(); }];
    let search = [[LWAirPlaySpeakerSearch alloc] initWithPatience:1 browserFactory:^{ return LWQuietBrowser.new; }];
    let sound = [[LWShelfSound alloc] initWithPlayer:transport search:search defaults:defaults];
    let view = [[LWShelfPlayerView alloc] initWithShelf:self.stage.shelf player:player sound:sound defaults:defaults];
    [transport setupPlayerWithChannel:LWQuietPodcast(@"Freak Show")];
    [transport.lastStream arrive];
    [self.stage wait:0.6];

    let situation = ^{ return [NSString stringWithFormat:@"%ld %.0f", (long)player.state.sound, NSWidth(view.frame)]; };
    for (NSUInteger form = 0; form < 3; form++) {
        let before = situation();
        XCTAssertGreaterThan(NSWidth(view.frame), 100);
        [self dragFromEverywhereIn:[NSString stringWithFormat:@"Player %lu", form]];
        XCTAssertEqualObjects(situation(), before);
        if (form == 0) [view togglePlayerSize:nil];
        else if (form == 1) [view togglePlayerSoundPage:nil];
        [self.stage wait:0.6];
    }
    [player stop];
}

@end
