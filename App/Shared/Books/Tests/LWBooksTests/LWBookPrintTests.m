//
//  LWBookPrintTests.m
//  Fronts whose cover is printed over the whole area.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

@import LWBooks;
@import XCTest;

/// Where words, buttons and framed covers begin.
static const int kFold = 34;
/// The size of an open book at one pixel per point.
static const int kWidth = 403, kHeight = 560;
/// The least contrast of lettering.
static const double kContrast = 4.5;
/// Edge of the squares whose mean counts as the ground of a letter. Threads and grain are finer than any stroke.
static const int kTile = 6;

/// Bindings whose nature a printed cover would hide.
static const int kKeepTheirNature[] = {1, 3, 9, 11, 12, 13, 16, 21, 23, 26, 34, 39, 41};

/// Colors of a dark, a medium and a light book.
static const uint32_t kColors[][2] = {{0x1D2A44, 0xFFFFFF}, {0x8A5A2C, 0xFFFFFF}, {0xF3ECDA, 0x1A1712}};

@interface LWBookPrintTests : XCTestCase
@end

@implementation LWBookPrintTests

- (void)setUp {
    XCTestExpectation *loaded = [self expectationWithDescription:@"loaded"];
    [LWBookRenderer.sharedRenderer paintSpineOfBook:[LWBook new] size:CGSizeMake(8, 80) scale:1 completion:^(__unused id image, __unused CGFloat titleEnd) {
        [loaded fulfill];
    }];
    [self waitForExpectations:@[loaded] timeout:10];
    UseCover(0xFFFFFF, 0x000000);
}

/// A cover made of squares in two colors.
static void UseCover(uint32_t one, uint32_t other) {
    enum { EDGE = 300, SQUARE = 25 };
    static uint32_t pixels[EDGE * EDGE];
    for (int i = 0; i < EDGE * EDGE; i++) {
        pixels[i] = 0xFF000000 | ((i % EDGE / SQUARE + i / EDGE / SQUARE) % 2 ? one : other);
    }
    book_use_cover((const uint8_t *)pixels, EDGE, EDGE);
}

static book_info Info(const char *identifier, int binding) {
    return (book_info){.id = identifier, .title = "Kunst der Unvernunft", .creator = "Hans und Petra", .binding = binding,
        .text = "Hier steht, worum es in diesem Podcast geht. Jede Woche erscheint eine neue Folge mit vielen Gästen aus aller Welt.",
        .color = kColors[0][0], .ink = kColors[0][1]};
}

/// Identifiers like those of real podcasts, the same in every run.
static NSString *Identifier(int number) {
    char identifier[BOOK_ID_BYTES];
    book_permanent_id([NSString stringWithFormat:@"podcast.example/%d/feed", number].UTF8String, identifier);
    return @(identifier);
}

/// The first identifier that prints its cover in a way on a binding.
static NSString *IdentifierWithPrint(int binding, book_print print) {
    for (int number = 0; number < 400; number++) {
        NSString *identifier = Identifier(number);
        const book_info book = Info(identifier.UTF8String, binding);
        if (book_print_of(&book) == print) {
            return identifier;
        }
    }
    return nil;
}

static NSData *Front(book_info book, int width, int height, book_layout *layout) {
    NSMutableData *pixels = [NSMutableData dataWithLength:(NSUInteger)(width * height) * 4];
    return book_paint_front(&book, width, height, 1, BOOK_BUTTON_HEIGHT, layout, pixels.mutableBytes) ? pixels : nil;
}

static double Luminance(const double channels[3]) {
    double sum = 0;
    const double shares[] = {0.0722, 0.7152, 0.2126};
    for (int i = 0; i < 3; i++) {
        const double c = channels[i] / 255;
        sum += shares[i] * (c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4));
    }
    return sum;
}

/// The least contrast between a color and any square of a picture inside an area.
static double Contrast(NSData *front, book_rect area, uint32_t ink) {
    const double letter = Luminance((double[]){ink & 255, ink >> 8 & 255, ink >> 16 & 255}) + 0.05;
    const uint8_t *bytes = front.bytes;
    double least = INFINITY;
    for (int y = (int)ceilf(area.y); y + kTile <= area.y + area.h; y += kTile) {
        for (int x = (int)ceilf(area.x); x + kTile <= area.x + area.w; x += kTile) {
            double sums[3] = {0, 0, 0};
            for (int i = 0; i < kTile * kTile; i++) {
                const uint8_t *pixel = &bytes[((y + i / kTile) * kWidth + x + i % kTile) * 4];
                for (int k = 0; k < 3; k++) sums[k] += pixel[k] / (double)(kTile * kTile);
            }
            const double ground = Luminance(sums) + 0.05;
            least = fmin(least, fmax(ground, letter) / fmin(ground, letter));
        }
    }
    return least;
}

