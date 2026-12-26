//
//  LWBookPixelTests.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

@import LWBooks;
@import XCTest;

/// Checksums of one binding: large spine and front with description, then small ones.
typedef struct {
    uint64_t large, small;
} LWChecksums;

/// Checksums of one book on a medium and on a pale ground.
typedef struct {
    uint64_t medium, pale;
} LWPrintChecksums;

/// Recorded after all bindings had been compared with their design. A failing test prints the line that belongs here.
static const LWChecksums kChecksums[BOOK_BINDINGS] = {
    {0x98458D406531FA8A, 0x6277A50C51A7C401}, // 1
    {0x234E6AAD7C07ECA0, 0x9D7CA2F5B00A305D}, // 2
    {0x12568BC1A487477C, 0x6A2BDF0AE580D98E}, // 3
    {0x3E653ECCC9879E25, 0x90F0BE90C3B98FB4}, // 4
    {0x50AEABCDD413422D, 0x6943DAA8FD38E652}, // 5
    {0x2508275E9D10D2AC, 0x9D013AF47DB8A451}, // 6
    {0xFA688FC4C30BED49, 0x77D8D433B2F8A686}, // 7
    {0x45493DA21F2AF4B4, 0x6E936D7D27510B02}, // 8
    {0x7FD20CBD79A8CE2E, 0xBAB785AFBB1C6257}, // 9
    {0xECD252B8BEB4E506, 0xF7A0B33E4C8B3EDB}, // 10
    {0xBC26D29B6C1CBD5A, 0x270E0901D762CCED}, // 11
    {0x25A489BEE954C21D, 0x88C1EE55A1844539}, // 12
    {0xF850F2EFD46D8712, 0x027023DED2F568A4}, // 13
    {0x0B588176AD1E588C, 0xF7DFA87776F5618E}, // 14
    {0xBDEE05BA2469B432, 0xF720C7492F271257}, // 15
    {0x8BC8FCAAD66D6418, 0xB9C31A2BF50F1133}, // 16
    {0xE4110AF53D77AEF3, 0x3D18897803B53F9E}, // 17
    {0x7CED063A74D042D8, 0x2F316025EA5AA6D1}, // 18
    {0x993644072B0DE782, 0xA63BD970742D4503}, // 19
    {0x77CB4846014E7D53, 0x495AA98D3919A26C}, // 20
    {0xB250EAF44D71F823, 0x8929B1890CBD2EF1}, // 21
    {0xB65959A7B3B6FB72, 0xDD261A0135E43F6F}, // 22
    {0x1C3F5DD9C9032749, 0xAEE89BDECAC8446F}, // 23
    {0x0CE717E2A920579F, 0x615AAA31F94CBDE6}, // 24
    {0xD1DA862C525F1E73, 0x8EFC14558B3A55DD}, // 25
    {0xF1C40FB695A455E6, 0xF38B1126A79C4D9A}, // 26
    {0xD5277E53CA46BB3E, 0x453AE3538B5CFD87}, // 27
    {0x616FF224102A36DC, 0x26E27AF1B7D3D90F}, // 28
    {0x3751FC6936C8D798, 0xC495CC47E32FE75C}, // 29
    {0x9699DA5BEFB650A8, 0x83EF94A1756AF010}, // 30
    {0x328A104A347162E0, 0xFDFDFC7655841830}, // 31
    {0x4B359330D8972E7E, 0xFF638065420DDA99}, // 32
    {0x1C1971C1E3E0177D, 0xFB7B4395A1B55411}, // 33
    {0xABDED77650455B72, 0x3E377E2C766A4471}, // 34
    {0x86218251D6684BDA, 0xA4E2ED06AF9B1F1A}, // 35
    {0x17702FFCC4B581F0, 0xD52D3287D1CA4FF4}, // 36
    {0xAC4B4CA713CA88FC, 0x1268D9F258497DE8}, // 37
    {0xFDDC82FBFF261BB6, 0xD8FC74C508B154D2}, // 38
    {0x8376D917F5FBEA10, 0xE274B1F46E8DC8CC}, // 39
    {0xCD95C167BE7CEF14, 0xB730D7F7B9AEDFBE}, // 40
    {0x955431A68C9DB43C, 0xF2E457651F430558}, // 41
    {0xE3509E7BA98A5C90, 0x1D586CBEF08E01B5}, // 42
};

