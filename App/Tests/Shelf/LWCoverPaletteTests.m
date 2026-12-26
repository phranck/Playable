//
//  LWCoverPaletteTests.m
//  Which colors a book takes from its cover or its name, and how long it keeps them.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <XCTest/XCTest.h>
#import "LWCoverPalette.h"
#import "Macros.h"
@import LWBooks;

/// White, as the lettering of a dark book.
static const uint32_t kWhite = 0xFFFFFF;

/// The edge of the generated covers in pixels, a multiple of the 48 a cover is reduced to.
static const size_t kEdge = 480;

/// The edge a cover is reduced to. Covers of this size are quick to compute, for tests that need many.
static const size_t kReducedEdge = 48;

/// The most podcasts whose colors are kept.
static const NSUInteger kStoreLimit = 2000;

/// How far a channel may be off after a cover was scaled and its pixels gathered.
static const int kTolerance = 3;

/// How long a test waits for the store to be written, in seconds.
static const NSTimeInterval kStoreTimeout = 5;

/// The pause between two looks at the store, in seconds.
static const NSTimeInterval kStorePollInterval = 0.005;

/// One horizontal band of a generated cover.
typedef struct {
    /// The color as `0xRRGGBB`.
    uint32_t color;
    /// The share of the height in percent. The shares of a cover add up to `100` or less, and the rest stays
    /// transparent.
    size_t percent;
} LWBand;

/**
 The rules for the colors of a book on generated covers.

 The covers of real podcasts belong to their makers and are not in the repository, so each test paints a cover
 with the proportions that matter.
 */
@interface LWCoverPaletteTests : XCTestCase
/// A folder of its own for each test, removed afterwards.
@property (nonatomic, strong) NSURL *folder;
@end

@implementation LWCoverPaletteTests

- (void)setUp {
    self.folder = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString]];
}

- (void)tearDown {
    [NSFileManager.defaultManager removeItemAtURL:self.folder error:nil];
}

// MARK: - Fixtures

/// The file a test's palettes share.
- (NSURL *)storeURL {
    return [self.folder URLByAppendingPathComponent:@"CoverColors.plist"];
}

/**
 Paints a cover of horizontal bands.
 @param bands The bands from top to bottom.
 @param count The number of bands.
 @param edge  The edge of the square cover in pixels.
 @return The cover, released with the current autorelease pool.
 */