- (void)testAPodcastAlwaysPrintsItsCoverInTheSameWay {
    // Recorded, because books already on a shelf would change with these numbers
    NSMutableString *found = [NSMutableString new];
    for (int number = 0; number < 24; number++) {
        const book_info book = Info(Identifier(number).UTF8String, 0);
        [found appendFormat:@"%d%c", book_print_of(&book), book_print_covers_fold(&book) ? 'f' : ' '];
    }
    XCTAssertEqualObjects(found, @"0 2f2f3f0 0 0 0 1f0 0 2f0 0 0 3f1 0 3f2f0 0 3 3f");
}

- (void)testAboutAThirdOfAllPodcastsPrintTheirCover {
    int counts[4] = {0}, throughFold = 0;
    const int all = 6000;
    for (int number = 0; number < all; number++) {
        const book_info book = Info(Identifier(number).UTF8String, 0);
        counts[book_print_of(&book)]++;
        throughFold += book_print_covers_fold(&book);
    }
    const double printed = all - counts[BOOK_PRINT_NONE];
    XCTAssertEqualWithAccuracy(printed / all, 0.33, 0.05);
    for (int print = BOOK_PRINT_FADING; print <= BOOK_PRINT_BANDED; print++) {
        XCTAssertGreaterThan(counts[print] / printed, 0.2, @"print %d", print);
    }
    XCTAssertGreaterThan(throughFold / printed, 0.35);
    XCTAssertLessThan(throughFold / printed, 0.75);
}

- (void)testSomeBindingsKeepTheirNature {
    for (size_t i = 0; i < sizeof kKeepTheirNature / sizeof *kKeepTheirNature; i++) {
        for (int number = 0; number < 100; number++) {
            const book_info book = Info(Identifier(number).UTF8String, kKeepTheirNature[i]);
            XCTAssertEqual(book_print_of(&book), BOOK_PRINT_NONE, @"binding %d", kKeepTheirNature[i]);
            XCTAssertFalse(book_print_covers_fold(&book));
        }
    }
}

/// Calls a block for every binding with every way of printing it has.
- (void)forEveryPrint:(void (^)(book_info book, book_print print))block {
    for (int binding = 1; binding <= BOOK_BINDINGS; binding++) {
        for (book_print print = BOOK_PRINT_FADING; print <= BOOK_PRINT_BANDED; print++) {
            NSString *identifier = IdentifierWithPrint(binding, print);
            if (identifier) block(Info(identifier.UTF8String, binding), print);
        }
    }
}

- (void)testAPrintedCoverReachesTheEdgesOfTheFrontAndTheFoldWhereItMay {
    __block int through = 0, beside = 0;
    for (int binding = 1; binding <= BOOK_BINDINGS; binding++) {
        for (int number = 0; number < 24; number++) {
            NSString *identifier = Identifier(number);
            const book_info book = Info(identifier.UTF8String, binding);
            if (book_print_of(&book) == BOOK_PRINT_NONE) continue;
            UseCover(0x000000, 0x000000);
            NSData *black = Front(book, kWidth, kHeight, NULL);
            UseCover(0xFFFFFF, 0xFFFFFF);
            NSData *white = Front(book, kWidth, kHeight, NULL);
            BOOL (^differs)(int, int) = ^(int x, int y) {
                const NSRange pixel = NSMakeRange((NSUInteger)(y * kWidth + x) * 4, 4);
                return (BOOL)![[black subdataWithRange:pixel] isEqual:[white subdataWithRange:pixel]];
            };
            if (book_print_of(&book) != BOOK_PRINT_TONED) {
                XCTAssertTrue(differs(kWidth - 2, 40), @"binding %d", binding);
                XCTAssertTrue(differs(kWidth / 2, 9), @"binding %d", binding);
                for (int x = 0; x < kFold; x++) {
                    XCTAssertEqual(differs(x, 60), book_print_covers_fold(&book), @"binding %d, column %d", binding, x);
                }
            }
            book_print_covers_fold(&book) ? through++ : beside++;
        }
    }
    XCTAssertGreaterThan(through, 20);
    XCTAssertGreaterThan(beside, 20);
}