/// Recorded for one book of every `book_print`. A failing test prints the line that belongs here.
static const LWPrintChecksums kPrintChecksums[] = {
    {0xE9E0CF7C5E53DBC5, 0xF67FCE92E0537C0C}, // none
    {0x13BAC2A879EF3F42, 0xDF8E3199F8E61BFE}, // fading
    {0x3D2567C326B70EAC, 0x625AC84CDC51CFEF}, // toned
    {0x161D85A388F5F57D, 0x058E271F83F4FA24}, // banded
};

/// Bytes behind a picture that nobody may touch.
static const size_t kGuard = 64;
/// Room for the buttons in the recorded pictures. It belongs to the recording, not to the buttons of today.
static const float kButtons = 38;

@interface LWBookPixelTests : XCTestCase
@end

/// Works on the C interface, because the pixels have to be the same without the picture handling of the system.
@implementation LWBookPixelTests

- (void)setUp {
    // The renderer brings the bundled files; the library is idle again as soon as it delivers
    XCTestExpectation *loaded = [self expectationWithDescription:@"loaded"];
    [LWBookRenderer.sharedRenderer paintSpineOfBook:[LWBook new] size:CGSizeMake(8, 80) scale:1 completion:^(__unused id image, __unused CGFloat titleEnd) {
        [loaded fulfill];
    }];
    [self waitForExpectations:@[loaded] timeout:10];
    UseCover(300, 300);
}

/// A cover with a different color at every place.
static bool UseCover(int width, int height) {
    NSMutableData *data = [NSMutableData dataWithLength:(size_t)width * (size_t)height * 4];
    uint8_t *pixel = data.mutableBytes;
    for (int y = 0; y < height; y++) {
        for (int x = 0; x < width; x++, pixel += 4) {
            pixel[0] = (uint8_t)(x * 255 / width);
            pixel[1] = (uint8_t)(y * 255 / height);
            pixel[2] = (uint8_t)((x / 20 + y / 20) % 2 * 200);
            pixel[3] = 255;
        }
    }
    return book_use_cover(data.bytes, width, height);
}

static book_info Info(int binding) {
    return (book_info){
        .id = "917393e3-1b1e-5cef-ace4-edaa54e1f810",
        .title = "Kunst der Unvernunft",
        .text = "Hier steht, worum es in diesem Podcast geht. Jede Woche erscheint eine neue Folge.",
        .color = 0x7B8D53,
        .ink = 0xFFFFFF,
        .binding = binding,
        .wear = 37,
    };
}

/// Continues a checksum (FNV-1a) with more pixels.
static uint64_t Checksum(uint64_t sum, NSData *pixels) {
    const uint8_t *bytes = pixels.bytes;
    for (NSUInteger i = 0; i < pixels.length; i++) {
        sum = (sum ^ bytes[i]) * 1099511628211U;
    }
    return sum;
}

/// Paints into guarded memory and returns the pixels, or nil when the library refuses.
- (NSData *)pixelsOfWidth:(float)width height:(float)height scale:(float)scale paint:(bool (^)(uint8_t *pixels))paint {
    const size_t size = (size_t)lroundf(width * scale) * (size_t)lroundf(height * scale) * 4;
    NSMutableData *pixels = [NSMutableData dataWithLength:size + kGuard];
    uint8_t *bytes = pixels.mutableBytes;
    memset(bytes + size, 0xA5, kGuard);
    const bool painted = paint(bytes);
    for (size_t i = 0; i < kGuard; i++) {
        XCTAssertEqual(bytes[size + i], 0xA5, @"painted behind the picture");
    }
    pixels.length = size;
    return painted ? pixels : nil;
}

