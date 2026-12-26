//
//  LWDotMatrixTests.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

@import XCTest;
#import "LWDotMatrix.h"
#import "LWReadout.h"
#import "Macros.h"

/// The lettering of the player's displays.
@interface LWDotMatrixTests : XCTestCase
@end

@implementation LWDotMatrixTests

/// The bytes of a picture, so that two can be compared.
static NSData *bytes(LWDotPicture *picture) {
    id image = picture.image;
    return CFBridgingRelease(CGDataProviderCopyData(CGImageGetDataProvider((__bridge CGImageRef)image)));
}

static LWDotPicture *written(NSString *text, LWFace face) {
    let picture = [[LWDotPicture alloc] initWithColumns:120 rows:[LWDotPicture rowsOfFace:face] phosphor:LWPhosphorBlue];
    [picture write:text column:0 row:0 face:face tone:LWToneNormal];
    return picture;
}

- (void)testTheAppBringsTheFacesOfTheDevice {
    XCTAssertEqualObjects(LWCaptionFont(8).familyName, @"JetBrains Mono");
    XCTAssertEqualObjects(LWNameFont(8).fontName, @"BarlowCondensed-SemiBold");
    for (NSString *licence in @[@"JetBrainsMono-OFL", @"BarlowCondensed-OFL"]) {
        XCTAssertNotNil([NSBundle.mainBundle URLForResource:licence withExtension:@"txt"], @"%@", licence);
    }
}

- (void)testAPictureHasOnePixelPerDot {
    let picture = [[LWDotPicture alloc] initWithColumns:221 rows:31 phosphor:LWPhosphorAmber];
    id image = picture.image;
    XCTAssertEqual(CGImageGetWidth((__bridge CGImageRef)image), 221u);
    XCTAssertEqual(CGImageGetHeight((__bridge CGImageRef)image), 31u);
}

- (void)testATextTakesTheRoomItSays {
    XCTAssertEqual([LWDotPicture columnsOfText:@"" size:1], 0);
    XCTAssertEqual([LWDotPicture columnsOfText:@"ABC" size:1], 3 * LWCellColumns - 1);
    XCTAssertGreaterThan([LWDotPicture columnsOfText:@"ABC" face:LWFaceName], 0);
}

- (void)testGermanLettersHaveTheirOwnDots {
    for (NSArray<NSString *> *pair in @[@[@"Ä", @"A"], @[@"ö", @"o"], @[@"Ü", @"U"], @[@"ß", @"s"]]) {
        XCTAssertNotEqualObjects(bytes(written(pair[0], LWFaceSmall)), bytes(written(pair[1], LWFaceSmall)), @"%@", pair[0]);
    }
}

/// The lowest row in which a name lights a dot.
static NSInteger lowestRow(NSString *name) {
    let picture = written(name, LWFaceName);
    NSData *data = bytes(picture);
    const uint32_t *dots = data.bytes;
    for (NSInteger place = picture.columns * picture.rows - 1; place >= 0; place--) if (dots[place]) return place / picture.columns;
    return -1;
}

/// Outlines without smoothing can slip by a row. Below the line a colon reads as a semicolon.
- (void)testAColonInANameStandsOnTheLineOfItsLetters {
    XCTAssertEqual(lowestRow(@":"), lowestRow(@"H"));
    XCTAssertGreaterThan(lowestRow(@";"), lowestRow(@"H"));
}

/// The first column in which a name lights a dot.
static NSInteger firstColumn(NSString *name) {
    let picture = written(name, LWFaceName);
    NSData *data = bytes(picture);
    const uint32_t *dots = data.bytes;
    for (NSInteger column = 0; column < picture.columns; column++) for (NSInteger row = 0; row < picture.rows; row++) if (dots[row * picture.columns + column]) return column;
    return -1;
}

/// The last column in which a name lights a dot.
static NSInteger lastColumn(NSString *name) {
    let picture = written(name, LWFaceName);
    NSData *data = bytes(picture);
    const uint32_t *dots = data.bytes;
    for (NSInteger column = picture.columns - 1; column >= 0; column--) for (NSInteger row = 0; row < picture.rows; row++) if (dots[row * picture.columns + column]) return column;
    return -1;
}

- (void)testANameBeginsOnTheLineOfTheTextBelow {
    for (NSString *name in @[@"CRE", @"Logbuch", @"Technik", @"Jung", @"Wrint", @"Äpfel", @"1984", @"iPod"]) XCTAssertEqual(firstColumn(name), 0, @"%@", name);
}

