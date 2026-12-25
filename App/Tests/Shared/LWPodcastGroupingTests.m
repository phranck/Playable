#import <XCTest/XCTest.h>
#import "LWPodcastGrouping.h"
#import "Macros.h"

/// The rule on its own, with invented registrations and without Parse.
@interface LWPodcastGroupingTests : XCTestCase
@end

@implementation LWPodcastGroupingTests

/**
 Builds a registration.
 @param identifier Invented `objectId`.
 @param name Raw name or `nil`.
 @param website Raw website address or `nil`.
 @param feed Raw feed address or `nil`.
 @returns The identity the rule compares.
 */
- (LWPodcastIdentity *)identity:(NSString *)identifier name:(NSString *)name website:(NSString *)website feed:(NSString *)feed {
    return [[LWPodcastIdentity alloc] initWithIdentifier:identifier name:name website:website feed:feed];
}

/**
 Groups registrations that carry only a name, identified by their position from `0`.
 @param names Raw names.
 @returns The groups without corrections.
 */
- (NSArray *)groupsForNames:(NSArray<NSString *> *)names {
    let identities = NSMutableArray.new;
    [names enumerateObjectsUsingBlock:^(NSString *name, NSUInteger index, BOOL *stop) {
        [identities addObject:[self identity:@(index).stringValue name:name website:nil feed:nil]];
    }];
    return [LWPodcastGrouping groupsForIdentities:identities corrections:nil];
}

/// Case, accents, spaces, punctuation and every trailing word disappear.
- (void)testNamesMatchWithoutAccentsPunctuationAndSuffixes {
    NSArray *names = @[@"Café Größe", @"CAFE GRÖßE!", @"café-größe Live", @"Café Größe Livestream", @"Café Größe (Liveshow)",
                       @"Café Größe Stream", @"Café Größe Podcast", @"Café Größe Cast", @"Café Größe - Der Podcast",
                       @"Café Größe Official", @"Café Größe Podcast Live"];
    XCTAssertEqual([self groupsForNames:names].count, 1u);
    XCTAssertEqual([self groupsForNames:(@[@"Wunder", @"Wunder Podcast"])].count, 1u);
}

/// A name consisting of trailing words, or of a short word before them, is no identity of its own.
- (void)testNamesNeverShrinkToStubs {
    NSArray *names = @[@"Live", @"Livestream", @"Live Podcast", @"Podcast", @"Der Podcast", @"Der Livestream", @"Der Stream", @"Live", @"", @"!!!", @"???"];
    XCTAssertEqual([self groupsForNames:names].count, names.count);
}

/// Other scripts keep their letters.
- (void)testNamesOfOtherScriptsStayDistinct {
    XCTAssertEqualObjects([self groupsForNames:(@[@"Мотор", @"МОТОР live", @"Радио"])], (@[@[@"0", @"1"], @[@"2"]]));
}

/// Hosting services carry many podcasts, so only host and path together match.
- (void)testAddressesMatchAsAWholeAndNeverByHost {
    NSArray *identities = @[
        [self identity:@"a" name:nil website:@"https://www.anchor.fm/first/?ref=app" feed:nil],
        [self identity:@"b" name:nil website:@" http://Anchor.fm/first " feed:nil],
        [self identity:@"c" name:nil website:@"anchor.fm/second" feed:nil],
        [self identity:@"d" name:nil website:@"  " feed:nil],
        [self identity:@"e" name:nil website:@"" feed:nil],
        [self identity:@"f" name:nil website:@"https://" feed:nil]
    ];
    XCTAssertEqualObjects([LWPodcastGrouping groupsForIdentities:identities corrections:nil],
                          (@[@[@"a", @"b"], @[@"c"], @[@"d"], @[@"e"], @[@"f"]]));
}

/// Feeds join under other names and websites. The same address in the other field is no match.
- (void)testFeedsMatchFeedsOnly {
    NSArray *identities = @[
        [self identity:@"a" name:@"First" website:@"https://one.invalid" feed:@"https://feeds.invalid/show.xml"],
        [self identity:@"b" name:@"Second" website:@"https://two.invalid" feed:@"http://www.feeds.invalid/show.xml/"],
        [self identity:@"c" name:@"Third" website:@"https://feeds.invalid/show.xml" feed:nil]
    ];
    XCTAssertEqualObjects([LWPodcastGrouping groupsForIdentities:identities corrections:nil], (@[@[@"a", @"b"], @[@"c"]]));
}