- (CGImageRef)coverWithBands:(const LWBand *)bands count:(size_t)count edge:(size_t)edge {
    let space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    let context = CGBitmapContextCreate(NULL, edge, edge, 8, 0, space, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    size_t top = 0;
    for (size_t index = 0; index < count; index++) {
        let color = bands[index].color;
        let height = edge * bands[index].percent / 100;
        CGContextSetRGBFillColor(context, (color >> 16) / 255.0, ((color >> 8) & 0xFF) / 255.0, (color & 0xFF) / 255.0, 1);
        CGContextFillRect(context, CGRectMake(0, top, edge, height));
        top += height;
    }
    let image = CGBitmapContextCreateImage(context);
    CGContextRelease(context);
    CGColorSpaceRelease(space);
    return (CGImageRef)CFAutorelease(image);
}

/// The colors a fresh palette without a store gives a cover of these bands.
- (LWCoverColors)colorsOfBands:(const LWBand *)bands count:(size_t)count {
    let palette = [[LWCoverPalette alloc] initWithStoreURL:nil];
    return [palette colorsForPodcast:@"podcast" name:@"Podcast" cover:[self coverWithBands:bands count:count edge:kEdge]];
}

/// The colors of a cover in one color.
- (LWCoverColors)colorsOfColor:(uint32_t)color {
    return [self colorsOfBands:&(LWBand){color, 100} count:1];
}

/// Fails where a channel of `color` is further than `kTolerance` from `expected`.
- (void)assertColor:(uint32_t)color isCloseTo:(uint32_t)expected {
    for (int shift = 0; shift <= 16; shift += 8) {
        let difference = abs((int)((color >> shift) & 0xFF) - (int)((expected >> shift) & 0xFF));
        XCTAssertLessThanOrEqual(difference, kTolerance, @"#%06x instead of #%06x", color, expected);
    }
}

// MARK: - Ground

- (void)testTheLargestColorBecomesTheGround {
    LWBand bands[] = {{0xD2252C, 40}, {0x22356B, 60}};
    [self assertColor:[self colorsOfBands:bands count:2].ground isCloseTo:0x22356B];
}

- (void)testWhiteGivesWayToAColorWhereTheCoverIsNotMostlyLight {
    LWBand bands[] = {{0xFFFFFF, 50}, {0xEA7A30, 50}};
    [self assertColor:[self colorsOfBands:bands count:2].ground isCloseTo:0xEA7A30];
}

- (void)testBlackGivesWayToAColorBelowSeventyPercent {
    LWBand bands[] = {{0x000000, 65}, {0x3266AD, 35}};
    [self assertColor:[self colorsOfBands:bands count:2].ground isCloseTo:0x3266AD];
}

- (void)testBlackStaysFromSeventyPercent {
    LWBand bands[] = {{0x0F0F10, 75}, {0x3266AD, 25}};
    [self assertColor:[self colorsOfBands:bands count:2].ground isCloseTo:0x0F0F10];
}

/// Fails where a book is not light with dark lettering.
- (void)assertLight:(LWCoverColors)colors {
    XCTAssertGreaterThan(LWCoverColorsContrast(colors.ground, 0x000000), 14, @"#%06x", colors.ground);
    XCTAssertGreaterThan(LWCoverColorsContrast(colors.ink, kWhite), 14, @"#%06x", colors.ink);
}

- (void)testAMostlyWhiteCoverGivesAWhiteBookWithABreathOfItsColor {
    LWBand bands[] = {{0xFFFFFF, 60}, {0xEA7A30, 40}};
    let colors = [self colorsOfBands:bands count:2];
    [self assertLight:colors];
    XCTAssertGreaterThan(colors.ground >> 16, colors.ground & 0xFF, @"warm like the orange, #%06x", colors.ground);
    XCTAssertLessThan((colors.ground >> 16) - (colors.ground & 0xFF), 0x14U, @"still white, #%06x", colors.ground);
}

/// Pure white would leave nothing of the light on the book, and nothing of the book on the white shelf.
- (void)testAWhiteCoverDoesNotGiveAPureWhiteBook {
    [self assertColor:[self colorsOfColor:0xFFFFFF].ground isCloseTo:0xF0F0F0];
}

/// White that is the largest color without covering enough for a light cover is no purer than on a white one.
- (void)testAHalfWhiteAndHalfBlackCoverDoesNotGiveAPureWhiteBook {
    for (int white = 51; white <= 56; white++) {
        LWBand bands[] = {{0xFFFFFF, white}, {0x000000, 100 - white}};
        [self assertColor:[self colorsOfBands:bands count:2].ground isCloseTo:0xF0F0F0];
    }
}

- (void)testAPaleCoverKeepsItsColor {
    let ground = [self colorsOfColor:0xCFE6F5].ground;
    [self assertLight:[self colorsOfColor:0xCFE6F5]];
    XCTAssertGreaterThan(ground & 0xFF, (ground >> 16) + 0x14, @"#%06x", ground);
}

/// The first identifier that is or is not light by itself.
static NSString *Book(BOOL prefersLight) {
    for (int number = 0;; number++) {
        let book = [NSString stringWithFormat:@"book-%d", number];
        if (book_prefers_light(book.UTF8String) == prefersLight) return book;
    }
}

- (void)testSomeDarkCoversGiveALightBookInTheirColor {
    let palette = [[LWCoverPalette alloc] initWithStoreURL:nil];
    let cover = [self coverWithBands:&(LWBand){0x22356B, 100} count:1 edge:kEdge];
    let colors = [palette colorsForPodcast:Book(YES) name:@"Podcast" cover:cover];
    [self assertLight:colors];
    XCTAssertGreaterThan(colors.ground & 0xFF, (colors.ground >> 16) + 0x10, @"blue like the cover, #%06x", colors.ground);
    [self assertColor:[palette colorsForPodcast:Book(NO) name:@"Podcast" cover:cover].ground isCloseTo:0x22356B];
}

- (void)testAboutOneInSevenBooksIsLightByItself {
    int light = 0;
    for (int number = 0; number < 7000; number++) light += book_prefers_light([NSString stringWithFormat:@"%d", number].UTF8String);
    XCTAssertEqualWithAccuracy(light, 1000, 150);
    XCTAssertFalse(book_prefers_light(NULL));
}

/// A live podcast has an identifier of its own, but the book of its feed.
- (void)testALivePodcastHasTheColorsOfItsBook {
    let palette = [[LWCoverPalette alloc] initWithStoreURL:nil];
    let cover = [self coverWithBands:&(LWBand){0x22356B, 100} count:1 edge:kEdge];
    let live = Book(NO), book = Book(YES);
    let own = [palette colorsForPodcast:live name:@"Podcast" cover:cover];
    [palette useBook:book forPodcast:live];
    let colors = [palette colorsForPodcast:live name:@"Podcast" cover:cover];
    XCTAssertNotEqual(colors.ground, own.ground);
    XCTAssertEqual(colors.ground, [palette colorsForPodcast:book name:@"Podcast" cover:cover].ground);
    XCTAssertEqual([palette colorsForPodcast:live name:@"Podcast" cover:NULL].ground, colors.ground, @"kept");
}

/// Faces and shadows are often larger than the color a cover is recognized by.
- (void)testAStrongColorBeatsALargerDullOneNextToWhite {
    LWBand bands[] = {{0xFDFAEB, 50}, {0xCDC1AD, 25}, {0xE87631, 20}, {0x60533C, 5}};
    [self assertColor:[self colorsOfBands:bands count:4].ground isCloseTo:0xE87631];
}

- (void)testTransparentPixelsDoNotCount {
    LWBand band = {0x22356B, 20};
    [self assertColor:[self colorsOfBands:&band count:1].ground isCloseTo:0x22356B];
}

// MARK: - Lettering

- (void)testADarkGroundGetsWhiteLettering {
    XCTAssertEqual([self colorsOfColor:0x262626].ink, kWhite);
}

/// The design letters this yellow in `#1a1500`.
- (void)testALightGroundGetsAVeryDarkShadeOfItself {
    let ink = [self colorsOfColor:0xFFCC00].ink;
    XCTAssertNotEqual(ink, 0u, @"black instead of a shade of yellow");
    for (int shift = 0; shift <= 16; shift += 8) {
        XCTAssertEqualWithAccuracy((double)((ink >> shift) & 0xFF), (double)((0x1A1500 >> shift) & 0xFF), 8, @"#%06x", ink);
    }
}

- (void)testBlackAndWhiteHaveTheKnownContrast {
    XCTAssertEqualWithAccuracy(LWCoverColorsContrast(0x000000, 0xFFFFFF), 21, 0.001);
    XCTAssertEqualWithAccuracy(LWCoverColorsContrast(0xFFFFFF, 0x767676), 4.54, 0.01);
}

- (void)testEveryGroundReachesTheContrast {
    for (uint32_t red = 0; red <= 0xFF; red += 0x11) {
        for (uint32_t green = 0; green <= 0xFF; green += 0x11) {
            for (uint32_t blue = 0; blue <= 0xFF; blue += 0x11) {
                uint8_t pixel[] = {(uint8_t)red, (uint8_t)green, (uint8_t)blue, 0xFF};
                for (NSString *book in @[Book(NO), Book(YES)]) {
                    LWCoverColors colors = {0, 0};
                    XCTAssertTrue(LWCoverColorsFromPixels(book, pixel, 1, &colors));
                    XCTAssertGreaterThanOrEqual(LWCoverColorsContrast(colors.ground, colors.ink), 4.5,
                                                @"#%02x%02x%02x", red, green, blue);
                }
            }
        }
    }
}

// MARK: - Without a cover

- (void)testABookWithoutACoverTakesItsColorsFromTheName {
    let palette = [[LWCoverPalette alloc] initWithStoreURL:nil];
    let first = [palette colorsForPodcast:@"1" name:@"Freak Show" cover:NULL];
    let again = [palette colorsForPodcast:@"2" name:@"Freak Show" cover:NULL];
    let other = [palette colorsForPodcast:@"3" name:@"Chaosradio" cover:NULL];
    XCTAssertEqual(first.ground, again.ground);
    XCTAssertNotEqual(first.ground, other.ground);
}

/// The two encodings of the same accent come from different feeds and look the same to a reader.
- (void)testANameKeepsItsColorsHoweverItsAccentsAreEncoded {
    XCTAssertEqual(LWCoverColorsFromName(@"podcast", @"H\u00F6rchaos").ground, LWCoverColorsFromName(@"podcast", @"Ho\u0308rchaos").ground);
}

- (void)testEveryNameReachesTheContrast {
    for (int index = 0; index < 2000; index++) {
        let colors = LWCoverColorsFromName(@(index).stringValue, [NSString stringWithFormat:@"%d", index]);
        XCTAssertGreaterThanOrEqual(LWCoverColorsContrast(colors.ground, colors.ink), 4.5, @"%d", index);
    }

    let empty = LWCoverColorsFromName(@"", @"");
    XCTAssertGreaterThanOrEqual(LWCoverColorsContrast(empty.ground, empty.ink), 4.5);
}

- (void)testACompletelyTransparentCoverCountsAsNone {
    let palette = [[LWCoverPalette alloc] initWithStoreURL:nil];
    let colors = [palette colorsForPodcast:@"1" name:@"Freak Show" cover:[self coverWithBands:NULL count:0 edge:kEdge]];
    XCTAssertEqual(colors.ground, LWCoverColorsFromName(@"1", @"Freak Show").ground);
}

// MARK: - Store

/// Fails where no fresh palette that only knows the file answers with `ground` before the time is up.
- (void)waitForStoredGround:(uint32_t)ground ofPodcast:(NSString *)identifier {
    let deadline = [NSDate dateWithTimeIntervalSinceNow:kStoreTimeout];
    while ([[[LWCoverPalette alloc] initWithStoreURL:self.storeURL] colorsForPodcast:identifier name:@"" cover:NULL].ground != ground) {
        if (deadline.timeIntervalSinceNow < 0) {
            XCTFail(@"#%06x was not stored for %@", ground, identifier);
            return;
        }
        [NSThread sleepForTimeInterval:kStorePollInterval];
    }
}

- (void)testTheColorsAreThereAtTheNextLaunchWithoutTheCover {
    let palette = [[LWCoverPalette alloc] initWithStoreURL:self.storeURL];
    let colors = [palette colorsForPodcast:@"1" name:@"Podcast" cover:[self coverWithBands:&(LWBand){0x22356B, 100} count:1 edge:kEdge]];
    [self waitForStoredGround:colors.ground ofPodcast:@"1"];
}

- (void)testANewCoverReplacesTheColors {
    let palette = [[LWCoverPalette alloc] initWithStoreURL:self.storeURL];
    [palette colorsForPodcast:@"1" name:@"Podcast" cover:[self coverWithBands:&(LWBand){0x22356B, 100} count:1 edge:kEdge]];
    let colors = [palette colorsForPodcast:@"1" name:@"Podcast" cover:[self coverWithBands:&(LWBand){0xD2252C, 100} count:1 edge:kEdge]];
    [self assertColor:colors.ground isCloseTo:0xD2252C];
    [self waitForStoredGround:colors.ground ofPodcast:@"1"];
}

/// Two almost equal colors compete here, so any other size would tip the balance if it were computed again.
- (void)testTheSameCoverAtAnotherSizeKeepsItsColors {
    let palette = [[LWCoverPalette alloc] initWithStoreURL:nil];
    LWBand bands[] = {{0x22356B, 50}, {0xD2252C, 50}};
    LWBand tipped[] = {{0x22356B, 49}, {0xD2252C, 51}};
    let first = [palette colorsForPodcast:@"1" name:@"Podcast" cover:[self coverWithBands:bands count:2 edge:kEdge]];
    let second = [palette colorsForPodcast:@"1" name:@"Podcast" cover:[self coverWithBands:tipped count:2 edge:200]];
    XCTAssertEqual(first.ground, second.ground);
    XCTAssertEqual(first.ink, second.ink);
}

- (void)testADamagedStoreCountsAsEmptyAndIsReplaced {
    [NSFileManager.defaultManager createDirectoryAtURL:self.folder withIntermediateDirectories:YES attributes:nil error:nil];
    [[@"bplist00 broken" dataUsingEncoding:NSUTF8StringEncoding] writeToURL:self.storeURL atomically:YES];
    let palette = [[LWCoverPalette alloc] initWithStoreURL:self.storeURL];
    XCTAssertEqual([palette colorsForPodcast:@"1" name:@"Podcast" cover:NULL].ground, LWCoverColorsFromName(@"1", @"Podcast").ground);
    let colors = [palette colorsForPodcast:@"1" name:@"Podcast" cover:[self coverWithBands:&(LWBand){0x22356B, 100} count:1 edge:kEdge]];
    [self waitForStoredGround:colors.ground ofPodcast:@"1"];
}

/// A readable file with wrong contents: values of another type or length, and a pair nobody could read.
- (void)testDamagedEntriesAreIgnored {
    let cover = [self coverWithBands:&(LWBand){0x22356B, 100} count:1 edge:kEdge];
    let colors = [[[LWCoverPalette alloc] initWithStoreURL:self.storeURL] colorsForPodcast:@"1" name:@"" cover:cover];
    [self waitForStoredGround:colors.ground ofPodcast:@"1"];
    NSData *intact = [NSDictionary dictionaryWithContentsOfURL:self.storeURL error:nil][@"1"];
    let entries = @{@"text": @"blue", @"short": [NSData dataWithBytes:"abc" length:3],
                    @"unreadable": [NSMutableData dataWithLength:intact.length]};
    XCTAssertTrue([entries writeToURL:self.storeURL error:nil]);
    let palette = [[LWCoverPalette alloc] initWithStoreURL:self.storeURL];
    for (NSString *identifier in entries) {
        XCTAssertEqual([palette colorsForPodcast:identifier name:@"Podcast" cover:NULL].ground,
                       LWCoverColorsFromName(identifier, @"Podcast").ground, @"%@", identifier);
    }
}

/// Browsing the directory shows far more podcasts than anybody keeps. The file must not grow with each one, and
/// the listener's own podcasts must not go before those merely browsed past.
- (void)testAFullStoreDropsWhatWasUnusedForLongestAlsoAfterARestart {
    // Few visible pixels keep the 2000 computations short.
    let cover = [self coverWithBands:&(LWBand){0x22356B, 5} count:1 edge:kReducedEdge];
    let before = [[LWCoverPalette alloc] initWithStoreURL:self.storeURL];
    for (NSUInteger index = 0; index < kStoreLimit - 1; index++) {
        [before colorsForPodcast:@(index).stringValue name:@"" cover:cover];
    }
    [before colorsForPodcast:@"0" name:@"" cover:NULL];
    let ground = [before colorsForPodcast:@"last" name:@"" cover:cover].ground;
    [self waitForStoredGround:ground ofPodcast:@"last"];

    let after = [[LWCoverPalette alloc] initWithStoreURL:self.storeURL];
    [after colorsForPodcast:@"new" name:@"" cover:cover];
    [after colorsForPodcast:@"newer" name:@"" cover:cover];
    [self waitForStoredGround:ground ofPodcast:@"newer"];

    let stored = [NSDictionary dictionaryWithContentsOfURL:self.storeURL error:nil];
    XCTAssertEqual(stored.count, kStoreLimit);
    for (NSString *identifier in @[@"0", @"3", @"last", @"new", @"newer"]) {
        XCTAssertNotNil(stored[identifier], @"%@", identifier);
    }
    for (NSString *identifier in @[@"1", @"2"]) {
        XCTAssertNil(stored[identifier], @"%@", identifier);
    }
}

/// Meant for the thread sanitizer, which reports every missing lock. Without it this test can pass by luck.
- (void)testManyThreadsMayAskAtOnce {
    let palette = [[LWCoverPalette alloc] initWithStoreURL:self.storeURL];
    let cover = [self coverWithBands:&(LWBand){0x22356B, 100} count:1 edge:kEdge];
    let expected = [palette colorsForPodcast:@"0" name:@"Podcast" cover:cover];
    dispatch_apply(200, DISPATCH_APPLY_AUTO, ^(size_t index) {
        let identifier = [NSString stringWithFormat:@"%zu", index % 5];
        XCTAssertEqual([palette colorsForPodcast:identifier name:@"Podcast" cover:cover].ground, expected.ground);
    });
    [self waitForStoredGround:expected.ground ofPodcast:@"4"];
}

- (void)testMixingFollowsWhatTheEyeSees {
    XCTAssertEqual(LWCoverColorsMix(0x123456, 0xFFFFFF, 0), 0xFFFFFFU);
    XCTAssertEqual(LWCoverColorsMix(0x123456, 0xFFFFFF, 1), 0x123456U);
    // The middle between black and white in OKLab is darker than in sRGB.
    XCTAssertEqual(LWCoverColorsMix(0x000000, 0xFFFFFF, 0.5), 0x636363U);
}

@end