- (NSData *)spineOf:(book_info)book width:(float)width height:(float)height scale:(float)scale {
    return [self pixelsOfWidth:width height:height scale:scale paint:^(uint8_t *pixels) {
        return book_paint_spine(&book, width, height, scale, pixels);
    }];
}

- (NSData *)frontOf:(book_info)book width:(float)width height:(float)height scale:(float)scale layout:(book_layout *)layout {
    return [self frontOf:book width:width height:height scale:scale buttons:BOOK_BUTTON_HEIGHT layout:layout];
}

- (NSData *)frontOf:(book_info)book width:(float)width height:(float)height scale:(float)scale buttons:(float)buttons
             layout:(book_layout *)layout {
    return [self pixelsOfWidth:width height:height scale:scale paint:^(uint8_t *pixels) {
        return book_paint_front(&book, width, height, scale, buttons, layout, pixels);
    }];
}

- (uint64_t)checksumOf:(book_info)book spine:(float)spine front:(float)front height:(float)height {
    book_layout layout = {0};
    uint64_t sum = Checksum(14695981039346656037U, [self spineOf:book width:spine height:height scale:2]);
    sum = Checksum(sum, [self frontOf:book width:front height:height scale:2 buttons:kButtons layout:&layout]);
    if (layout.text.h > 0) {
        sum = Checksum(sum, [self pixelsOfWidth:layout.text.w height:layout.text_height scale:2 paint:^(uint8_t *pixels) {
            return book_paint_text(&book, layout.text.w, layout.text_height, 2, pixels);
        }]);
    }
    return sum;
}

- (void)testEveryBindingConsistsOfTheRecordedPixels {
    for (int binding = 1; binding <= BOOK_BINDINGS; binding++) {
        const uint64_t large = [self checksumOf:Info(binding) spine:58 front:403 height:560];
        const uint64_t small = [self checksumOf:Info(binding) spine:24 front:180 height:250];
        const LWChecksums expected = kChecksums[binding - 1];
        XCTAssertTrue(large == expected.large && small == expected.small, @"binding %d: {0x%016llX, 0x%016llX},", binding, large, small);
    }
}

- (void)testEveryPrintConsistsOfTheRecordedPixels {
    for (int print = BOOK_PRINT_NONE; print <= BOOK_PRINT_BANDED; print++) {
        char identifier[BOOK_ID_BYTES];
        book_info book = Info(0);
        book.id = identifier;
        int number = 0;
        do {
            book_permanent_id([NSString stringWithFormat:@"podcast.example/%d/feed", number++].UTF8String, identifier);
        } while ((int)book_print_of(&book) != print);
        const uint64_t medium = [self checksumOf:book spine:58 front:403 height:560];
        book.color = 0xF3ECDA;
        book.ink = 0x1A1712;
        const uint64_t pale = [self checksumOf:book spine:58 front:403 height:560];
        const LWPrintChecksums expected = kPrintChecksums[print];
        XCTAssertTrue(medium == expected.medium && pale == expected.pale, @"print %d: {0x%016llX, 0x%016llX},", print, medium, pale);
    }
}

- (void)testABindingChangesWithThePodcast {
    book_info other = Info(0);
    other.id = "9b024349-ccf0-5f69-a609-6b82873eab3c";
    for (int binding = 21; binding <= BOOK_BINDINGS; binding++) {
        book_info book = Info(binding);
        other.binding = binding;
        XCTAssertNotEqualObjects([self spineOf:book width:58 height:560 scale:1], [self spineOf:other width:58 height:560 scale:1],
                                 @"binding %d", binding);
    }
}

