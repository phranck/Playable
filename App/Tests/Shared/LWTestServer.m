//
//  LWTestServer.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWTestServer.h"

@implementation LWTestAnswer

+ (instancetype)answerWithStatus:(NSInteger)status headers:(NSDictionary *)headers body:(NSString *)body {
    LWTestAnswer *answer = LWTestAnswer.new;
    answer.status = status;
    answer.headers = headers ?: @{};
    answer.body = [body dataUsingEncoding:NSUTF8StringEncoding];
    return answer;
}

@end

static LWTestAnswer *(^sHandler)(NSURLRequest *);
static NSMutableArray<NSURLRequest *> *sRequests;

@implementation LWTestServer {
    BOOL _isStopped;
}

+ (NSURLSessionConfiguration *)configuration {
    NSURLSessionConfiguration *configuration = NSURLSessionConfiguration.ephemeralSessionConfiguration;
    configuration.protocolClasses = @[self];
    return configuration;
}

+ (LWTestAnswer *(^)(NSURLRequest *))handler { @synchronized (self) { return sHandler; } }

+ (void)setHandler:(LWTestAnswer *(^)(NSURLRequest *))handler {
    @synchronized (self) {
        sHandler = [handler copy];
        sRequests = NSMutableArray.new;
    }
}

+ (NSArray<NSURLRequest *> *)requests { @synchronized (self) { return [sRequests copy]; } }

+ (BOOL)canInitWithRequest:(NSURLRequest *)request { return YES; }
+ (NSURLRequest *)canonicalRequestForRequest:(NSURLRequest *)request { return request; }

- (void)startLoading {
    LWTestAnswer *(^handler)(NSURLRequest *) = nil;
    @synchronized (LWTestServer.class) {
        [sRequests addObject:self.request];
        handler = sHandler;
    }
    LWTestAnswer *answer = (handler ? handler(self.request) : nil) ?: [LWTestAnswer answerWithStatus:404 headers:nil body:nil];
    if (answer.delay <= 0) return [self give:answer];

    [self performSelector:@selector(give:) withObject:answer afterDelay:answer.delay];
}

- (void)give:(LWTestAnswer *)answer {
    if (_isStopped) return;
    if (answer.error) return [self.client URLProtocol:self didFailWithError:answer.error];

    NSHTTPURLResponse *response = [[NSHTTPURLResponse alloc] initWithURL:self.request.URL statusCode:answer.status HTTPVersion:@"HTTP/1.1" headerFields:answer.headers];
    if (answer.headers[@"Location"]) {
        NSURL *target = [NSURL URLWithString:answer.headers[@"Location"] relativeToURL:self.request.URL].absoluteURL;
        NSMutableURLRequest *next = [self.request mutableCopy];
        next.URL = target;
        [self.client URLProtocol:self wasRedirectedToRequest:next redirectResponse:response];
        return;
    }
    [self.client URLProtocol:self didReceiveResponse:response cacheStoragePolicy:NSURLCacheStorageNotAllowed];
    if (answer.body) [self.client URLProtocol:self didLoadData:answer.body];
    [self.client URLProtocolDidFinishLoading:self];
}

- (void)stopLoading { _isStopped = YES; }

@end
