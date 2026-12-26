//
//  LWDotMatrixTests.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

@import XCTest;
#import "LWDotMatrix.h"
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
    XCTAssertEqualObjects(LWNameFont(8).familyName, @"Zen Dots");
    for (NSString *licence in @[@"JetBrainsMono-OFL", @"ZenDots-OFL"]) {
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

@end