/// Its first letter reaches before its place and its last one beyond its own.
- (void)testANameKeepsItsLastDots {
    let name = @"jaï", wide = [name stringByAppendingString:@" "];
    XCTAssertGreaterThanOrEqual([LWDotPicture columnsOfText:name face:LWFaceName], lastColumn(wide) + 1);
}

/// Names from all over the world, as the podcast directory has them.
static NSArray<NSString *> *namesOfTheWorld(void) {
    return @[@"Привет, мир! Живой эфир", @"Ελληνική Ραδιοφωνία Ψυχή", @"東京ポッドキャスト 日本語", @"한국어 팟캐스트 라디오", @"中文播客节目 第12回", @"بودكاست عربي", @"פודקאסט ישראל", @"हिन्दी पॉडकास्ट", @"พอดแคสต์ไทย", @"Radio 東京 Live 🎙", @"FM שלום 12 עולם", @"Tiếng Việt mỗi ngày", @"Chuyện của người Hà Nội"];
}

- (void)testNoScriptTurnsIntoQuestionMarks {
    for (NSNumber *face in @[@(LWFaceSmall), @(LWFaceName)]) {
        let seen = [NSMutableSet<NSData *> new];
        for (NSString *text in @[@"?", @"я", @"ж", @"λ", @"ψ", @"東", @"京", @"한", @"ع", @"ש", @"ह", @"ท", @"🎙"]) [seen addObject:bytes(written(text, face.integerValue))];
        XCTAssertEqual(seen.count, 13U, @"Each one looks different, and none like a question mark");
        XCTAssertFalse([seen containsObject:bytes(written(@"", face.integerValue))]);
    }
}

/// How much of the dots shines in some columns of a text in the small face.
static double LWLight(NSString *text, double from, double to) {
    let columns = [LWDotPicture columnsOfText:text face:LWFaceSmall];
    let picture = [[LWDotPicture alloc] initWithColumns:columns rows:LWLineRows phosphor:LWPhosphorBlue];
    [picture write:text column:0 row:0 face:LWFaceSmall tone:LWToneNormal];
    const uint8_t *all = bytes(picture).bytes;
    double light = 0;
    for (NSInteger row = 0; row < LWLineRows; row++) for (NSInteger column = (NSInteger)(from * columns); column < (NSInteger)(to * columns); column++) light += all[(row * columns + column) * 4];
    return light;
}

- (void)testNoLetterLosesItsMarks {
    for (NSString *letters in @[@"e ê ế ề ể ễ ệ é è ẻ ẽ ẹ", @"o ô ố ồ ổ ỗ ộ ơ ớ ờ ở ỡ ợ", @"u ư ứ ừ ử ữ ự ủ ũ ụ", @"E Ê Ế Ề Ể Ễ Ệ", @"g ĝ", @"x x̂"]) {
        let all = [letters componentsSeparatedByString:@" "];
        let seen = [NSMutableSet<NSData *> new];
        for (NSString *letter in all) [seen addObject:bytes(written(letter, LWFaceSmall))];
        XCTAssertEqual(seen.count, all.count, @"%@", letters);
    }
    XCTAssertEqualObjects(bytes(written(@"e\u0302", LWFaceSmall)), bytes(written(@"ê", LWFaceSmall)), @"The same letter, written in two parts");
}

- (void)testWordsFromTheRightKeepTheirOrderAfterLatinLetters {
    // Read from the right: the broad letters come first, then the number, then the small ones.
    XCTAssertGreaterThan(LWLight(@"FM ששששששששש 12 ייייייייי", 0.6, 1), 1.5 * LWLight(@"FM ייייייייי 12 ששששששששש", 0.6, 1));
}

- (void)testAWideLetterTakesTheRoomItSays {
    for (NSString *text in namesOfTheWorld()) {
        let columns = [LWDotPicture columnsOfText:text face:LWFaceSmall];
        let exact = [[LWDotPicture alloc] initWithColumns:columns rows:LWLineRows phosphor:LWPhosphorBlue], wide = [[LWDotPicture alloc] initWithColumns:columns + 30 rows:LWLineRows phosphor:LWPhosphorBlue];
        for (LWDotPicture *picture in @[exact, wide]) [picture write:text column:0 row:0 face:LWFaceSmall tone:LWToneNormal];
        const uint8_t *all = bytes(wide).bytes;
        for (NSInteger row = 0; row < LWLineRows; row++) for (NSInteger column = columns; column < columns + 30; column++) {
            XCTAssertEqual(all[(row * (columns + 30) + column) * 4 + 3], 0, @"%@ reaches further", text);
        }
    }
    XCTAssertEqual([LWDotPicture columnsOfText:@"AB" face:LWFaceSmall] * 5, [LWDotPicture columnsOfText:@"AB" size:5]);
    XCTAssertEqual([LWDotPicture columnsOfText:@"東" face:LWFaceSmall] * 5, [LWDotPicture columnsOfText:@"東" size:5]);
}