/// The name ties the first two, the website the next two and the feed the last two.
- (void)testMatchesJoinTransitivelyInAnyOrder {
    NSArray *identities = @[
        [self identity:@"a" name:@"Evening Talk" website:nil feed:nil],
        [self identity:@"b" name:@"Evening Talk Live" website:@"https://talk.invalid" feed:nil],
        [self identity:@"c" name:@"Something Else" website:@"http://talk.invalid/" feed:@"https://talk.invalid/feed"],
        [self identity:@"d" name:@"Fourth" website:nil feed:@"https://talk.invalid/feed/"],
        [self identity:@"e" name:@"Unrelated" website:nil feed:nil]
    ];
    NSArray *expected = @[@[@"a", @"b", @"c", @"d"], @[@"e"]];
    XCTAssertEqualObjects([LWPodcastGrouping groupsForIdentities:identities corrections:nil], expected);
    XCTAssertEqualObjects([LWPodcastGrouping groupsForIdentities:identities.reverseObjectEnumerator.allObjects corrections:nil], expected);
    XCTAssertEqualObjects([LWPodcastGrouping groupsForIdentities:[identities arrayByAddingObjectsFromArray:identities] corrections:nil], expected);
}

/// A merge joins whole groups. A split applies last and leaves the others together.
- (void)testCorrectionsMergeBeforeTheySplit {
    NSArray *identities = @[
        [self identity:@"a" name:@"Alpha" website:nil feed:nil], [self identity:@"b" name:@"Alpha Live" website:nil feed:nil],
        [self identity:@"c" name:@"Charlie" website:nil feed:nil], [self identity:@"d" name:@"Delta" website:nil feed:nil]
    ];
    NSArray *(^groups)(id) = ^(id corrections) {
        return [LWPodcastGrouping groupsForIdentities:identities corrections:corrections];
    };
    XCTAssertEqualObjects(groups(@{@"merge": @[@[@"b", @"c"]]}), (@[@[@"a", @"b", @"c"], @[@"d"]]));
    XCTAssertEqualObjects(groups(@{@"split": @[@"b"]}), (@[@[@"a"], @[@"b"], @[@"c"], @[@"d"]]));
    XCTAssertEqualObjects(groups(@{@"merge": @[@[@"b", @"c"]], @"split": @[@"b"]}), (@[@[@"a", @"c"], @[@"b"], @[@"d"]]));
    XCTAssertEqualObjects(groups(@{@"split": @[@"d"]}), groups(nil));
}

/// One broken entry never discards its valid neighbors.
- (void)testMalformedCorrectionsAreIgnored {
    NSArray *identities = @[
        [self identity:@"a" name:@"Alpha" website:nil feed:nil], [self identity:@"b" name:@"Alpha" website:nil feed:nil],
        [self identity:@"c" name:@"Charlie" website:nil feed:nil]
    ];
    NSArray *plain = @[@[@"a", @"b"], @[@"c"]];
    for (id corrections in @[@"text", @7, NSNull.null, @[], @{}, @{@"merge": @"a", @"split": @{@"a": @1}},
                             @{@"merge": @[@"a", @[], @[@"c"], @[@"c", @"missing"], @[@3, @"c"]], @"split": @[@4, NSNull.null, @"missing", @[@"a"]]}]) {
        XCTAssertEqualObjects([LWPodcastGrouping groupsForIdentities:identities corrections:corrections], plain, @"%@", corrections);
    }
    XCTAssertEqualObjects([LWPodcastGrouping groupsForIdentities:identities corrections:(@{@"merge": @[@5, @[@"c", NSNull.null, @"a"]]})],
                          (@[@[@"a", @"b", @"c"]]));
    XCTAssertEqualObjects([LWPodcastGrouping groupsForIdentities:@[] corrections:nil], @[]);
}

/// Splitting only Antenne Internet keeps the two registrations of the other podcast together.
- (void)testBuiltInCorrectionsSeparateDifferentPodcasts {
    NSString *site = @"https://shared.invalid";
    NSArray *identities = @[
        [self identity:@"A79wmL7w3P" name:@"Gleich und Mäßig" website:site feed:nil], [self identity:@"ZRhrww8nhs" name:@"Gleich und Mäßig Live" website:site feed:nil],
        [self identity:@"cLjp6C7ONi" name:@"Antenne Internet Live" website:site feed:nil]
    ];
    XCTAssertEqualObjects([LWPodcastGrouping groupsForIdentities:identities corrections:LWPodcastGrouping.defaultCorrections],
                          (@[@[@"A79wmL7w3P", @"ZRhrww8nhs"], @[@"cLjp6C7ONi"]]));
}

/// Unchanged raw fields spare another normalization.
- (void)testIdentityRecognizesUnchangedFields {
    LWPodcastIdentity *identity = [self identity:@"a" name:@"Alpha" website:nil feed:@"https://alpha.invalid"];
    XCTAssertTrue([identity matchesName:@"Alpha" website:nil feed:@"https://alpha.invalid"]);
    XCTAssertFalse([identity matchesName:@"Alpha" website:@"https://alpha.invalid" feed:@"https://alpha.invalid"]);
    XCTAssertFalse([identity matchesName:nil website:nil feed:@"https://alpha.invalid"]);
}

@end
