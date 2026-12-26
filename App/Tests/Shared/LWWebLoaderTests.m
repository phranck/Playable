//
//  LWWebLoaderTests.m
//  Where requests may go and what comes back.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <XCTest/XCTest.h>
#import "LWFeed.h"
#import "LWTestServer.h"
#import "LWWebLoader.h"

@interface LWWebLoaderTests : XCTestCase
@property (nonatomic, strong) LWWebLoader *loader;
@property (nonatomic, strong) NSError *error;
@end

@implementation LWWebLoaderTests

- (void)setUp {
    [super setUp];
    self.loader = [[LWWebLoader alloc] initWithConfiguration:LWTestServer.configuration isLocal:^BOOL(NSString *host) { return [host isEqualToString:@"rebound.example.com"]; }];
}

- (void)tearDown {
    [self.loader close];
    LWTestServer.handler = nil;
    [super tearDown];
}

- (LWWebFile *)load:(NSString *)address etag:(NSString *)etag {
    __block LWWebFile *result = nil;
    XCTestExpectation *done = [self expectationWithDescription:address];
    [self.loader loadAddress:[NSURL URLWithString:address] etag:etag modified:nil largest:1000 completion:^(LWWebFile *file, NSError *error) {
        XCTAssertFalse(NSThread.isMainThread);
        XCTAssertEqual(file == nil, error != nil);
        result = file;
        self.error = error;
        [done fulfill];
    }];
    [self waitForExpectations:@[done] timeout:10];
    return result;
}

- (void)testAFileArrivesWithItsMarksAndIsAskedForConditionally {
    LWTestServer.handler = ^(NSURLRequest *request) {
        BOOL isKnown = [[request valueForHTTPHeaderField:@"If-None-Match"] isEqualToString:@"\"1\""];
        return [LWTestAnswer answerWithStatus:isKnown ? 304 : 200 headers:@{@"ETag": @"\"1\"", @"Last-Modified": @"yesterday"} body:isKnown ? nil : @"content"];
    };
    LWWebFile *file = [self load:@"https://example.com/feed" etag:nil];
    XCTAssertEqualObjects(file.data, [@"content" dataUsingEncoding:NSUTF8StringEncoding]);
    XCTAssertEqualObjects(file.etag, @"\"1\"");
    XCTAssertEqualObjects(file.modified, @"yesterday");
    file = [self load:@"https://example.com/feed" etag:@"\"1\""];
    XCTAssertNotNil(file);
    XCTAssertNil(file.data);
}

- (void)testOnlyPermanentRedirectsChangeTheAddress {
    LWTestServer.handler = ^LWTestAnswer *(NSURLRequest *request) {
        NSDictionary *steps = @{@"/a": @[@301, @"/b"], @"/b": @[@308, @"https://example.org/c"], @"/c": @[@302, @"/d"], @"/d": @[@301, @"/e"]};
        NSArray *step = steps[request.URL.path];
        return step ? [LWTestAnswer answerWithStatus:[step[0] integerValue] headers:@{@"Location": step[1]} body:nil] : [LWTestAnswer answerWithStatus:200 headers:nil body:@"x"];
    };
    LWWebFile *file = [self load:@"http://example.com/a" etag:nil];
    XCTAssertEqualObjects(file.address.absoluteString, @"https://example.org/e");
    XCTAssertEqualObjects(file.lastingAddress.absoluteString, @"https://example.org/c");
}

- (void)testAPermanentRedirectNeverGivesUpEncryption {
    LWTestServer.handler = ^(NSURLRequest *request) {
        BOOL isPlain = [request.URL.scheme isEqualToString:@"http"];
        return [LWTestAnswer answerWithStatus:isPlain ? 200 : 301 headers:isPlain ? nil : @{@"Location": @"http://example.com/b"} body:@"x"];
    };
    LWWebFile *file = [self load:@"https://example.com/a" etag:nil];
    XCTAssertEqualObjects(file.address.absoluteString, @"http://example.com/b");
    XCTAssertEqualObjects(file.lastingAddress.absoluteString, @"https://example.com/a");
}

