//
//  LWChaptersFileTests.m
//  Chapters out of a file that somebody else has written.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <XCTest/XCTest.h>
#import "LWChaptersFile.h"

@interface LWChaptersFileTests : XCTestCase
@end

@implementation LWChaptersFileTests

- (NSArray<LWEpisodeChapter *> *)read:(NSString *)json {
    return LWChaptersFromFile([json dataUsingEncoding:NSUTF8StringEncoding], [NSURL URLWithString:@"https://example.com/chapters/1.json"]);
}

- (void)testChaptersComeInTheirOrderWithTitleTimeAndLink {
    NSArray<LWEpisodeChapter *> *chapters = [self read:@"{\"version\":\"1.2.0\",\"chapters\":["
                                             "{\"startTime\":65.5,\"title\":\"Zweites &amp; <b>mehr</b>\",\"url\":\"/mehr\"},{\"startTime\":0,\"title\":\"Anfang\"}]}"];
    XCTAssertEqualObjects([chapters valueForKey:@"title"], (@[@"Anfang", @"Zweites & mehr"]));
    XCTAssertEqual(chapters[1].start, 65.5);
    XCTAssertEqualObjects(chapters[1].address.absoluteString, @"https://example.com/mehr");
    XCTAssertNil(chapters[0].address);
}

- (void)testWhatIsNoChapterIsLeftOut {
    NSArray<LWEpisodeChapter *> *chapters = [self read:@"{\"chapters\":[null,7,[],{\"title\":\"Ohne Zeit\"},{\"startTime\":5},{\"startTime\":\"5\",\"title\":\"Text\"},"
                                             "{\"startTime\":-1,\"title\":\"Davor\"},{\"startTime\":1e300,\"title\":\"Nie\"},{\"startTime\":3,\"title\":{}},"
                                             "{\"startTime\":4,\"title\":\"Versteckt\",\"toc\":false},{\"startTime\":6,\"title\":\"Gut\",\"url\":\"javascript:alert(1)\"}]}"];
    XCTAssertEqualObjects([chapters valueForKey:@"title"], @[@"Gut"]);
    XCTAssertNil(chapters[0].address);
}

- (void)testAnyOtherFileHasNone {
    for (NSString *other in @[@"", @"<html>", @"[]", @"7", @"null", @"{}", @"{\"chapters\":{}}", @"{\"chapters\":null}"]) XCTAssertEqualObjects([self read:other], @[], @"%@", other);
}

- (void)testAFloodOfChaptersEnds {
    NSMutableArray *many = NSMutableArray.new;
    for (NSUInteger i = 0; i < 5000; i++) [many addObject:@{@"startTime": @(i), @"title": @"x"}];
    NSData *data = [NSJSONSerialization dataWithJSONObject:@{@"chapters": many} options:0 error:nil];
    XCTAssertEqual(LWChaptersFromFile(data, nil).count, 1000);
}

@end