- (void)testAnyTextFitsOnEveryBinding {
    NSString *longWord = [@"" stringByPaddingToLength:20000 withString:@"Donaudampfschiff" startingAtIndex:0];
    NSString *manyWords = [@"" stringByPaddingToLength:100000 withString:@"viele Wörter " startingAtIndex:0];
    const char *texts[] = {
        "", " \n\t ", longWord.UTF8String, manyWords.UTF8String,
        "\xFF\xFE\xC3", "abc\xE2\x82", "\xF0\x9F\x8E\x99\xEF\xB8\x8F \xF0\x9F\x91\xA9\xE2\x80\x8D\xF0\x9F\x92\xBB", "\xED\xA0\x80\xF7\xBF\xBF\xBF",
        "مرحبا بالعالم", "e\u0301\u0302\u0303\u0304", "\x01\x02\x7F",
    };
    for (int binding = 1; binding <= BOOK_BINDINGS; binding++) {
        for (size_t i = 0; i < sizeof texts / sizeof *texts; i++) {
            book_info book = Info(binding);
            book.title = texts[i];
            book.text = texts[i];
            book.id = i % 2 ? texts[i] : book.id;
            book_layout layout = {0};
            XCTAssertNotNil([self spineOf:book width:30 height:300 scale:1], @"binding %d, text %zu", binding, i);
            XCTAssertNotNil([self frontOf:book width:403 height:560 scale:1 layout:&layout], @"binding %d, text %zu", binding, i);
            XCTAssertTrue(layout.actions.x >= 34 && layout.actions.x + layout.actions.w <= 403, @"binding %d, text %zu", binding, i);
            XCTAssertTrue(layout.actions.y >= 0 && layout.actions.y + layout.actions.h <= 560, @"binding %d, text %zu", binding, i);
            XCTAssertTrue(isfinite(layout.text_height) && layout.text_height >= 0, @"binding %d, text %zu", binding, i);
        }
    }
}

- (void)testASheetLiesBelowACompactHeadOnEveryBinding {
    for (int binding = 1; binding <= BOOK_BINDINGS; binding++) {
        book_info book = Info(binding);
        book.contents = true;
        book.paper = 0xF4EFE6;
        for (NSString *text in @[@"", @"Kurz.", [@"" stringByPaddingToLength:900 withString:@"Eine lange Beschreibung. " startingAtIndex:0]]) {
            book.text = text.UTF8String;
            book_layout layout = {0};
            NSData *pixels = [self frontOf:book width:580 height:892 scale:1 layout:&layout];
            const book_rect sheet = layout.sheet;
            XCTAssertEqual(sheet.x, 42, @"binding %d", binding);
            XCTAssertEqual(sheet.x + sheet.w, 558, @"binding %d", binding);
            XCTAssertEqual(sheet.y + sheet.h, 868, @"binding %d", binding);
            XCTAssertGreaterThanOrEqual(sheet.y, layout.actions.y + layout.actions.h + 20, @"binding %d", binding);
            XCTAssertLessThanOrEqual(layout.text.h, 67, @"at most three lines, binding %d", binding);
            XCTAssertGreaterThanOrEqual(layout.text.x, 34, @"binding %d", binding);
            XCTAssertLessThanOrEqual(layout.text.x + layout.text.w, layout.close.x + 1, @"binding %d", binding);
            const uint32_t *pixel = pixels.bytes;
            for (int y = (int)sheet.y + 1; y < 866; y += 40) {
                XCTAssertEqual(pixel[y * 580 + 44], 0xFFF4EFE6, @"binding %d", binding);
                XCTAssertEqual(pixel[y * 580 + 556], 0xFFF4EFE6, @"binding %d", binding);
            }
        }
    }
}

- (void)testAFrontWithoutContentsHasNoSheet {
    book_layout layout = {0};
    [self frontOf:Info(4) width:580 height:892 scale:1 layout:&layout];
    XCTAssertEqual(layout.sheet.w, 0);
    XCTAssertEqual(layout.sheet.h, 0);
}

- (void)testABookWithoutItsStringsIsRefused {
    book_info books[] = {Info(1), Info(1), Info(1)};
    books[0].id = NULL;
    books[1].title = NULL;
    books[2].text = NULL;
    for (int i = 0; i < 3; i++) {
        XCTAssertNil([self spineOf:books[i] width:30 height:300 scale:1]);
        XCTAssertNil([self frontOf:books[i] width:403 height:560 scale:1 layout:NULL]);
    }
}

