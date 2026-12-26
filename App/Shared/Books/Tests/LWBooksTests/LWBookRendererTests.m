//
//  LWBookRendererTests.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

@import CoreText;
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

/// The lowest row in which two pictures of the same size differ.
static size_t LastDifferentRow(CGImageRef one, CGImageRef other) {
    NSData *first = CFBridgingRelease(CGDataProviderCopyData(CGImageGetDataProvider(one)));
    NSData *second = CFBridgingRelease(CGDataProviderCopyData(CGImageGetDataProvider(other)));
    const size_t row = CGImageGetBytesPerRow(one);
    for (size_t y = CGImageGetHeight(one); y > 0; y--) {
        if (memcmp((const char *)first.bytes + (y - 1) * row, (const char *)second.bytes + (y - 1) * row, row) != 0) {
            return y;
        }
    }
    return 0;
}

- (id)spineOf:(LWBook *)book size:(CGSize)size {
    XCTestExpectation *painted = [self expectationWithDescription:@"spine"];
    __block id result = nil;
    [LWBookRenderer.sharedRenderer paintSpineOfBook:book size:size scale:2 completion:^(id image, __unused CGFloat titleEnd) {
        XCTAssertTrue(NSThread.isMainThread);
        result = image;
        [painted fulfill];
    }];
    [self waitForExpectations:@[painted] timeout:10];
    return result;
}

- (LWBookFront *)frontOf:(LWBook *)book {
    return [self frontOf:book size:kFront];
}

- (LWBookFront *)frontOf:(LWBook *)book size:(CGSize)size {
    return [self frontOf:book size:size titles:@[@[@"Listen", @"Pause"], @[@"Subscribe", @"Subscribed"]] filled:0];
}

- (LWBookFront *)frontOf:(LWBook *)book size:(CGSize)size titles:(NSArray<NSArray<NSString *> *> *)titles filled:(NSUInteger)filled {
    return [self frontOf:book size:size scale:2 titles:titles filled:filled];
}