/// `TEST_RUNNER_SHELF_PICTURES=1 Scripts/run-tests.sh LWDotMatrixTests/testPictureOfScripts`
- (void)testPictureOfScripts {
    XCTSkipUnless(NSProcessInfo.processInfo.environment[@"SHELF_PICTURES"], @"Only on request");

    let names = namesOfTheWorld();
    let rows = (NSInteger)names.count * 34 + 4;
    let picture = [[LWDotPicture alloc] initWithColumns:250 rows:rows phosphor:LWPhosphorBlue];
    [names enumerateObjectsUsingBlock:^(NSString *name, NSUInteger place, BOOL *stop) {
        [picture write:name column:4 row:(NSInteger)place * 34 + 2 face:LWFaceName tone:LWToneBright];
        [picture write:name column:4 row:(NSInteger)place * 34 + 23 face:LWFaceSmall tone:LWToneNormal];
    }];
    let field = [LWDotField fieldWithColumns:250 rows:rows];
    let layer = [LWDotField pictureLayerAtColumn:0 row:0 columns:250 rows:rows];
    layer.contents = picture.image;
    [field.dots addSublayer:layer];
    let size = field.bounds.size;
    let image = LWImage(CGSizeMake(size.width * 2, size.height * 2), ^(CGContextRef context) {
        // Layers draw their pictures from the bottom.
        CGContextTranslateCTM(context, 0, size.height * 2);
        CGContextScaleCTM(context, 2, -2);
        CGContextSetInterpolationQuality(context, kCGInterpolationNone);
        [field renderInContext:context];
    });
    let folder = [NSFileManager.defaultManager.temporaryDirectory URLByAppendingPathComponent:@"Shelf"];
    [NSFileManager.defaultManager createDirectoryAtURL:folder withIntermediateDirectories:YES attributes:nil error:nil];
    let bitmap = [[NSBitmapImageRep alloc] initWithCGImage:(__bridge CGImageRef)image];
    XCTAssertTrue([[bitmap representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToURL:[folder URLByAppendingPathComponent:@"scripts.png"] atomically:YES]);
}

- (void)testEveryDigitLooksDifferent {
    let seen = [NSMutableSet<NSData *> new];
    for (NSUInteger digit = 0; digit < 10; digit++) [seen addObject:bytes(written(@(digit).stringValue, LWFaceNumber))];
    XCTAssertEqual(seen.count, 10u);
}

- (void)testAColorChangesEveryDisplay {
    let field = [LWDotField fieldWithColumns:31 rows:20];
    field.phosphor = LWPhosphorAmber;
    XCTAssertEqual(field.phosphor, LWPhosphorAmber);
    XCTAssertNotEqualObjects([LWDotField restColor:LWPhosphorAmber], [LWDotField restColor:LWPhosphorBlue]);
}

/// A bar fades evenly from its root to 60 % of its light at the outer end, whichever way it grows and in every color.
- (void)testABarFadesTowardsItsOuterEnd {
    for (NSNumber *phosphor in @[@(LWPhosphorBlue), @(LWPhosphorWhite), @(LWPhosphorAmber)]) {
        for (NSNumber *middle in @[@NO, @YES]) {
            let levels = [LWLevels new];
            for (NSUInteger band = 0; band < LWBandCount; band++) levels->bands[band] = 1;
            let picture = [[LWDotPicture alloc] initWithColumns:4 * LWBandCount rows:40 phosphor:phosphor.integerValue];
            LWDrawBars(picture, levels, LWBandCount, 0, 0, 40, middle.boolValue);
            NSData *data = bytes(picture);
            const uint32_t *dots = data.bytes;
            double (^green)(NSInteger) = ^(NSInteger row) { return (double)((dots[row * picture.columns] >> 8) & 0xFF); };
            NSInteger root = middle.boolValue ? 19 : 39;
            XCTAssertEqualWithAccuracy(green(0) / green(root), 0.6, 0.02);
            XCTAssertEqualWithAccuracy(green(root / 2) / green(root), 0.8, 0.03);
            if (middle.boolValue) XCTAssertEqual(green(39), green(0));
        }
    }
}

@end
