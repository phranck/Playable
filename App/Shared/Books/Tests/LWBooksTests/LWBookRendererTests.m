//
//  LWBookRendererTests.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

@import LWBooks;
@import XCTest;

static const CGSize kSpine = {52, 560};
static const CGSize kFront = {403, 560};

@interface LWBookRendererTests : XCTestCase
@end

@implementation LWBookRendererTests

/// A cover with a different color in every corner, so that a mirrored or turned one is noticed.
static CGImageRef Cover(void) CF_RETURNS_RETAINED {
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef context = CGBitmapContextCreate(NULL, 400, 400, 8, 0, space, (CGBitmapInfo)kCGImageAlphaPremultipliedFirst);
    const CGFloat colors[4][3] = {{1, 0, 0}, {0, 1, 0}, {0, 0, 1}, {1, 1, 0}};
    for (int i = 0; i < 4; i++) {
        CGContextSetRGBFillColor(context, colors[i][0], colors[i][1], colors[i][2], 1);
        CGContextFillRect(context, CGRectMake(i % 2 * 200, i / 2 * 200, 200, 200));
    }
    CGImageRef image = CGBitmapContextCreateImage(context);
    CGContextRelease(context);
    CGColorSpaceRelease(space);
    return image;
}

static LWBook *Book(int binding) {
    LWBook *book = [LWBook new];
    book.identifier = @"917393e3-1b1e-5cef-ace4-edaa54e1f810";
    book.title = @"Kunst der Unvernunft";
    book.text = @"Hier steht, worum es in diesem Podcast geht.";
    book.groundColor = 0x7B8D53;
    book.inkColor = 0xFFFFFF;
    book.binding = binding;
    CGImageRef cover = Cover();
    book.cover = cover;
    CGImageRelease(cover);
    return book;
}

- (id)spineOf:(LWBook *)book size:(CGSize)size {
    XCTestExpectation *painted = [self expectationWithDescription:@"spine"];
    __block id result = nil;
    [LWBookRenderer.sharedRenderer paintSpineOfBook:book size:size scale:2 completion:^(id image) {
        XCTAssertTrue(NSThread.isMainThread);
        result = image;
        [painted fulfill];
    }];
    [self waitForExpectations:@[painted] timeout:10];
    return result;
}

- (LWBookFront *)frontOf:(LWBook *)book {
    XCTestExpectation *painted = [self expectationWithDescription:@"front"];
    __block LWBookFront *result = nil;
    [LWBookRenderer.sharedRenderer paintFrontOfBook:book size:kFront scale:2 buttonTitles:@[@[@"Listen", @"Pause"], @[@"Subscribe", @"Subscribed"]]
                                         completion:^(LWBookFront *front) { result = front; [painted fulfill]; }];
    [self waitForExpectations:@[painted] timeout:10];
    return result;
}

static NSData *Pixels(id image) {
    return CFBridgingRelease(CGDataProviderCopyData(CGImageGetDataProvider((__bridge CGImageRef)image)));
}

- (void)testASpineHasTheRequestedSizeInPixels {
    CGImageRef image = (__bridge CGImageRef)[self spineOf:Book(0) size:kSpine];
    XCTAssertEqual(CGImageGetWidth(image), 104);
    XCTAssertEqual(CGImageGetHeight(image), 1120);
}

- (void)testTheSameBookLooksTheSameEveryTime {
    XCTAssertEqualObjects(Pixels([self spineOf:Book(8) size:kSpine]), Pixels([self spineOf:Book(8) size:kSpine]));
}

- (void)testAnAssignedBindingReplacesTheOneOfThePermanentID {
    XCTAssertNotEqualObjects(Pixels([self spineOf:Book(3) size:kSpine]), Pixels([self spineOf:Book(8) size:kSpine]));
}

- (void)testABindingThatDoesNotExistFallsBackToThePermanentID {
    XCTAssertEqualObjects(Pixels([self spineOf:Book(BOOK_BINDINGS + 1) size:kSpine]), Pixels([self spineOf:Book(0) size:kSpine]));
}

- (void)testThePermanentIDChoosesTheBindingForever {
    XCTAssertEqual(book_binding("1"), 25);
    XCTAssertEqual(book_binding("917393e3-1b1e-5cef-ace4-edaa54e1f810"), 11);
}

