//
//  LWMacAirPlaySearchTests.m
//  What a click on the AirPlay button does before, during and after the local network question.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <XCTest/XCTest.h>

#import "LWPrivateInterfaces.h"
#import "LWAirPlayBrowser.h"
#import "LWAirPlayReceiver.h"
#import "LWAirPlaySpeakerSearch.h"
#import "LWPlayerAirPlayControl.h"
#import "LWPlayerAirPlayPopoverController.h"

/// Reports only what a test tells it to. No network access takes place.
@interface LWSilentBrowser : LWAirPlayBrowser
/// Counts both ends of a search.
@property (nonatomic) NSUInteger starts, stops;
/// Reason that `problem` returns, initially none.
@property (nonatomic) LWAirPlayBrowserProblem refusal;
@end

@implementation LWSilentBrowser
- (void)start { self.starts++; }
- (void)stop { self.stops++; }
- (LWAirPlayBrowserProblem)problem { return self.refusal; }
/// Delivers a complete set as the package does.
- (void)report:(NSArray<LWAirPlayReceiver *> *)receivers { if (self.receiversChangedHandler) self.receiversChangedHandler(receivers); }
/// Delivers the refusal macOS sends once its question is answered.
- (void)refuse {
    self.refusal = LWAirPlayBrowserProblemDenied;
    [self report:@[]];
}
@end

/// Trigger the end of the wait without waiting for it.
@interface LWAirPlaySpeakerSearch (MacFixture)
- (void)patienceEnded;
@end

/// Reach what `LWPlayerAirPlayControl.m` keeps to itself.
@interface LWPlayerAirPlayControl (MacFixture) <NSPopoverDelegate>
@property (nonatomic, readonly) LWAirPlaySpeakerSearch *search;
@property (nonatomic, readonly) LWPlayerAirPlayPopoverController *popoverController;
- (LWAirPlayBrowser *)makeBrowser;
- (BOOL)isApplicationActive;
- (void)presentPopover;
- (void)openURL:(NSURL *)url;
@end

/// Reach the notice in `LWPlayerAirPlayPopoverController.m`.
@interface LWPlayerAirPlayPopoverController (MacFixture)
@property (nonatomic, readonly) NSView *accessNotice;
@property (nonatomic, readonly) NSButton *settingsButton;
@end

/// The real button without a network, a visible popover or System Settings.
@interface LWSilentAirPlayControl : LWPlayerAirPlayControl
@property (nonatomic, strong) NSMutableArray<LWSilentBrowser *> *browsers;
/// Whether another app or a system dialog is in front.
@property (nonatomic) BOOL inBackground;
@property (nonatomic) NSUInteger presentations;
@property (nonatomic, strong) NSURL *openedURL;
@end

@implementation LWSilentAirPlayControl
- (LWAirPlayBrowser *)makeBrowser {
    if (!self.browsers) self.browsers = NSMutableArray.new;
    [self.browsers addObject:LWSilentBrowser.new];
    return self.browsers.lastObject;
}
- (BOOL)isApplicationActive { return !self.inBackground; }
- (void)presentPopover { self.presentations++; }
- (void)openURL:(NSURL *)url { self.openedURL = url; }
@end

@interface LWMacAirPlaySearchTests : XCTestCase
@property (nonatomic, strong) LWSilentAirPlayControl *control;
/// Never ordered in.
@property (nonatomic, strong) NSWindow *window;
@property (nonatomic, strong) LWAirPlayReceiver *kitchen;
@end

@implementation LWMacAirPlaySearchTests

- (void)setUp {
    (void)NSApplication.sharedApplication;
    self.control = [LWSilentAirPlayControl buttonWithSize:NSMakeSize(24, 24) actionHandler:nil];
    self.window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 100, 100) styleMask:NSWindowStyleMaskBorderless
                                                backing:NSBackingStoreBuffered defer:YES];
    self.window.releasedWhenClosed = NO;
    [self.window.contentView addSubview:self.control];
    self.kitchen = [[LWAirPlayReceiver alloc] initWithIdentifier:@"kitchen" name:@"Kitchen" host:@"test.invalid" port:7000
                                                           model:@"One" manufacturer:@"Sonos"];
}

- (void)click { self.control.actionHandler(self.control); }

- (void)returnToFront {
    self.control.inBackground = NO;
    [NSNotificationCenter.defaultCenter postNotificationName:NSApplicationDidBecomeActiveNotification object:nil];
}

- (void)closePopover {
    [self.control popoverWillClose:[NSNotification notificationWithName:NSPopoverWillCloseNotification object:nil]];
}

