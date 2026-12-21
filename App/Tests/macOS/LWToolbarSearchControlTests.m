//
//  LWToolbarSearchControlTests.m
//  The search field's clear button: when it shows, where it stands, and what a click does.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <XCTest/XCTest.h>

#import "LWPrivateInterfaces.h"

/// Records what the search field tells its delegate, which is how the grid learns the search changed.
@interface LWSearchFieldDelegateSpy : NSObject <NSTextFieldDelegate>
@property (nonatomic, copy) NSString *lastReportedText;
@end

@implementation LWSearchFieldDelegateSpy
- (void)controlTextDidChange:(NSNotification *)note {
    self.lastReportedText = ((NSTextField *)note.object).stringValue;
}
@end

/**
 The clear button against a search control standing in a window of its own.

 A click that left the grid filtered would look like a click that did nothing, and a click that took
 the caret away would close the search under the person typing, so both are checked here rather than
 left to be seen.
 */
@interface LWToolbarSearchControlTests : XCTestCase
@property (nonatomic, strong) NSWindow *window;
@property (nonatomic, strong) LWToolbarSearchControl *control;
@property (nonatomic, strong) LWSearchFieldDelegateSpy *spy;
@end

@implementation LWToolbarSearchControlTests

/// How far in from the right end the mark stands, the same as the magnifying glass from the left.
static const CGFloat kExpectedClearInset = 10.0;

/// How wide the round mark is drawn, which is how wide NSSearchField draws its own.
static const CGFloat kExpectedClearInkWidth = 13.0;

- (void)setUp {
    [super setUp];

    self.window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 300, 60)
                                              styleMask:NSWindowStyleMaskTitled
                                                backing:NSBackingStoreBuffered
                                                  defer:NO];

    // Held by the test, so closing it must not release it a second time.
    self.window.releasedWhenClosed = NO;
    self.control = [NSClassFromString(@"LWToolbarSearchControl") new];
    self.spy = LWSearchFieldDelegateSpy.new;
    self.control.textField.delegate = self.spy;

    [self.window.contentView addSubview:self.control];
    [self.control setOpen:YES animated:NO];
    [self.window.contentView layoutSubtreeIfNeeded];
    [self.window makeFirstResponder:self.control.textField];
}

- (void)tearDown {
    [self.window close];
    self.window = nil;
    [super tearDown];
}

// Typed through the field editor, which is how a keystroke arrives and what posts the change.
- (void)type:(NSString *)text {
    [(NSTextView *)self.control.textField.currentEditor insertText:text replacementRange:NSMakeRange(NSNotFound, 0)];
    [self.control layoutSubtreeIfNeeded];
}

- (void)testTheClearButtonShowsOnlyWhileTheFieldHoldsText {
    XCTAssertTrue(self.control.clearButton.hidden, @"an empty field offers something to clear");

    [self type:@"Blather"];
    XCTAssertFalse(self.control.clearButton.hidden, @"typed text has no clear button");

    [self.control setOpen:NO animated:NO];
    XCTAssertTrue(self.control.clearButton.hidden, @"the button outlives the field it belongs to");
}

- (void)testClickingItEmptiesTheFieldTellsTheGridAndKeepsTheCaret {
    [self type:@"Blather"];

    [self.control.clearButton performClick:nil];

    XCTAssertEqualObjects(self.control.textField.stringValue, @"");
    XCTAssertEqualObjects(self.spy.lastReportedText, @"", @"the grid was not told the search is empty");
    XCTAssertNotNil(self.control.textField.currentEditor, @"the caret left the field");
    XCTAssertTrue(self.control.clearButton.hidden, @"the button stays after there is nothing to clear");
}

- (void)testTheMarkStandsWhereTheMagnifyingGlassDoesAndTheTextStopsBeforeIt {
    [self type:@"Blather"];

    let clearFrame = self.control.clearButton.frame;
    let markRightEdge = NSMidX(clearFrame) + kExpectedClearInkWidth / 2;
    let markLeftEdge = NSMidX(clearFrame) - kExpectedClearInkWidth / 2;

    XCTAssertEqualWithAccuracy(NSMaxX(self.control.bounds) - markRightEdge, kExpectedClearInset, 0.5);
    XCTAssertEqualWithAccuracy(NSMidY(clearFrame), NSMidY(self.control.bounds), 0.5);
    XCTAssertLessThanOrEqual(NSMaxX(self.control.textField.frame), markLeftEdge, @"the text runs under the mark");
}

@end