- (void)testEverySizeIsPaintedOrRefused {
    const float sizes[][2] = {{1, BOOK_BUTTON_HEIGHT}, {1, 900}, {900, BOOK_BUTTON_HEIGHT}, {35, BOOK_BUTTON_HEIGHT + 2}, {58, 892}, {134.3F, 892}, {580, 892}, {60, 84}, {2000, 60}};
    for (int binding = 1; binding <= BOOK_BINDINGS; binding++) {
        for (size_t i = 0; i < sizeof sizes / sizeof *sizes; i++) {
            const float w = sizes[i][0], h = sizes[i][1];
            book_layout layout = {0};
            XCTAssertNotNil([self spineOf:Info(binding) width:w height:h scale:1], @"binding %d, %g x %g", binding, w, h);
            XCTAssertNotNil([self frontOf:Info(binding) width:w height:h scale:1 layout:&layout], @"binding %d, %g x %g", binding, w, h);
        }
    }
    XCTAssertNotNil([self spineOf:Info(1) width:1 height:1 scale:1]);
    XCTAssertNil([self frontOf:Info(1) width:403 height:BOOK_BUTTON_HEIGHT - 1 scale:1 layout:NULL], @"the buttons do not fit");
    const float impossible[][3] = {{0, 10, 1}, {-5, 10, 1}, {10, 5000, 1}, {10, 10, 0}, {10, 10, 5}, {NAN, 10, 1}, {10, INFINITY, 1}};
    for (size_t i = 0; i < sizeof impossible / sizeof *impossible; i++) {
        const book_info book = Info(1);
        uint8_t pixels[4] = {1, 2, 3, 4};
        XCTAssertFalse(book_paint_spine(&book, impossible[i][0], impossible[i][1], impossible[i][2], pixels));
        XCTAssertFalse(book_paint_front(&book, impossible[i][0], impossible[i][1], impossible[i][2], BOOK_BUTTON_HEIGHT, NULL, pixels));
        XCTAssertEqual(pixels[0], 1);
    }
}

- (void)testWornEdgesAcceptAnyOffset {
    const float offsets[] = {NAN, INFINITY, -INFINITY, FLT_MAX, -FLT_MAX};
    book_info even = Info(1);
    even.wear = 0;
    for (size_t i = 0; i < sizeof offsets / sizeof *offsets; i++) {
        book_info book = Info(1);
        book.wear = offsets[i];
        NSData *spine = [self spineOf:book width:58 height:560 scale:2];
        NSData *front = [self frontOf:book width:403 height:560 scale:2 layout:NULL];
        XCTAssertNotNil(spine);
        XCTAssertNotNil(front);
        if (!isfinite(offsets[i])) {
            XCTAssertEqualObjects(spine, [self spineOf:even width:58 height:560 scale:2], @"%g counts as 0", offsets[i]);
            XCTAssertEqualObjects(front, [self frontOf:even width:403 height:560 scale:2 layout:NULL], @"%g counts as 0", offsets[i]);
        }
    }
}

- (void)testSizesThatAreNoNumbersAreRefused {
    const float strange[] = {NAN, INFINITY, -INFINITY};
    const book_info book = Info(1);
    uint8_t pixels[4] = {1, 2, 3, 4};
    for (int i = 0; i < 3; i++) {
        const float s = strange[i];
        for (int place = 0; place < 3; place++) {
            const float w = place == 0 ? s : 10, h = place == 1 ? s : 60, scale = place == 2 ? s : 1;
            XCTAssertFalse(book_paint_spine(&book, w, h, scale, pixels));
            XCTAssertFalse(book_paint_front(&book, w, h, scale, BOOK_BUTTON_HEIGHT, NULL, pixels));
            XCTAssertFalse(book_paint_text(&book, w, h, scale, pixels));
        }
        XCTAssertFalse(book_paint_front(&book, 10, 60, 1, s, NULL, pixels));
    }
    XCTAssertEqual(pixels[0], 1);
}