- (void)testLocalAddressesAreNeverAskedNeitherDirectlyNorByRedirect {
    LWTestServer.handler = ^(NSURLRequest *request) {
        NSString *target = [NSURLComponents componentsWithURL:request.URL resolvingAgainstBaseURL:NO].queryItems.firstObject.value;
        return target ? [LWTestAnswer answerWithStatus:302 headers:@{@"Location": target} body:nil] : [LWTestAnswer answerWithStatus:200 headers:nil body:@"secret"];
    };
    for (NSString *address in @[@"http://127.0.0.1/", @"http://macserver.local/", @"https://rebound.example.com/", @"file:///etc/passwd", @"https://example.com/?to=http://192.168.1.1/",
                                @"https://example.com/?to=https://rebound.example.com/", @"https://example.com/?to=http://[::1]/"]) {
        XCTAssertNil([self load:address etag:nil], @"%@", address);
        XCTAssertEqualObjects(self.error.domain, LWFeedErrorDomain, @"%@", address);
        XCTAssertEqual(self.error.code, LWFeedErrorForbiddenAddress, @"%@", address);
    }
    for (NSURLRequest *request in LWTestServer.requests) XCTAssertEqualObjects(request.URL.host, @"example.com");
}

- (void)testEndlessRedirectsLargeFilesAndRefusalsEndWithAnError {
    LWTestServer.handler = ^(NSURLRequest *request) { return [LWTestAnswer answerWithStatus:301 headers:@{@"Location": [request.URL.path stringByAppendingString:@"x"]} body:nil]; };
    XCTAssertNil([self load:@"https://example.com/a" etag:nil]);
    XCTAssertEqual(self.error.code, NSURLErrorHTTPTooManyRedirects);
    XCTAssertEqual(LWTestServer.requests.count, 9u);

    NSString *large = [@"" stringByPaddingToLength:1001 withString:@"x" startingAtIndex:0];
    LWTestServer.handler = ^(NSURLRequest *request) { return [LWTestAnswer answerWithStatus:200 headers:nil body:large]; };
    XCTAssertNil([self load:@"https://example.com/a" etag:nil]);
    XCTAssertEqual(self.error.code, LWFeedErrorTooLarge);
    LWTestServer.handler = ^(NSURLRequest *request) { return [LWTestAnswer answerWithStatus:200 headers:@{@"Content-Length": @"99999999999"} body:@"x"]; };
    XCTAssertNil([self load:@"https://example.com/a" etag:nil]);
    XCTAssertEqual(self.error.code, LWFeedErrorTooLarge);

    LWTestServer.handler = ^(NSURLRequest *request) { return [LWTestAnswer answerWithStatus:410 headers:nil body:@"x"]; };
    XCTAssertNil([self load:@"https://example.com/a" etag:nil]);
    XCTAssertEqual(self.error.code, LWFeedErrorGone);
    LWTestServer.handler = nil;
    XCTAssertNil([self load:@"https://example.com/a" etag:nil]);
    XCTAssertEqual(self.error.code, LWFeedErrorRefused);
    XCTAssertEqualObjects(self.error.userInfo[LWFeedErrorStatusKey], @404);
}

- (void)testWhereOnlyEncryptedConnectionsAreAllowedTheSameFileIsAskedForEncrypted {
    LWTestServer.handler = ^(NSURLRequest *request) {
        LWTestAnswer *answer = [LWTestAnswer answerWithStatus:200 headers:nil body:@"x"];
        if ([request.URL.scheme isEqualToString:@"http"]) answer.error = [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorAppTransportSecurityRequiresSecureConnection userInfo:nil];
        return answer;
    };
    XCTAssertEqualObjects([self load:@"http://example.com/a" etag:nil].address.absoluteString, @"https://example.com/a");
}

- (void)testAfterClosingEveryRequestEnds {
    LWTestServer.handler = ^(NSURLRequest *request) {
        LWTestAnswer *answer = [LWTestAnswer answerWithStatus:200 headers:nil body:@"x"];
        answer.delay = 60;
        return answer;
    };
    XCTestExpectation *ended = [self expectationWithDescription:@"ended"];
    [self.loader loadAddress:[NSURL URLWithString:@"https://example.com/a"] etag:nil modified:nil largest:10 completion:^(LWWebFile *file, NSError *error) {
        XCTAssertNotNil(error);
        [ended fulfill];
    }];
    [self.loader close];
    [self waitForExpectations:@[ended] timeout:5];
    XCTAssertNil([self load:@"https://example.com/b" etag:nil]);
}

