//
//  LWLiveMatcherTests.m
//  A podcast with a feed and a live registration is found to be one.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <XCTest/XCTest.h>
#import "LWChannel.h"
#import "LWLibraryPodcast.h"
#import "LWLiveMatcher.h"

@interface LWLiveMatcherTests : XCTestCase
@end

@implementation LWLiveMatcherTests

- (LWChannel *)channel:(NSString *)identifier name:(NSString *)name website:(NSString *)website feed:(NSString *)feed {
    PFObject *object = [PFObject objectWithClassName:kLWChannelClassName dictionary:@{LWChannelFieldName: name}];
    object[LWChannelFieldWebsiteUrl] = website ?: @"";
    object[LWChannelFieldRssFeedUrl] = feed ?: @"";
    object.objectId = identifier;
    return [LWChannel channelWithObject:object];
}

- (LWLibraryPodcast *)podcast:(NSString *)identifier name:(NSString *)name website:(NSString *)website feed:(NSString *)feed {
    LWLibraryPodcast *podcast = LWLibraryPodcast.new;
    podcast.identifier = identifier;
    podcast.name = name;
    podcast.website = website ? [NSURL URLWithString:website] : nil;
    podcast.feed = [NSURL URLWithString:feed];
    return podcast;
}

- (void)testFeedWebsiteOrNameIsEnough {
    LWLiveMatcher *matcher = LWLiveMatcher.new;
    NSArray *live = @[[self channel:@"a" name:@"Eins" website:nil feed:@"http://example.org/eins/"],
                      [self channel:@"b" name:@"Zwei" website:@"https://www.zwei.example/" feed:nil],
                      [self channel:@"c" name:@"Drei Live" website:nil feed:nil]];
    NSArray *podcasts = @[[self podcast:@"1" name:@"Anders" website:nil feed:@"https://example.org/eins"],
                          [self podcast:@"2" name:@"Auch anders" website:@"https://zwei.example" feed:@"https://example.org/zwei"],
                          [self podcast:@"3" name:@"Drei" website:nil feed:@"https://example.org/drei"],
                          [self podcast:@"4" name:@"Vier" website:@"https://vier.example" feed:@"https://example.org/vier"]];
    NSDictionary *expected = @{@"1": @"a", @"2": @"b", @"3": @"c"};
    XCTAssertEqualObjects([matcher matchesOf:podcasts among:live], expected);
    XCTAssertEqualObjects([matcher matchesOf:podcasts among:@[]], @{});
    NSArray *renamed = @[[self channel:@"c" name:@"Vier" website:nil feed:nil]];
    XCTAssertEqualObjects([matcher matchesOf:podcasts among:renamed], @{@"4": @"c"});
    // Two that both say where they are at home and disagree only share a name.
    for (NSArray *place in @[@[@"https://other.example", @""], @[@"", @"https://other.example/feed"]]) {
        NSArray *other = @[[self channel:@"c" name:@"Vier" website:place[0] feed:place[1]]];
        XCTAssertEqualObjects([matcher matchesOf:podcasts among:other], @{});
    }
}

- (void)testAWebsiteOfSeveralPodcastsSaysNothing {
    NSArray *live = @[[self channel:@"a" name:@"Eins" website:@"https://label.example" feed:nil]];
    NSArray *podcasts = @[[self podcast:@"1" name:@"Eins" website:@"https://label.example" feed:@"https://label.example/eins"],
                          [self podcast:@"2" name:@"Zwei" website:@"https://label.example" feed:@"https://label.example/zwei"]];
    XCTAssertEqualObjects([LWLiveMatcher.new matchesOf:podcasts among:live], @{@"1": @"a"});
}

@end