- (void)testAMotionBetweenImpossiblePlacesIsRefused {
    const book_rect shelf = {40, 20, 58, 560}, open = {300, 60, 403, 560};
    book_frame frames[BOOK_FRAMES] = {{.x = 7}};
    const float strange[] = {NAN, INFINITY, 0, -5};
    for (int i = 0; i < 4; i++) {
        book_rect flat = open, low = shelf;
        flat.w = strange[i];
        low.h = strange[i];
        XCTAssertFalse(book_motion(&shelf, &flat, 1, frames));
        XCTAssertFalse(book_motion(&low, &open, 1, frames));
    }
    XCTAssertFalse(book_motion(&shelf, &open, NAN, frames));
    XCTAssertFalse(book_motion(&(book_rect){INFINITY, 0, 58, 560}, &open, 1, frames));
    XCTAssertEqual(frames[0].x, 7, @"a refused motion leaves the frames alone");
    XCTAssertTrue(book_motion(&shelf, &open, 1, frames));
}

- (void)testTheAccentOfAnInitialIsNotCutOff {
    const char *titles[] = {"Übermedien", "Äquator", "Ölfilm", "École", "Ångström", "Ёлка"};
    const char *ids[] = {"917393e3-1b1e-5cef-ace4-edaa54e1f810", "9b024349-ccf0-5f69-a609-6b82873eab3c", "155", "7", "abc"};
    const float sizes[][2] = {{403, 560}, {180, 250}, {642, 892}};
    for (size_t i = 0; i < sizeof titles / sizeof *titles; i++) {
        for (size_t k = 0; k < sizeof ids / sizeof *ids; k++) {
            for (size_t n = 0; n < sizeof sizes / sizeof *sizes; n++) {
                const float w = sizes[n][0], h = sizes[n][1];
                book_info book = Info(13);
                book.id = ids[k];
                book.title = titles[i];
                NSData *lettered = [self frontOf:book width:w height:h scale:1 layout:NULL];
                book.title = "";
                NSData *plain = [self frontOf:book width:w height:h scale:1 layout:NULL];
                // Nothing of the letter may touch the upper edge
                const NSRange margin = NSMakeRange(0, (NSUInteger)w * 4 * 4);
                XCTAssertEqualObjects([lettered subdataWithRange:margin], [plain subdataWithRange:margin], @"%s, %s, %g", titles[i], ids[k], h);
                XCTAssertNotEqualObjects(lettered, plain);
            }
        }
    }
}

/// First row in which two pictures of the same width differ.
static NSUInteger FirstDifference(NSData *a, NSData *b, NSUInteger width) {
    NSUInteger at = 0;
    while (at < a.length && ((const uint8_t *)a.bytes)[at] == ((const uint8_t *)b.bytes)[at]) {
        at++;
    }
    return at / (width * 4);
}

- (void)testThePictureAlsoFillsTheAccentOfAnInitial {
    const char *titles[] = {"Übermedien", "Äquator", "Ölfilm", "École", "Ångström"};
    for (size_t i = 0; i < sizeof titles / sizeof *titles; i++) {
        book_info book = Info(13);
        book.title = titles[i];
        UseCover(300, 300);
        NSData *covered = [self frontOf:book width:403 height:560 scale:1 layout:NULL];
        book_use_cover(NULL, 0, 0);
        NSData *bare = [self frontOf:book width:403 height:560 scale:1 layout:NULL];
        book.title = "";
        NSData *plain = [self frontOf:book width:403 height:560 scale:1 layout:NULL];
        XCTAssertLessThan(FirstDifference(covered, bare, 403), FirstDifference(covered, plain, 403) + 6, @"%s", titles[i]);
    }
}