// MARK: - Parts of a file

/// Streams a part and returns what arrived.
- (NSString *)stream:(NSString *)address from:(int64_t)first to:(int64_t)last status:(NSInteger *)status {
    NSMutableData *all = NSMutableData.new;
    __block NSInteger answered = 0;
    XCTestExpectation *done = [self expectationWithDescription:address];
    [self.loader streamAddress:[NSURL URLWithString:address] from:first to:last answer:^(NSHTTPURLResponse *response) {
        XCTAssertEqual(all.length, 0);
        answered = response.statusCode;
    } data:^(NSData *data) {
        [all appendData:data];
    } completion:^(NSError *error) {
        self.error = error;
        [done fulfill];
    }];
    [self waitForExpectations:@[done] timeout:10];
    if (status) *status = answered;
    return [[NSString alloc] initWithData:all encoding:NSUTF8StringEncoding];
}

- (void)testAPartIsAskedForAndHandedOn {
    LWTestServer.handler = ^(NSURLRequest *request) {
        return [LWTestAnswer answerWithStatus:206 headers:@{@"Content-Range": @"bytes 2-4/10"} body:[request valueForHTTPHeaderField:@"Range"]];
    };
    NSInteger status = 0;
    XCTAssertEqualObjects([self stream:@"https://example.com/a.mp3" from:2 to:4 status:&status], @"bytes=2-4");
    XCTAssertEqual(status, 206);
    XCTAssertNil(self.error);
    XCTAssertEqualObjects([self stream:@"https://example.com/a.mp3" from:7 to:-1 status:nil], @"bytes=7-");
}

- (void)testAPartNeverComesFromTheLocalNetwork {
    LWTestServer.handler = ^LWTestAnswer *(NSURLRequest *request) {
        if ([request.URL.path isEqualToString:@"/away"]) return [LWTestAnswer answerWithStatus:302 headers:@{@"Location": @"http://192.168.1.1/a.mp3"} body:nil];
        return [LWTestAnswer answerWithStatus:200 headers:nil body:@"secret"];
    };
    for (NSString *address in @[@"http://127.0.0.1/a.mp3", @"https://rebound.example.com/a.mp3", @"file:///etc/hosts", @"https://example.com/away"]) {
        NSInteger status = 0;
        XCTAssertEqualObjects([self stream:address from:0 to:-1 status:&status], @"", @"%@", address);
        XCTAssertEqual(status, 0, @"%@", address);
        XCTAssertEqualObjects(self.error.domain, LWFeedErrorDomain, @"%@", address);
        XCTAssertEqual(self.error.code, LWFeedErrorForbiddenAddress, @"%@", address);
    }
}

- (void)testAMissingFileHandsOnNothing {
    LWTestServer.handler = ^(NSURLRequest *request) { return [LWTestAnswer answerWithStatus:404 headers:nil body:@"not here"]; };
    XCTAssertEqualObjects([self stream:@"https://example.com/a.mp3" from:0 to:-1 status:nil], @"");
    XCTAssertEqual(self.error.code, LWFeedErrorRefused);
    XCTAssertEqualObjects(self.error.userInfo[LWFeedErrorStatusKey], @404);
}

- (void)testAPartCanBeCalledOff {
    LWTestServer.handler = ^(NSURLRequest *request) {
        LWTestAnswer *answer = [LWTestAnswer answerWithStatus:200 headers:nil body:@"late"];
        answer.delay = 5;
        return answer;
    };
    XCTestExpectation *done = [self expectationWithDescription:@"called off"];
    dispatch_block_t callOff = [self.loader streamAddress:[NSURL URLWithString:@"https://example.com/a.mp3"] from:0 to:-1
                                                   answer:^(NSHTTPURLResponse *response) { XCTFail(); } data:^(NSData *data) { XCTFail(); }
                                               completion:^(NSError *error) { XCTAssertNotNil(error); [done fulfill]; }];
    callOff();
    [self waitForExpectations:@[done] timeout:3];
}

@end