- (void)testNothingIsSearchedBeforeTheFirstClick {
    self.control.chosenReceivers = @[self.kitchen];
    self.control.speakerVolumes = @{ @"kitchen": @0.5 };
    XCTAssertEqual(self.control.browsers.count, 0);
    [self click];
    XCTAssertEqual(self.control.browsers.count, 1);
    XCTAssertEqual(self.control.browsers.firstObject.starts, 1);
}

- (void)testThePopoverWaitsForTheFirstSpeaker {
    [self click];
    XCTAssertEqual(self.control.presentations, 0);
    [self.control.browsers.firstObject report:@[self.kitchen]];
    XCTAssertEqual(self.control.presentations, 1);
    [self.control.browsers.firstObject report:@[]];
    XCTAssertEqual(self.control.presentations, 1);
}

- (void)testAQuietNetworkOpensThePopoverAfterAShortWait {
    [self click];
    let opened = [self expectationForPredicate:[NSPredicate predicateWithFormat:@"presentations == 1"] evaluatedWithObject:self.control handler:nil];
    [self waitForExpectations:@[opened] timeout:5];
    XCTAssertEqual(self.control.search.state, LWAirPlaySearchEmpty);
    XCTAssertFalse(self.control.popoverController.accessDenied);
}

- (void)testASecondClickKeepsTheRunningSearch {
    [self click];
    [self click];
    XCTAssertEqual(self.control.browsers.count, 1);
    XCTAssertEqual(self.control.browsers.firstObject.starts, 1);
    XCTAssertEqual(self.control.browsers.firstObject.stops, 0);
}

- (void)testThePopoverStaysClosedBehindTheSystemDialog {
    [self click];
    self.control.inBackground = YES;
    [self.control.search patienceEnded];
    XCTAssertEqual(self.control.presentations, 0);
    [self returnToFront];
    XCTAssertEqual(self.control.presentations, 0, @"speakers get another moment once the question is answered");
    [self.control.browsers.firstObject report:@[self.kitchen]];
    XCTAssertEqual(self.control.presentations, 1);
    XCTAssertEqual(self.control.browsers.count, 1);
}

- (void)testAnAnswerFromBehindTheDialogOpensThePopoverInFront {
    [self click];
    self.control.inBackground = YES;
    [self.control.browsers.firstObject refuse];
    XCTAssertEqual(self.control.presentations, 0);
    [self returnToFront];
    XCTAssertEqual(self.control.presentations, 1);
    XCTAssertTrue(self.control.popoverController.accessDenied);
    [self returnToFront];
    XCTAssertEqual(self.control.presentations, 1);
}

- (void)testARefusalShowsTheNoticeAndLeadsToSystemSettings {
    [self click];
    [self.control.browsers.firstObject refuse];
    XCTAssertEqual(self.control.presentations, 1);
    let popover = self.control.popoverController;
    let quietHeight = LWPlayerAirPlayPopoverController.new.view.fittingSize.height;
    XCTAssertFalse(popover.accessNotice.hidden);
    XCTAssertGreaterThan(popover.view.fittingSize.height, quietHeight + 60);
    [popover.settingsButton performClick:nil];
    XCTAssertEqualObjects(self.control.openedURL.absoluteString,
                          @"x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_LocalNetwork");
}

- (void)testGrantedAccessWorksOnTheNextClick {
    [self click];
    [self.control.browsers.firstObject refuse];
    (void)self.control.popoverController.view;
    XCTAssertFalse(self.control.popoverController.accessNotice.hidden);
    [self closePopover];
    XCTAssertGreaterThan(self.control.browsers.firstObject.stops, 0);
    [self click];
    XCTAssertEqual(self.control.browsers.count, 2);
    [self.control.browsers.lastObject report:@[self.kitchen]];
    XCTAssertEqual(self.control.presentations, 2);
    XCTAssertFalse(self.control.popoverController.accessDenied);
    XCTAssertTrue(self.control.popoverController.accessNotice.hidden);
}

- (void)testAccessWithdrawnWhileOpenShowsTheNotice {
    [self click];
    [self.control.browsers.firstObject report:@[self.kitchen]];
    (void)self.control.popoverController.view;
    [self.control.browsers.firstObject refuse];
    XCTAssertFalse(self.control.popoverController.accessNotice.hidden);
    XCTAssertEqual(self.control.presentations, 1);
}

- (void)testAPlayerThatDisappearsEndsTheWait {
    [self click];
    [self.control removeFromSuperview];
    XCTAssertEqual(self.control.search.state, LWAirPlaySearchIdle);
    XCTAssertGreaterThan(self.control.browsers.firstObject.stops, 0);
    XCTAssertEqual(self.control.presentations, 0);
}

@end
