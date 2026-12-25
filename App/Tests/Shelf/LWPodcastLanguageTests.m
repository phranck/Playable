//
//  LWPodcastLanguageTests.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <XCTest/XCTest.h>
#import "LWPodcastLanguage.h"
#import "Macros.h"

static NSString *const kEnglish = @"Every week two friends talk about the history of railways and the people who built them.";
static NSString *const kGerman = @"Jede Woche sprechen zwei Freunde über die Geschichte der Eisenbahn und die Menschen dahinter.";

@interface LWPodcastLanguageTests : XCTestCase
@end

@implementation LWPodcastLanguageTests

- (LWShelfPodcast *)podcast:(NSString *)name text:(NSString *)text {
    let podcast = [[LWShelfPodcast alloc] initWithIdentifier:NSUUID.UUID.UUIDString name:name];
    podcast.text = text;
    return podcast;
}

/// The answer that is kept, however long it takes.
- (BOOL)examine:(LWShelfPodcast *)podcast {
    let known = [self expectationWithDescription:@"Examined"];
    __block BOOL answer = NO;
    [LWPodcastLanguage examinePodcast:podcast completion:^(BOOL isEnglish) {
        XCTAssertTrue(NSThread.isMainThread);
        answer = isEnglish;
        [known fulfill];
    }];
    [self waitForExpectations:@[known] timeout:10];
    return answer;
}

- (void)testTheDescriptionDecides {
    XCTAssertTrue([LWPodcastLanguage isEnglish:[self podcast:@"Railway Stories" text:kEnglish]]);
    XCTAssertFalse([LWPodcastLanguage isEnglish:[self podcast:@"Railway Stories" text:kGerman]]);
    XCTAssertFalse([LWPodcastLanguage isEnglish:[self podcast:@"Eisenbahn" text:kGerman]]);
}

- (void)testAPodcastThatCannotBeToldIsNotEnglish {
    XCTAssertFalse([LWPodcastLanguage isEnglish:[self podcast:@"The Random Scientist" text:@""]]);
    XCTAssertFalse([LWPodcastLanguage isEnglish:[self podcast:@"Cinecast" text:@"Podcast by Cine-Cast"]]);
    XCTAssertFalse([LWPodcastLanguage isEnglish:[self podcast:@"" text:@"0123456789 0123456789 0123456789 0123456789"]]);
}

- (void)testTheLanguageOfTheCatalogWins {
    let german = [self podcast:@"Railway Stories" text:kEnglish];
    german.language = @"de";
    XCTAssertFalse([LWPodcastLanguage isEnglish:german]);
    let english = [self podcast:@"Eisenbahn" text:kGerman];
    for (NSString *language in @[@"en", @"en-US", @"en_GB"]) {
        english.language = language;
        XCTAssertTrue([LWPodcastLanguage isEnglish:english], @"%@", language);
    }
}

- (void)testAnAnswerIsKept {
    let podcast = [self podcast:@"Railway Stories" text:kEnglish];
    XCTAssertTrue([self examine:podcast]);
    podcast.text = kGerman;
    __block BOOL isEnglish = NO;
    [LWPodcastLanguage examinePodcast:podcast completion:^(BOOL answer) { isEnglish = answer; }];
    XCTAssertTrue(isEnglish, @"A known answer comes at once");
}

@end