- (void)testABookWithoutACoverIsStillPainted {
    LWBook *book = Book(3);
    book.cover = nil;
    XCTAssertNotNil([self spineOf:book size:kSpine]);
    XCTAssertNotNil([self frontOf:book]);
}

- (void)testAnImpossibleSizeDeliversNothing {
    XCTAssertNil([self spineOf:Book(0) size:CGSizeZero]);
    XCTAssertNil([self spineOf:Book(0) size:CGSizeMake(NAN, 560)]);
}

- (void)testAFrontKeepsEverythingRightOfTheFoldAndInsideTheBook {
    LWBookFront *front = [self frontOf:Book(8)];
    XCTAssertEqual(front.buttons.count, 2);
    for (LWBookButton *button in front.buttons) {
        XCTAssertGreaterThanOrEqual(CGRectGetMinX(button.frame), 34);
        XCTAssertLessThanOrEqual(CGRectGetMaxX(button.frame), kFront.width);
        XCTAssertLessThanOrEqual(CGRectGetMaxY(button.frame), kFront.height);
        XCTAssertEqual(button.labels.count, 2);
        XCTAssertEqual(CGImageGetWidth((__bridge CGImageRef)button.labels[0]), (size_t)(button.frame.size.width * 2));
    }
    XCTAssertGreaterThanOrEqual(front.layout.text.x, 34);
}

- (void)testTheRendererKeepsItsOwnCopyOfABook {
    LWBook *book = Book(8);
    NSData *expected = Pixels([self spineOf:book size:kSpine]);
    XCTestExpectation *painted = [self expectationWithDescription:@"spine"];
    [LWBookRenderer.sharedRenderer paintSpineOfBook:book size:kSpine scale:2 completion:^(id image) {
        XCTAssertEqualObjects(Pixels(image), expected);
        [painted fulfill];
    }];
    book.title = @"Something else";
    [self waitForExpectations:@[painted] timeout:10];
}

// MARK: - Notes and Broadcasts

/// Whether two spines differ in a band of rows, given in points from the top.
static BOOL Differ(id first, id second, CGFloat from, CGFloat to) {
    NSData *a = Pixels(first), *b = Pixels(second);
    const size_t row = CGImageGetBytesPerRow((__bridge CGImageRef)first);
    const NSRange range = NSMakeRange((NSUInteger)(from * 2) * row, (NSUInteger)((to - from) * 2) * row);
    return ![[a subdataWithRange:range] isEqualToData:[b subdataWithRange:range]];
}

- (void)testANoteIsPrintedBesideTheTitle {
    for (NSNumber *binding in @[@3, @8, @13]) {
        LWBook *noted = Book(binding.intValue);
        noted.note = @"Live seit 34 Min.";
        XCTAssertTrue(Differ([self spineOf:Book(binding.intValue) size:kSpine], [self spineOf:noted size:kSpine], 0, 400));
    }
}

- (void)testALiveBookIsLetteredLarger {
    LWBook *live = Book(8);
    live.live = YES;
    const CGSize wide = {134, 560};
    XCTAssertTrue(Differ([self spineOf:Book(8) size:wide], [self spineOf:live size:wide], 0, 300));
}

- (void)testNothingIsPrintedOnThePlaceOfTheLiveControls {
    const CGSize wide = {134, 887};
    for (NSNumber *binding in @[@3, @8, @13]) {
        LWBook *brief = Book(binding.intValue), *endless = Book(binding.intValue);
        brief.live = endless.live = YES;
        brief.controlsHeight = endless.controlsHeight = 133;
        brief.title = @"K";
        endless.title = [@"K" stringByPaddingToLength:300 withString:@"unst der Unvernunft " startingAtIndex:0];
        endless.note = @"Live seit 1 Std. 12 Min.";
        const CGFloat bottom = 887 - [endless spineFootForWidth:134];
        XCTAssertFalse(Differ([self spineOf:brief size:wide], [self spineOf:endless size:wide], bottom - 133, 887));
    }
}

- (void)testTheFootEndsAtTheUpperEdgeOfTheImage {
    XCTAssertEqual([Book(8) spineFootForWidth:134], 134);
    XCTAssertEqual([Book(3) spineFootForWidth:134], 60);
    XCTAssertEqualWithAccuracy([Book(3) spineFootForWidth:30], 26 + 21.6, 0.01);
}

@end