- (LWBookFront *)frontOf:(LWBook *)book size:(CGSize)size scale:(CGFloat)scale titles:(NSArray<NSArray<NSString *> *> *)titles filled:(NSUInteger)filled {
    XCTestExpectation *painted = [self expectationWithDescription:@"front"];
    __block LWBookFront *result = nil;
    [LWBookRenderer.sharedRenderer paintFrontOfBook:book size:size scale:scale buttonTitles:titles filled:filled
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

/// Core Animation converts every other picture on the main thread, whilst the shelf moves.
- (void)testPicturesComeInTheColorsOfTheScreen {
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceDisplayP3);
    [LWBookRenderer.sharedRenderer useColorsOfScreen:space];
    LWBookFront *front = [self frontOf:Book(8)];
    id spine = [self spineOf:Book(8) size:kSpine];
    [LWBookRenderer.sharedRenderer useColorsOfScreen:NULL];
    for (id picture in @[front.image, front.textImage, front.buttons[0].labels[0], spine]) {
        XCTAssertTrue(CFEqual(CGImageGetColorSpace((__bridge CGImageRef)picture), space));
    }
    CGColorSpaceRelease(space);

    // Converted back, the picture looks as it was painted. Both ways round to whole values, so single pixels are a little off.
    CGColorSpaceRef painted = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    NSData *expected = Pixels([self spineOf:Book(8) size:kSpine]);
    NSMutableData *pixels = [NSMutableData dataWithLength:expected.length];
    CGContextRef context = CGBitmapContextCreate(pixels.mutableBytes, 104, 1120, 8, 104 * 4, painted,
                                                 (CGBitmapInfo)kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
    CGContextDrawImage(context, CGRectMake(0, 0, 104, 1120), (__bridge CGImageRef)spine);
    CGContextRelease(context);
    CGColorSpaceRelease(painted);
    int largest = 0;
    double sum = 0;
    for (NSUInteger i = 0; i < pixels.length; i++) {
        const int way = abs(((const uint8_t *)pixels.bytes)[i] - ((const uint8_t *)expected.bytes)[i]);
        largest = MAX(largest, way);
        sum += way;
    }
    XCTAssertLessThanOrEqual(largest, 10);
    XCTAssertLessThan(sum / (double)pixels.length, 0.5);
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

- (void)testThePermanentIDChoosesTheWidthForever {
    XCTAssertEqual(book_width("1"), 49);
    XCTAssertEqual(book_width("2"), 53);
    XCTAssertEqual(book_width("917393e3-1b1e-5cef-ace4-edaa54e1f810"), 57);
    XCTAssertEqual(book_width("9b024349-ccf0-5f69-a609-6b82873eab3c"), 55);
}

- (void)testEveryWidthFromTheNarrowestToTheWidestBookOccurs {
    NSMutableIndexSet *widths = [NSMutableIndexSet indexSet];
    for (int i = 0; i < 1000; i++) {
        [widths addIndex:(NSUInteger)book_width([NSString stringWithFormat:@"podcast-%d", i].UTF8String)];
    }
    XCTAssertEqualObjects(widths, [NSIndexSet indexSetWithIndexesInRange:NSMakeRange(BOOK_NARROWEST, BOOK_WIDEST - BOOK_NARROWEST + 1)]);
    XCTAssertEqual(BOOK_NARROWEST, 46);
    XCTAssertEqual(BOOK_WIDEST, 58);
}

- (void)testAMissingIDHasTheNarrowestBook {
    XCTAssertEqual(book_width(NULL), BOOK_NARROWEST);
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

/// Where the first line of the description has ink, in pixels from its upper edge.
static NSUInteger InkedRows(id image) {
    NSData *pixels = Pixels(image);
    const size_t row = CGImageGetBytesPerRow((__bridge CGImageRef)image);
    NSUInteger inked = 0;
    for (size_t y = 0; y < pixels.length / row; y++) {
        for (size_t x = 3; x < row; x += 4) {
            if (((const uint8_t *)pixels.bytes)[y * row + x] != 0) { inked++; break; }
        }
    }
    return inked;
}

- (void)testWhoMakesThePodcastHasALineAboveItsDescription {
    for (int binding = 1; binding <= BOOK_BINDINGS; binding++) {
        for (int contents = 0; contents < 2; contents++) {
            LWBook *book = Book(binding);
            book.hasContents = contents;
            book.text = @"Kurz.";
            LWBookFront *without = [self frontOf:book size:CGSizeMake(620, 800)];
            book.creator = @"Miriam Feld";
            LWBookFront *with = [self frontOf:book size:CGSizeMake(620, 800)];
            XCTAssertEqualWithAccuracy(with.layout.text_height, 2 * without.layout.text_height, 0.1, @"binding %d", binding);
            XCTAssertGreaterThan(with.layout.text.h, without.layout.text.h, @"binding %d", binding);
            XCTAssertGreaterThanOrEqual(with.layout.text.x, 34);
            XCTAssertGreaterThan(InkedRows(with.textImage), InkedRows(without.textImage));
        }
    }
}

- (void)testALongCreatorLeavesTheDescriptionItsLines {
    NSString *creator = @"Miriam Feld, Jonas Brandt, Katharina Lindner, Sebastian Hofmann, Annika Sommer und die Redaktion des Abendmagazins Berlin";
    for (int binding = 1; binding <= BOOK_BINDINGS; binding++) {
        for (int contents = 0; contents < 2; contents++) {
            LWBook *book = Book(binding);
            book.hasContents = contents;
            book.text = [@"" stringByPaddingToLength:900 withString:@"Hier steht, worum es in diesem Podcast geht. " startingAtIndex:0];
            const book_layout without = [self frontOf:book size:CGSizeMake(620, 1300)].layout;
            book.creator = creator;
            const book_layout with = [self frontOf:book size:CGSizeMake(620, 1300)].layout;
            const float added = with.text_height - without.text_height;
            XCTAssertGreaterThan(added, 25, @"binding %d: it takes more than one line", binding);
            XCTAssertEqualWithAccuracy(with.text.h - without.text.h, added, 0.1, @"binding %d, contents %d", binding, contents);
        }
    }
}

- (void)testWhoMakesAPodcastWithoutADescriptionIsPrintedAsWell {
    LWBook *book = Book(8);
    book.text = @"";
    XCTAssertEqual([self frontOf:book].layout.text_height, 0);
    book.creator = @"Miriam Feld";
    XCTAssertGreaterThan([self frontOf:book].layout.text_height, 0);
}

/// The smallest rectangle around the ink of a picture painted at twice its size, in points.
static CGRect Ink(id image) {
    NSData *pixels = Pixels(image);
    const size_t row = CGImageGetBytesPerRow((__bridge CGImageRef)image), width = CGImageGetWidth((__bridge CGImageRef)image);
    CGRect ink = CGRectNull;
    for (size_t y = 0; y < pixels.length / row; y++) {
        for (size_t x = 0; x < width; x++) {
            if (((const uint8_t *)pixels.bytes)[y * row + x * 4 + 3] > 127) ink = CGRectUnion(ink, CGRectMake(x / 2.0, y / 2.0, 0.5, 0.5));
        }
    }
    return ink;
}

- (void)testTheLetteringOfAButtonStandsInItsMiddleWithRoomBesideIt {
    LWBookFront *front = [self frontOf:Book(8) size:CGSizeMake(580, 800) titles:@[@[@"HIH", @"HIH"]] filled:0];
    const CGSize size = front.buttons[0].frame.size;
    const CGRect ink = Ink(front.buttons[0].labels[0]);
    XCTAssertGreaterThanOrEqual(CGRectGetMinX(ink), 16);
    XCTAssertEqualWithAccuracy(CGRectGetMidX(ink), size.width / 2, 0.75);
    XCTAssertEqualWithAccuracy(CGRectGetMidY(ink), size.height / 2, 0.75);
}

/// With everything a podcast can have, the row takes one line wherever a front gives it 450 points, and never more than two.
- (void)testAllButtonsOfAPodcastFitOnItsFront {
    NSArray *signs = @[@[@"", @""], @[@"", @""], @[@"", @""]];
    NSArray *rows = @[@[@[@"Listen live", @"Pause"], @[@"Subscribe", @"Subscribed"], @[@"Put in Shelf", @"In Shelf"]],
                      @[@[@"Live hören", @"Pause"], @[@"Abonnieren", @"Abonniert"], @[@"Ins Regal", @"Im Regal"]]];
    for (NSArray *words in rows) for (int contents = 0; contents < 2; contents++) for (int binding = 1; binding <= BOOK_BINDINGS; binding++) {
        LWBook *book = Book(binding);
        book.hasContents = contents;
        LWBookFront *front = [self frontOf:book size:CGSizeMake(580, 892) titles:[words arrayByAddingObjectsFromArray:signs] filled:0];
        NSMutableSet<NSNumber *> *lines = [NSMutableSet set];
        for (LWBookButton *button in front.buttons) [lines addObject:@(CGRectGetMinY(button.frame))];
        XCTAssertTrue(front.buttonsFit, @"binding %d", binding);
        XCTAssertLessThanOrEqual(lines.count, front.layout.actions.w >= 450 ? 1U : 2U, @"binding %d, %g", binding, front.layout.actions.w);
        for (LWBookButton *button in front.buttons) {
            XCTAssertGreaterThanOrEqual(CGRectGetMinX(button.frame), 34, @"binding %d", binding);
            XCTAssertEqual(CGRectGetHeight(button.frame), BOOK_BUTTON_HEIGHT);
        }
    }
}

/// A square cover in one color.
static id PlainCover(CGFloat red, CGFloat green) {
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef context = CGBitmapContextCreate(NULL, 300, 300, 8, 0, space, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGContextSetRGBFillColor(context, red, green, 0, 1);
    CGContextFillRect(context, CGRectMake(0, 0, 300, 300));
    id image = CFBridgingRelease(CGBitmapContextCreateImage(context));
    CGContextRelease(context);
    CGColorSpaceRelease(space);
    return image;
}

/// How many pixels differ between two pictures painted at their own size, within a rectangle.
static NSUInteger Differences(NSData *a, NSData *b, size_t row, CGRect place) {
    NSUInteger different = 0;
    for (size_t y = (size_t)(CGRectGetMinY(place)); y < (size_t)(CGRectGetMaxY(place)); y++) {
        for (size_t x = (size_t)(CGRectGetMinX(place)); x < (size_t)(CGRectGetMaxX(place)); x++) {
            different += memcmp((const uint8_t *)a.bytes + y * row + x * 4, (const uint8_t *)b.bytes + y * row + x * 4, 4) != 0;
        }
    }
    return different;
}

- (void)testRoundButtonsStayTogetherAndCoverNothing {
    NSArray *signs = @[@[@"", @""], @[@"", @""], @[@"", @""]];
    NSArray *languages = @[@[@[@"Listen live", @"Pause"], @[@"Subscribe", @"Subscribed"], @[@"Put in Shelf", @"In Shelf"]],
                           @[@[@"Live hören", @"Pause"], @[@"Abonnieren", @"Abonniert"], @[@"Ins Regal", @"Im Regal"]]];
    id red = PlainCover(1, 0), green = PlainCover(0, 1);
    for (NSArray *words in languages) for (int live = 0; live < 2; live++) {
        NSArray *lettered = [words subarrayWithRange:NSMakeRange(live ? 0 : 1, live ? 3 : 2)];
        for (int contents = 0; contents < 2; contents++) for (int binding = 1; binding <= BOOK_BINDINGS; binding++) {
            NSString *what = [NSString stringWithFormat:@"binding %d, contents %d, %@", binding, contents, [lettered.firstObject firstObject]];
            LWBook *book = Book(binding);
            book.hasContents = contents;
            book.creator = @"Miriam Feld";
            book.cover = (__bridge CGImageRef)red;
            NSArray *titles = [lettered arrayByAddingObjectsFromArray:signs];
            LWBookFront *front = [self frontOf:book size:CGSizeMake(580, 892) scale:1 titles:titles filled:0];
            book.cover = (__bridge CGImageRef)green;
            NSData *first = Pixels(front.image), *second = Pixels([self frontOf:book size:CGSizeMake(580, 892) scale:1 titles:titles filled:0].image);
            const size_t row = CGImageGetBytesPerRow((__bridge CGImageRef)front.image);

            XCTAssertTrue(front.buttonsFit, @"%@", what);
            const book_layout l = front.layout;
            const CGRect places[] = {CGRectMake(l.text.x, l.text.y, l.text.w, l.text.h), CGRectMake(l.sheet.x, l.sheet.y, l.sheet.w, l.sheet.h),
                                     CGRectMake(l.close.x, l.close.y, l.close.w, l.close.h)};
            // A cover that fades into the material runs out below the words. The buttons may stand there as well, but no further.
            const BOOL wordsOnCover = contents && Differences(first, second, row, places[0]) > 0;
            for (NSUInteger i = 0; i < front.buttons.count; i++) {
                const CGRect frame = front.buttons[i].frame;
                if (i > lettered.count) XCTAssertEqual(CGRectGetMinY(frame), CGRectGetMinY(front.buttons[i - 1].frame), @"%@", what);
                XCTAssertGreaterThanOrEqual(CGRectGetMinX(frame), 34, @"%@", what);
                for (size_t k = 0; k < sizeof places / sizeof *places; k++) XCTAssertFalse(CGRectIntersectsRect(frame, places[k]), @"%@, place %zu", what, k);
                for (NSUInteger k = 0; k < i; k++) XCTAssertFalse(CGRectIntersectsRect(frame, front.buttons[k].frame), @"%@", what);
                if (wordsOnCover) {
                    XCTAssertGreaterThanOrEqual(CGRectGetMinX(frame), l.text.x, @"%@", what);
                    XCTAssertLessThanOrEqual(CGRectGetMaxX(frame), l.text.x + l.text.w, @"%@", what);
                } else {
                    XCTAssertEqual(Differences(first, second, row, frame), 0U, @"%@: button %lu lies on the cover", what, (unsigned long)i);
                }
            }
        }
    }
}

- (void)testRoundButtonsFollowInTheRowOfTheOthersWhereAllOfThemFit {
    [self frontOf:Book(8)]; // The renderer brings the font of the buttons along
    const char *labels[] = {"Abonnieren", "Abonniert", "", "", "", "", "", ""};
    const float group = 3 * BOOK_BUTTON_HEIGHT + 2 * 8;
    book_layout layout = {.actions = {40, 200, 1000, 200}};
    book_button wide[4], exact[4], narrow[4];
    book_place_buttons(&layout, labels, 4, wide);
    layout.actions.w = wide[0].box.w + 8 + group;
    XCTAssertEqual(book_place_buttons(&layout, labels, 4, exact), BOOK_ROW_FITS);
    XCTAssertEqual(exact[3].box.y, exact[0].box.y);
    layout.actions.w -= 1;
    XCTAssertEqual(book_place_buttons(&layout, labels, 4, narrow), BOOK_ROW_FITS);
    for (int i = 1; i < 4; i++) XCTAssertEqual(narrow[i].box.y, narrow[0].box.y + BOOK_BUTTON_HEIGHT + 8);
    XCTAssertEqual(narrow[1].box.x, 40);

    const char *more[] = {"Abonnieren", "Abonniert", "Ins Regal", "Im Regal", "", "", "", "", "", ""};
    book_button wrapped[5];
    layout.actions.w = group;
    XCTAssertEqual(book_place_buttons(&layout, more, 5, wrapped), BOOK_ROW_FITS);
    XCTAssertEqual(wrapped[1].box.y, wrapped[0].box.y + BOOK_BUTTON_HEIGHT + 8);
    for (int i = 2; i < 5; i++) XCTAssertEqual(wrapped[i].box.y, wrapped[1].box.y + BOOK_BUTTON_HEIGHT + 8);
}

- (void)testAButtonWithoutLetteringIsRound {
    LWBookFront *front = [self frontOf:Book(8) size:CGSizeMake(620, 800) titles:@[@[@"Listen live", @"Pause"], @[@"", @""]] filled:0];
    XCTAssertEqualWithAccuracy(CGRectGetWidth(front.buttons[1].frame), BOOK_BUTTON_HEIGHT, 0.01);
}

- (void)testAFrontTellsWhetherItsButtonsFit {
    XCTAssertTrue([self frontOf:Book(8)].buttonsFit);
    LWBookFront *small = [self frontOf:Book(8) size:CGSizeMake(110, 250)];
    XCTAssertFalse(small.buttonsFit);
    XCTAssertEqual(small.buttons.count, 2);
}

- (void)testButtonsWithoutRoomInTheirRowGoIntoTheNextOne {
    NSMutableArray<NSArray<NSString *> *> *titles = [NSMutableArray array];
    for (int digit = 4; digit <= 9; digit++) [titles addObject:@[[NSString stringWithFormat:@"No. %d", digit], @"No. 0"]];
    for (int binding = 1; binding <= BOOK_BINDINGS; binding++) {
        LWBookFront *front = [self frontOf:Book(binding) size:kFront titles:titles filled:2];
        XCTAssertTrue(front.buttonsFit, @"binding %d", binding);
        const book_rect room = front.layout.actions;
        XCTAssertGreaterThan(CGRectGetMinY(front.buttons.lastObject.frame), CGRectGetMaxY(front.buttons.firstObject.frame), @"binding %d", binding);
        for (NSUInteger index = 0; index < front.buttons.count; index++) {
            LWBookButton *button = front.buttons[index];
            XCTAssertEqual(button.isFilled, index == 2);
            XCTAssertTrue(CGRectContainsRect(CGRectMake(room.x - 0.5, room.y - 0.5, room.w + 1, room.h + 1), button.frame), @"binding %d", binding);
            for (NSUInteger i = 0; i < index; i++) XCTAssertFalse(CGRectIntersectsRect(front.buttons[i].frame, button.frame));
        }
    }
}

- (void)testTheRendererKeepsItsOwnCopyOfABook {
    LWBook *book = Book(8);
    NSData *expected = Pixels([self spineOf:book size:kSpine]);
    XCTestExpectation *painted = [self expectationWithDescription:@"spine"];
    [LWBookRenderer.sharedRenderer paintSpineOfBook:book size:kSpine scale:2 completion:^(id image, __unused CGFloat titleEnd) {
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
    for (int binding = 1; binding <= BOOK_BINDINGS; binding++) {
        LWBook *noted = Book(binding);
        noted.note = @"Live seit 34 Min.";
        XCTAssertTrue(Differ([self spineOf:Book(binding) size:kSpine], [self spineOf:noted size:kSpine], 0, 400), @"binding %d", binding);
    }
}

- (void)testAStrongNoteChangesNothingButItsColor {
    LWBook *plain = Book(8), *strong = Book(8);
    plain.note = strong.note = @"Live soon";
    strong.strongNote = YES;
    const id first = [self spineOf:plain size:CGSizeMake(52, 700)], second = [self spineOf:strong size:CGSizeMake(52, 700)];
    XCTAssertTrue(Differ(first, second, 0, 700));
    plain.note = strong.note = nil;
    XCTAssertEqualObjects(Pixels([self spineOf:plain size:kSpine]), Pixels([self spineOf:strong size:kSpine]));
}

- (void)testALiveBookIsLetteredLarger {
    const CGSize wide = {134, 560};
    for (int binding = 1; binding <= BOOK_BINDINGS; binding++) {
        LWBook *live = Book(binding);
        live.live = YES;
        XCTAssertTrue(Differ([self spineOf:Book(binding) size:wide], [self spineOf:live size:wide], 0, 300), @"binding %d", binding);
    }
}

- (void)testANoteWithoutRoomOrLettersLeavesTheSpineAsItIs {
    for (int binding = 1; binding <= BOOK_BINDINGS; binding++) {
        LWBook *noted = Book(binding);
        noted.note = @" \n";
        XCTAssertEqualObjects(Pixels([self spineOf:Book(binding) size:kSpine]), Pixels([self spineOf:noted size:kSpine]), @"binding %d", binding);
        noted.note = @"Live";
        const CGSize low = {52, 200};
        XCTAssertEqualObjects(Pixels([self spineOf:Book(binding) size:low]), Pixels([self spineOf:noted size:low]), @"binding %d", binding);
    }
}

- (void)testNothingIsPrintedOnThePlaceOfTheLiveControls {
    const CGSize wide = {134, 887};
    for (int binding = 1; binding <= BOOK_BINDINGS; binding++) {
        LWBook *brief = Book(binding), *endless = Book(binding);
        brief.live = endless.live = YES;
        brief.controlsHeight = endless.controlsHeight = 133;
        brief.title = @"K";
        endless.title = [@"K" stringByPaddingToLength:300 withString:@"unst der Unvernunft " startingAtIndex:0];
        endless.note = @"Live seit 1 Std. 12 Min.";
        const CGFloat bottom = 887 - [endless spineFootForWidth:134];
        XCTAssertFalse(Differ([self spineOf:brief size:wide], [self spineOf:endless size:wide], bottom - 133, 887), @"binding %d", binding);
    }
}

- (CGFloat)titleEndOf:(LWBook *)book size:(CGSize)size {
    __block CGFloat end = 0;
    XCTestExpectation *painted = [self expectationWithDescription:@"painted"];
    [LWBookRenderer.sharedRenderer paintSpineOfBook:book size:size scale:2 completion:^(__unused id image, CGFloat titleEnd) {
        end = titleEnd;
        [painted fulfill];
    }];
    [self waitForExpectations:@[painted] timeout:20];
    return end;
}

- (void)testOnlyTheTitleLeavesTheReserveFree {
    const CGSize wide = {134, 887};
    for (int binding = 1; binding <= BOOK_BINDINGS; binding++) {
        LWBook *brief = Book(binding), *endless = Book(binding);
        brief.titleReserve = endless.titleReserve = 60;
        brief.title = @"K";
        endless.title = [@"K" stringByPaddingToLength:300 withString:@"unst der Unvernunft " startingAtIndex:0];
        const CGFloat bottom = 887 - [endless spineFootForWidth:134];
        XCTAssertFalse(Differ([self spineOf:brief size:wide], [self spineOf:endless size:wide], bottom - 60, 887), @"binding %d", binding);
        XCTAssertLessThanOrEqual([self titleEndOf:endless size:wide], bottom - 60, @"binding %d", binding);
    }
}

- (void)testALongTitleOfAnEpisodeIsShortened {
    for (int binding = 1; binding <= BOOK_BINDINGS; binding++) {
        LWBook *bare = Book(binding), *noted = Book(binding);
        const CGSize size = {60, 800};
        noted.note = [@"" stringByPaddingToLength:300 withString:@"Zuhause laden, auch zur Miete " startingAtIndex:0];
        bare.controlsHeight = noted.controlsHeight = 42;
        XCTAssertEqualObjects(Pixels([self spineOf:bare size:size]), Pixels([self spineOf:noted size:size]), @"binding %d", binding);
        noted.shortNote = YES;
        const CGFloat bottom = 800 - [noted spineFootForWidth:60] - 42;
        XCTAssertTrue(Differ([self spineOf:bare size:size], [self spineOf:noted size:size], 0, bottom), @"binding %d", binding);
        XCTAssertFalse(Differ([self spineOf:bare size:size], [self spineOf:noted size:size], bottom, 800), @"binding %d", binding);
    }
}

- (void)testANoteIsWholeOrMissing {
    for (int binding = 1; binding <= BOOK_BINDINGS; binding++) {
        LWBook *bare = Book(binding), *noted = Book(binding);
        noted.note = @"Live seit 1 Std. 12 Min.";
        const CGFloat titleEnd = [self titleEndOf:bare size:CGSizeMake(134, 900)];
        XCTAssertEqual([self titleEndOf:noted size:CGSizeMake(134, 900)], titleEnd, @"binding %d", binding);
        id whole = [self spineOf:noted size:CGSizeMake(134, 900)], none = [self spineOf:bare size:CGSizeMake(134, 900)];
        BOOL wasWhole = NO, wasMissing = NO;
        for (CGFloat controls = 0; controls < 700; controls += 20) {
            noted.controlsHeight = bare.controlsHeight = controls;
            // The title itself has to fit, or it would differ too.
            if ([self titleEndOf:bare size:CGSizeMake(134, 900)] != titleEnd) break;
            NSData *seen = Pixels([self spineOf:noted size:CGSizeMake(134, 900)]);
            const BOOL isWhole = [seen isEqualToData:Pixels(whole)], isMissing = [seen isEqualToData:Pixels(none)];
            XCTAssertTrue(isWhole || isMissing, @"binding %d, controls %g", binding, controls);
            wasWhole |= isWhole;
            wasMissing |= isMissing;
        }
        XCTAssertTrue(wasWhole && wasMissing, @"binding %d", binding);
    }
}

- (void)testTheButtonsTakeTheColorsOfWhatTheyStandOn {
    XCTAssertEqual([Book(8) buttonColorFilled:YES state:BOOK_BUTTON_IDLE], 0xFFFFFF);
    XCTAssertEqual([Book(6) buttonColorFilled:YES state:BOOK_BUTTON_IDLE], 0x2B2118);
    XCTAssertNotEqual([Book(8) buttonColorFilled:NO state:BOOK_BUTTON_IDLE], [Book(8) buttonColorFilled:NO state:BOOK_BUTTON_OVER]);
    LWBook *unnamed = [LWBook new];
    unnamed.inkColor = 0x123456;
    unnamed.binding = 8;
    XCTAssertEqual([unnamed buttonColorFilled:YES state:BOOK_BUTTON_IDLE], 0x123456);
}

- (void)testTheTitleOfATallSpineStandsBelowTheDecoration {
    // Binding and where its decoration ends on a sheet of 480
    const int ends[][2] = {{26, 29}, {33, 49}, {39, 34}};
    for (int height = 680; height <= 1400; height += 240) {
        const CGSize size = {58, height};
        for (int i = 0; i < 3; i++) {
            for (int podcast = 0; podcast < 6; podcast++) {
                LWBook *named = Book(ends[i][0]);
                named.identifier = [NSString stringWithFormat:@"podcast %d", podcast];
                LWBook *unnamed = [named copy];
                unnamed.title = @"";
                id with = [self spineOf:named size:size], without = [self spineOf:unnamed size:size];
                XCTAssertFalse(Differ(with, without, 0, ends[i][1] * height / 480), @"binding %d, podcast %d, height %d", ends[i][0], podcast, height);
                XCTAssertTrue(Differ(with, without, 0, height), @"binding %d, podcast %d, height %d", ends[i][0], podcast, height);
            }
        }
    }
}

- (void)testTheFootEndsAtTheUpperEdgeOfTheImage {
    XCTAssertEqual([Book(8) spineFootForWidth:134], 134);
    XCTAssertEqual([Book(3) spineFootForWidth:134], 60);
    XCTAssertEqualWithAccuracy([Book(3) spineFootForWidth:30], 26 + 21.6, 0.01);
    XCTAssertEqual([Book(11) spineFootForWidth:134], 144);
}


/// Test vectors from the documentation of the Podcasting 2.0 namespace, tag guid.
- (void)testAPodcastWithoutAPermanentIDGetsTheOneOfItsAddress {
    NSDictionary<NSString *, NSString *> *expected = @{
        @"podnews.net/rss": @"9b024349-ccf0-5f69-a609-6b82873eab3c",
        @"https://podnews.net/rss/": @"9b024349-ccf0-5f69-a609-6b82873eab3c",
        @"https://mp3s.nashownotes.com/pc20rss.xml": @"917393e3-1b1e-5cef-ace4-edaa54e1f810",
    };
    [expected enumerateKeysAndObjectsUsingBlock:^(NSString *address, NSString *identifier, __unused BOOL *stop) {
        char result[BOOK_ID_BYTES];
        XCTAssertTrue(book_permanent_id(address.UTF8String, result));
        XCTAssertEqualObjects(@(result), identifier);
    }];
}

- (void)testAnAddressWithoutContentHasNoPermanentID {
    char result[BOOK_ID_BYTES];
    XCTAssertFalse(book_permanent_id(NULL, result));
    XCTAssertFalse(book_permanent_id("", result));
    XCTAssertFalse(book_permanent_id("https://///", result));
}

- (void)testAnAddressMayHaveAnyLength {
    // 16 bytes of the namespace and the address fill the last block of the hash in every possible way
    NSMutableSet *seen = [NSMutableSet set];
    for (NSUInteger length = 1; length <= 130; length++) {
        char result[BOOK_ID_BYTES];
        XCTAssertTrue(book_permanent_id([@"" stringByPaddingToLength:length withString:@"a" startingAtIndex:0].UTF8String, result));
        XCTAssertNotNil([[NSUUID alloc] initWithUUIDString:@(result)]);
        [seen addObject:@(result)];
    }
    XCTAssertEqual(seen.count, 130);
}

/// Two missing characters would look the same: like the box of the font or like nothing.
- (void)testEveryScriptHasLetteringOfItsOwn {
    NSArray<NSArray<NSString *> *> *pairs = @[
        @[@"ÄÖÜ", @"äöü"], @[@"ß", @"ẞ"], @[@"œ", @"æ"], @[@"ç", @"ş"], @[@"ğ", @"ı"], @[@"İ", @"Ş"], @[@"ñ", @"ń"], @[@"¿", @"¡"],
        @[@"ł", @"ø"], @[@"ř", @"ž"], @[@"ő", @"ű"], @[@"ơ", @"ế"], @[@"Ω", @"λ"], @[@"Ж", @"д"], @[@"中", @"国"], @[@"播", @"客"],
        @[@"あ", @"ア"], @[@"한", @"글"], @[@"„", @"“"], @[@"’", @"…"], @[@"€", @"£"],
    ];
    for (int binding = 1; binding <= BOOK_BINDINGS; binding++) {
        LWBook *book = Book(binding);
        book.cover = nil;
        book.title = @"";
        NSData *blank = Pixels([self spineOf:book size:kSpine]);
        for (NSArray<NSString *> *pair in pairs) {
            book.title = pair[0];
            NSData *first = Pixels([self spineOf:book size:kSpine]);
            book.title = pair[1];
            NSData *second = Pixels([self spineOf:book size:kSpine]);
            XCTAssertNotEqualObjects(first, blank, @"binding %d leaves out %@", binding, pair[0]);
            XCTAssertNotEqualObjects(second, blank, @"binding %d leaves out %@", binding, pair[1]);
            XCTAssertNotEqualObjects(first, second, @"binding %d knows neither %@", binding, pair);
        }
    }
}

/// The licences ask for their full text beside the work, together with the copyright lines of all fonts.
- (void)testTheFullLicensesShipWithTheBooks {
    NSURL *resources = nil;
    for (NSBundle *bundle in [NSBundle.allBundles arrayByAddingObjectsFromArray:NSBundle.allFrameworks]) {
        NSURL *url = [bundle.resourceURL URLByAppendingPathComponent:@"Books_LWBooks.bundle"];
        resources = resources ?: [[NSBundle bundleWithURL:url].resourceURL URLByAppendingPathComponent:@"Resources"];
    }
    NSString * (^license)(NSString *) = ^(NSString *name) {
        NSURL *url = [[resources URLByAppendingPathComponent:@"Licenses"] URLByAppendingPathComponent:name];
        return [NSString stringWithContentsOfURL:url encoding:NSUTF8StringEncoding error:NULL];
    };
    XCTAssertTrue([license(@"PlutoVG.txt") containsString:@"Samuel Ugochukwu"]);
    XCTAssertTrue([license(@"FreeType.txt") containsString:@"The FreeType Project LICENSE"]);
    XCTAssertTrue([license(@"stb.txt") containsString:@"Sean Barrett"]);
    NSString *fonts = license(@"OFL.txt");
    XCTAssertTrue([fonts containsString:@"SIL OPEN FONT LICENSE Version 1.1"]);
    int count = 0;
    for (NSURL *file in [NSFileManager.defaultManager contentsOfDirectoryAtURL:resources includingPropertiesForKeys:nil options:0 error:NULL]) {
        if (![file.pathExtension isEqualToString:@"ttf"]) {
            continue;
        }
        count++;
        CTFontDescriptorRef descriptor = CTFontManagerCreateFontDescriptorFromData((__bridge CFDataRef)[NSData dataWithContentsOfURL:file]);
        CTFontRef font = CTFontCreateWithFontDescriptor(descriptor, 12, NULL);
        NSString *copyright = CFBridgingRelease(CTFontCopyName(font, kCTFontCopyrightNameKey));
        XCTAssertTrue(copyright && [fonts containsString:copyright], @"%@: %@", file.lastPathComponent, copyright);
        CFRelease(font);
        CFRelease(descriptor);
    }
    XCTAssertEqual(count, 25);
}

/// Books with and without a title differ only as far down as the title reaches.
- (void)testTheEndOfTheTitleIsWhereItsInkEnds {
    for (int binding = 1; binding <= BOOK_BINDINGS; binding++) for (NSNumber *live in @[@NO, @YES]) {
        // This one also paints the first letter on its ground.
        if (binding == 13) {
            continue;
        }
        LWBook *named = Book(binding), *empty = Book(binding);
        named.live = empty.live = live.boolValue;
        empty.title = @"";
        __block CGFloat end = -1, none = -1;
        __block id with = nil, without = nil;
        XCTestExpectation *painted = [self expectationWithDescription:@"spines"];
        [LWBookRenderer.sharedRenderer paintSpineOfBook:named size:CGSizeMake(52, 700) scale:1 completion:^(id image, CGFloat titleEnd) {
            with = image;
            end = titleEnd;
        }];
        [LWBookRenderer.sharedRenderer paintSpineOfBook:empty size:CGSizeMake(52, 700) scale:1 completion:^(id image, CGFloat titleEnd) {
            without = image;
            none = titleEnd;
            [painted fulfill];
        }];
        [self waitForExpectations:@[painted] timeout:10];

        const size_t last = LastDifferentRow((__bridge CGImageRef)with, (__bridge CGImageRef)without);
        XCTAssertGreaterThanOrEqual(end + 2, (CGFloat)last, @"%d", binding);
        XCTAssertLessThan(end - (CGFloat)last, 12, @"%d", binding);
        XCTAssertEqual(none, 0, @"%d", binding);
    }
}

@end
