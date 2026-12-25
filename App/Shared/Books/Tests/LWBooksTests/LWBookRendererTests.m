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
    return [self frontOf:book size:kFront];
}

- (LWBookFront *)frontOf:(LWBook *)book size:(CGSize)size {
    XCTestExpectation *painted = [self expectationWithDescription:@"front"];
    __block LWBookFront *result = nil;
    [LWBookRenderer.sharedRenderer paintFrontOfBook:book size:size scale:2 buttonTitles:@[@[@"Listen", @"Pause"], @[@"Subscribe", @"Subscribed"]]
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

- (void)testAFrontTellsWhetherItsButtonsFit {
    XCTAssertTrue([self frontOf:Book(8)].buttonsFit);
    LWBookFront *small = [self frontOf:Book(8) size:CGSizeMake(180, 250)];
    XCTAssertFalse(small.buttonsFit);
    XCTAssertEqual(small.buttons.count, 2);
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

@end