- (void)testOtherCoversNeverEnterTheFold {
    for (int binding = 1; binding <= BOOK_BINDINGS; binding++) {
        NSString *identifier = IdentifierWithPrint(binding, BOOK_PRINT_NONE);
        XCTAssertNotNil(identifier, @"binding %d", binding);
        for (int contents = 0; contents < 2; contents++) {
            book_info book = Info(identifier.UTF8String, binding);
            book.contents = contents;
            UseCover(0x000000, 0x000000);
            NSData *black = Front(book, kWidth, kHeight, NULL);
            UseCover(0xFFFFFF, 0xFFFFFF);
            NSData *white = Front(book, kWidth, kHeight, NULL);
            for (int y = 0; y < kHeight; y++) {
                const NSRange row = NSMakeRange((NSUInteger)(y * kWidth) * 4, (NSUInteger)kFold * 4);
                XCTAssertEqualObjects([black subdataWithRange:row], [white subdataWithRange:row], @"binding %d, row %d", binding, y);
            }
        }
    }
}

- (void)testWordsAndButtonsStayRightOfTheFoldOnAPrintedCover {
    [self forEveryPrint:^(book_info book, book_print print) {
        for (int contents = 0; contents < 2; contents++) {
            for (int small = 0; small < 2; small++) {
                book.contents = contents;
                book_layout layout;
                const int width = small ? 180 : contents ? 580 : kWidth, height = small ? 250 : contents ? 892 : kHeight;
                XCTAssertNotNil(Front(book, width, height, &layout));
                XCTAssertGreaterThanOrEqual(layout.text.x, kFold);
                XCTAssertGreaterThanOrEqual(layout.actions.x, kFold);
                XCTAssertLessThanOrEqual(layout.actions.y + layout.actions.h, height, @"binding %d, print %d", book.binding, print);
            }
        }
    }];
}

- (void)testWordsAndTheCrossStayLegibleOnAnyPrintedCover {
    const uint32_t covers[][2] = {{0xFFFFFF, 0xFFFFFF}, {0, 0}, {0xFFFFFF, 0}, {0xFFE000, 0x0030FF}};
    for (size_t k = 0; k < sizeof covers / sizeof *covers; k++) {
        UseCover(covers[k][0], covers[k][1]);
        for (size_t c = 0; c < sizeof kColors / sizeof *kColors; c++) {
            for (int english = 0; english < 2; english++) {
                [self forEveryPrint:^(book_info book, book_print print) {
                    book.english = english;
                    book.color = kColors[c][0];
                    book.ink = kColors[c][1];
                    book_layout layout;
                    NSData *lettered = Front(book, kWidth, kHeight, &layout);
                    uint32_t ground, ink;
                    book_text_colors(&book, &ground, &ink);
                    XCTAssertGreaterThanOrEqual(Contrast(lettered, layout.text, ink), kContrast, @"text, binding %d, print %d, cover %zu, color %zu", book.binding, print, k, c);
                    XCTAssertGreaterThanOrEqual(Contrast(lettered, layout.actions, ink), kContrast, @"buttons, binding %d, print %d, cover %zu, color %zu", book.binding, print, k, c);
                    const book_rect cross = {layout.close.x + 13, layout.close.y + 13, layout.close.w - 26, layout.close.h - 26};
                    XCTAssertGreaterThanOrEqual(Contrast(lettered, cross, book.ink), kContrast, @"cross, binding %d, print %d, cover %zu, color %zu", book.binding, print, k, c);
                    // The margin beside the title has the same ground as the title
                    const book_rect beside = {kFold + 4, layout.text.y - 40, 16, 36};
                    XCTAssertGreaterThanOrEqual(Contrast(lettered, beside, ink), kContrast, @"title, binding %d, print %d, cover %zu, color %zu", book.binding, print, k, c);
                }];
            }
        }
    }
}