- (void)testARowOfButtonsWithoutEnoughRoomIsReported {
    const char *labels[] = {"Anhören", "Pause", "Abonnieren", "Abonniert"};
    for (int binding = 1; binding <= BOOK_BINDINGS; binding++) {
        for (int small = 0; small < 2; small++) {
            const float w = small ? 180 : 403;
            book_layout layout = {0};
            book_button buttons[2];
            XCTAssertNotNil([self frontOf:Info(binding) width:w height:small ? 250 : 560 scale:1 layout:&layout]);
            const book_row row = book_place_buttons(&layout, labels, 2, buttons);
            const float end = buttons[1].box.y + buttons[1].box.h;
            XCTAssertEqual(row, small ? BOOK_ROW_TOO_LARGE : BOOK_ROW_FITS, @"binding %d, width %g", binding, w);
            XCTAssertEqual(end > layout.actions.y + layout.actions.h + 0.5F, small, @"binding %d, width %g", binding, w);
            XCTAssertGreaterThanOrEqual(buttons[0].box.x, 34, @"binding %d: a row never covers the fold", binding);
        }
    }
    const book_layout low = {.actions = {40, 200, 300, BOOK_BUTTON_HEIGHT - 1}};
    book_button button;
    XCTAssertEqual(book_place_buttons(&low, labels, 1, &button), BOOK_ROW_TOO_LARGE);
}

- (void)testAnyCoverIsAccepted {
    const int sizes[][2] = {{1, 1}, {3000, 1}, {1, 3000}, {5000, 5000}, {17, 400}};
    for (size_t i = 0; i < sizeof sizes / sizeof *sizes; i++) {
        XCTAssertTrue(UseCover(sizes[i][0], sizes[i][1]));
        for (int binding = 1; binding <= BOOK_BINDINGS; binding++) {
            XCTAssertNotNil([self frontOf:Info(binding) width:180 height:250 scale:2 layout:NULL], @"binding %d, cover %zu", binding, i);
            XCTAssertNotNil([self spineOf:Info(binding) width:30 height:300 scale:1], @"binding %d, cover %zu", binding, i);
        }
    }
}

- (void)testUnreadableDataIsRefused {
    const uint8_t noise[] = {0x89, 'P', 'N', 'G', 0x0D, 0x0A, 0x1A, 0x0A, 0, 0, 0, 13, 'I', 'H', 'D', 'R', 0x7F, 0xFF, 0xFF, 0xFF};
    XCTAssertFalse(book_set_cover(noise, sizeof noise));
    XCTAssertFalse(book_set_cover(NULL, 0));
    XCTAssertFalse(book_use_cover(NULL, 10, 10));
    XCTAssertFalse(book_use_cover(noise, 0, -4));
    XCTAssertFalse(book_load(BOOK_ASSET_COUNT, noise, sizeof noise));
    XCTAssertNotNil([self frontOf:Info(3) width:180 height:250 scale:1 layout:NULL]);
}

/// Processor time of this thread, so that other programs do not count. The best of several runs shows what the code needs.
static double Milliseconds(void (^work)(void)) {
    double best = INFINITY;
    for (int run = 0; run < 6; run++) {
        const uint64_t start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID);
        work();
        best = fmin(best, (double)(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start) / 1e6);
    }
    return best;
}

- (void)testEveryBindingIsPaintedInTime {
#if __has_feature(address_sanitizer) || __has_feature(undefined_behavior_sanitizer)
    XCTSkip(@"A sanitizer checks every access, so its time says nothing.");
#endif
    // The limits hold for the development Mac. A slower one names its factor.
    const char *factor = getenv("TIME_FACTOR");
    const double slower = factor ? atof(factor) : 1;
    NSMutableData *pixels = [NSMutableData dataWithLength:806 * 1120 * 4];
    for (int binding = 1; binding <= BOOK_BINDINGS; binding++) {
        const book_info book = Info(binding);
        const double spine = Milliseconds(^{ book_paint_spine(&book, 58, 560, 2, pixels.mutableBytes); });
        const double front = Milliseconds(^{ book_paint_front(&book, 403, 560, 2, BOOK_BUTTON_HEIGHT, NULL, pixels.mutableBytes); });
        XCTAssertLessThan(spine, 5 * slower, @"spine of binding %d", binding);
        XCTAssertLessThan(front, 40 * slower, @"front of binding %d", binding);
    }
}

@end