/// A word at the foot or in the lower half of a cover stays whole or disappears, but is not cut through.
- (void)testABandDoesNotCutThroughAWord {
    enum { EDGE = 300, HEIGHT = 30 };
    static uint32_t pixels[EDGE * EDGE];
    NSString *identifier = IdentifierWithPrint(4, BOOK_PRINT_BANDED);
    for (int top = 200; top <= EDGE - HEIGHT; top += 10) {
        for (int i = 0; i < EDGE * EDGE; i++) {
            const BOOL inWord = i / EDGE >= top && i / EDGE < top + HEIGHT && i % EDGE / 10 % 2;
            pixels[i] = inWord ? 0xFF000000 : 0xFFFFFFFF;
        }
        book_use_cover((const uint8_t *)pixels, EDGE, EDGE);
        const uint8_t *front = Front(Info(identifier.UTF8String, 4), kWidth, kHeight, NULL).bytes;
        // Counts the rows of the word that are seen
        int rows = 0;
        for (int y = 60; y < kHeight / 2 + 40; y++) {
            int dark = 0, light = 0;
            for (int x = 60; x < kWidth - 60; x++) {
                const int value = front[(y * kWidth + x) * 4 + 1];
                dark += value < 60;
                light += value > 190;
            }
            rows += dark > 80 && light > 80;
        }
        XCTAssertTrue(rows <= 2 || rows >= HEIGHT * 1.15, @"word at %d, %d rows", top, rows);
    }
}

- (void)testAPrintedCoverLiesUnderTheLightOfTheHinge {
    UseCover(0x808080, 0x808080);
    [self forEveryPrint:^(book_info book, book_print print) {
        if (!book_print_covers_fold(&book)) return;
        const uint8_t *row = &((const uint8_t *)Front(book, kWidth, kHeight, NULL).bytes)[60 * kWidth * 4];
        XCTAssertLessThan(row[21 * 4 + 1] + 15, row[27 * 4 + 1], @"the groove is visible, binding %d, print %d", book.binding, print);
    }];
}

- (void)testABookWithoutACoverLooksLikeOneThatPrintsNothing {
    book_use_cover(NULL, 0, 0);
    // Without lettering these bindings come in few variants, so each one also occurs among the books that print nothing
    for (NSNumber *binding in @[@10, @14]) {
        NSMutableSet<NSData *> *usual = [NSMutableSet new], *printed = [NSMutableSet new];
        for (int number = 0; number < 60; number++) {
            NSString *identifier = Identifier(number);
            book_info book = Info(identifier.UTF8String, binding.intValue);
            book.title = book.text = "";
            book.creator = NULL;
            NSData *front = Front(book, kWidth, kHeight, NULL);
            XCTAssertNotNil(front);
            [book_print_of(&book) == BOOK_PRINT_NONE ? usual : printed addObject:front];
        }
        XCTAssertGreaterThan(printed.count, 0U, @"binding %@", binding);
        XCTAssertTrue([printed isSubsetOfSet:usual], @"binding %@", binding);
    }
}

/// Pixels are premultiplied, but another host may hand over a color above its alpha. It counts as white, like bare paper.
- (void)testAColorAboveItsAlphaCountsAsWhite {
    enum { EDGE = 64 };
    static uint32_t pixels[EDGE * EDGE];
    int binding = 1;
    while (!IdentifierWithPrint(binding, BOOK_PRINT_TONED)) binding++;
    NSString *identifier = IdentifierWithPrint(binding, BOOK_PRINT_TONED);
    NSData *fronts[2];
    for (int k = 0; k < 2; k++) {
        for (int i = 0; i < EDGE * EDGE; i++) pixels[i] = k ? 0x00FFFFFF : 0xFFFFFFFF;
        XCTAssertTrue(book_use_cover((const uint8_t *)pixels, EDGE, EDGE));
        fronts[k] = Front(Info(identifier.UTF8String, binding), kWidth, kHeight, NULL);
    }
    XCTAssertNotNil(fronts[0]);
    XCTAssertEqualObjects(fronts[0], fronts[1]);
}

- (void)testAPrintedCoverIsPaintedInTime {
#if __has_feature(address_sanitizer) || __has_feature(undefined_behavior_sanitizer)
    XCTSkip(@"A sanitizer checks every access, so its time says nothing.");
#endif
    // The limit holds for the development Mac. A slower one names its factor.
    const char *factor = getenv("TIME_FACTOR");
    const double slower = factor ? atof(factor) : 1;
    NSMutableData *pixels = [NSMutableData dataWithLength:806 * 1120 * 4];
    [self forEveryPrint:^(book_info book, book_print print) {
        double best = INFINITY;
        for (int run = 0; run < 5; run++) {
            const uint64_t start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID);
            book_paint_front(&book, 403, 560, 2, BOOK_BUTTON_HEIGHT, NULL, pixels.mutableBytes);
            best = fmin(best, (double)(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start) / 1e6);
        }
        XCTAssertLessThan(best, 40 * slower, @"binding %d, print %d", book.binding, print);
    }];
}

@end
