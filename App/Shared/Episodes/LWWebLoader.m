//
//  LWWebLoader.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <arpa/inet.h>
#import <netdb.h>
#import "LWFeed.h"
#import "LWWebAddress.h"
#import "LWWebLoader.h"
#import "Macros.h"

static const NSUInteger kMostRedirects = 8;
/// How long a server may be silent, and how long one file may take, in seconds.
static const NSTimeInterval kLongestSilence = 30, kLongestLoading = 180, kLongestListening = 24 * 60 * 60;
/// A longer mark is no mark.
static const NSUInteger kLongestMark = 1000;

@interface LWWebFile ()
@property (nonatomic, copy, nullable) NSData *data;
@property (nonatomic, copy) NSURL *address, *lastingAddress;
@property (nonatomic, copy, nullable) NSString *etag, *modified;
@end

@implementation LWWebFile
@end

/// One request with everything that is known about it so far.
@interface LWWebRequest : NSObject
@property (nonatomic, copy) LWWebFileHandler completion;
@property (nonatomic, copy) NSURLRequest *request;
@property (nonatomic, copy) NSURL *lastingAddress;
@property (nonatomic, strong) NSMutableData *data;
@property (nonatomic, strong) NSError *error;
@property (nonatomic) NSUInteger largest, redirects;
@property (nonatomic) BOOL hasLeft;
/// Set for a part of a file. Then `data` stays empty.
@property (nonatomic, copy) void (^answerHandler)(NSHTTPURLResponse *);
@property (nonatomic, copy) void (^dataHandler)(NSData *);
@property (nonatomic, weak) NSURLSessionTask *task;
@property (nonatomic) BOOL isCancelled;
@end

@implementation LWWebRequest
@end

static NSError *ErrorWith(LWFeedErrorCode code, NSInteger status) {
    return [NSError errorWithDomain:LWFeedErrorDomain code:code userInfo:status ? @{LWFeedErrorStatusKey: @(status)} : nil];
}

/// Asks the system where a name leads. One unknown here may be known to a proxy, so the request itself tells.
static BOOL LeadsToLocalAddress(NSString *host) {
    struct addrinfo hints = {.ai_socktype = SOCK_STREAM}, *found = NULL;
    if (getaddrinfo(host.UTF8String, NULL, &hints, &found) != 0) return NO;
    BOOL isLocal = NO;
    for (struct addrinfo *each = found; each && !isLocal; each = each->ai_next) isLocal = LWIsLocalAddress(each->ai_addr);
    freeaddrinfo(found);
    return isLocal;
}

@interface LWWebLoader () <NSURLSessionDataDelegate>
@end

@implementation LWWebLoader {
    NSURLSession *_session;
    /// The session answers here, and everything about the requests is only used here.
    NSOperationQueue *_queue;
    dispatch_queue_t _names;
    BOOL (^_isLocal)(NSString *);
    NSMutableDictionary<NSNumber *, LWWebRequest *> *_requests;
    BOOL _isClosed;
}

+ (NSURLSessionConfiguration *)configuration {
    NSURLSessionConfiguration *configuration = NSURLSessionConfiguration.ephemeralSessionConfiguration;
    configuration.timeoutIntervalForRequest = kLongestSilence;
    configuration.timeoutIntervalForResource = kLongestLoading;
    configuration.HTTPMaximumConnectionsPerHost = 2;
    configuration.HTTPShouldSetCookies = NO;
    configuration.HTTPCookieAcceptPolicy = NSHTTPCookieAcceptPolicyNever;
    configuration.URLCredentialStorage = nil;
    configuration.URLCache = nil;
    return configuration;
}

+ (NSURLSessionConfiguration *)audioConfiguration {
    NSURLSessionConfiguration *configuration = self.configuration;
    configuration.timeoutIntervalForResource = kLongestListening;
    // One part may still arrive while the listener has already jumped to another one.
    configuration.HTTPMaximumConnectionsPerHost = 4;
    return configuration;
}

- (instancetype)initWithConfiguration:(NSURLSessionConfiguration *)configuration isLocal:(BOOL (^)(NSString *))isLocal {
    if (!(self = [super init])) return nil;
    _queue = NSOperationQueue.new;
    _queue.maxConcurrentOperationCount = 1;
    _queue.qualityOfService = NSQualityOfServiceUtility;
    _names = dispatch_queue_create("work.layered.playable.names", dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_CONCURRENT, QOS_CLASS_UTILITY, 0));
    _isLocal = ^BOOL(NSString *host) { return isLocal ? isLocal(host) : LeadsToLocalAddress(host); };
    _requests = NSMutableDictionary.new;
    _session = [NSURLSession sessionWithConfiguration:configuration delegate:self delegateQueue:_queue];
    return self;
}

- (void)close {
    [_queue addOperationWithBlock:^{
        self->_isClosed = YES;
        [self->_session invalidateAndCancel];
    }];
}

- (void)loadAddress:(NSURL *)address etag:(NSString *)etag modified:(NSString *)modified largest:(NSUInteger)largest completion:(LWWebFileHandler)completion {
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:address];
    request.HTTPShouldHandleCookies = NO;
    [request setValue:etag forHTTPHeaderField:@"If-None-Match"];
    [request setValue:modified forHTTPHeaderField:@"If-Modified-Since"];
    LWWebRequest *state = LWWebRequest.new;
    state.completion = completion;
    state.request = request;
    state.lastingAddress = address;
    state.largest = largest;
    [self start:state];
}

- (dispatch_block_t)streamAddress:(NSURL *)address from:(int64_t)first to:(int64_t)last answer:(void (^)(NSHTTPURLResponse *))answer
                             data:(void (^)(NSData *))data completion:(void (^)(NSError *))completion {
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:address];
    request.HTTPShouldHandleCookies = NO;
    // A compressed answer would count its bytes differently.
    [request setValue:@"identity" forHTTPHeaderField:@"Accept-Encoding"];
    [request setValue:[NSString stringWithFormat:@"bytes=%lld-%@", first, last < 0 ? @"" : @(last)] forHTTPHeaderField:@"Range"];
    LWWebRequest *state = LWWebRequest.new;
    state.completion = ^(LWWebFile *file, NSError *error) { completion(error); };
    state.request = request;
    state.lastingAddress = address;
    state.largest = NSUIntegerMax >> 1;
    state.answerHandler = answer;
    state.dataHandler = data;
    [self start:state];
    return ^{
        [self->_queue addOperationWithBlock:^{
            state.isCancelled = YES;
            [state.task cancel];
        }];
    };
}

- (void)start:(LWWebRequest *)state {
    [self check:state.request.URL then:^(BOOL isAllowed) {
        if (!isAllowed || self->_isClosed || state.isCancelled) {
            state.completion(nil, isAllowed ? [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorCancelled userInfo:nil] : ErrorWith(LWFeedErrorForbiddenAddress, 0));
            return;
        }
        state.data = NSMutableData.new;
        NSURLSessionDataTask *task = [self->_session dataTaskWithRequest:state.request];
        self->_requests[@(task.taskIdentifier)] = state;
        state.task = task;
        [task resume];
    }];
}

/**
 Tells whether an address may be asked.

 @param address Any address.
 @param block   Called on the queue of the requests.
 */
- (void)check:(NSURL *)address then:(void (^)(BOOL isAllowed))block {
    NSString *host = LWWebAddress(address.absoluteString, nil).host;
    dispatch_async(_names, ^{
        BOOL isAllowed = host && !LWIsLocalHost(host) && !self->_isLocal(host);
        [self->_queue addOperationWithBlock:^{ block(isAllowed); }];
    });
}

// MARK: - Answers

- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task willPerformHTTPRedirection:(NSHTTPURLResponse *)response
        newRequest:(NSURLRequest *)request completionHandler:(void (^)(NSURLRequest *))completionHandler {
    LWWebRequest *state = _requests[@(task.taskIdentifier)];
    if (++state.redirects > kMostRedirects) {
        state.error = [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorHTTPTooManyRedirects userInfo:nil];
        completionHandler(nil);
        return [task cancel];
    }
    [self check:request.URL then:^(BOOL isAllowed) {
        if (!isAllowed) {
            state.error = ErrorWith(LWFeedErrorForbiddenAddress, 0);
            completionHandler(nil);
            return [task cancel];
        }
        // Behind a temporary redirect nothing is permanent any more.
        BOOL isLasting = response.statusCode == 301 || response.statusCode == 308;
        // Nor is anything that gives up encryption, because anybody on the way can send that.
        BOOL isOpen = [response.URL.scheme.lowercaseString isEqualToString:@"https"] && ![request.URL.scheme.lowercaseString isEqualToString:@"https"];
        if (!isLasting || isOpen) state.hasLeft = YES;
        if (!state.hasLeft) state.lastingAddress = request.URL;
        completionHandler(request);
    }];
}

- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)task didReceiveResponse:(NSURLResponse *)response
 completionHandler:(void (^)(NSURLSessionResponseDisposition))completionHandler {
    LWWebRequest *state = _requests[@(task.taskIdentifier)];
    BOOL isTooLarge = response.expectedContentLength > (long long)state.largest;
    if (isTooLarge) state.error = ErrorWith(LWFeedErrorTooLarge, 0);
    if (state.answerHandler && !isTooLarge) {
        NSHTTPURLResponse *answer = [response isKindOfClass:NSHTTPURLResponse.class] ? (NSHTTPURLResponse *)response : nil;
        if (answer.statusCode == 200 || answer.statusCode == 206) state.answerHandler(answer);
        else state.error = ErrorWith(answer.statusCode == 410 ? LWFeedErrorGone : LWFeedErrorRefused, answer.statusCode);
    }
    completionHandler(state.error ? NSURLSessionResponseCancel : NSURLSessionResponseAllow);
}

- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)task didReceiveData:(NSData *)data {
    LWWebRequest *state = _requests[@(task.taskIdentifier)];
    if (state.error || state.isCancelled) return;
    if (state.dataHandler) return state.dataHandler(data);
    if (state.data.length + data.length > state.largest) {
        // A compressed file tells its real size only now.
        state.error = ErrorWith(LWFeedErrorTooLarge, 0);
        state.data = nil;
        return [task cancel];
    }
    [state.data appendData:data];
}

/// A name can lead somewhere else than a moment before, so the connection itself has the last word.
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task didFinishCollectingMetrics:(NSURLSessionTaskMetrics *)metrics {
    for (NSURLSessionTaskTransactionMetrics *each in metrics.transactionMetrics) {
        if (each.remoteAddress && !each.isProxyConnection && LWIsLocalHost(each.remoteAddress)) {
            _requests[@(task.taskIdentifier)].error = ErrorWith(LWFeedErrorForbiddenAddress, 0);
        }
    }
}

- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task didCompleteWithError:(NSError *)error {
    LWWebRequest *state = _requests[@(task.taskIdentifier)];
    [_requests removeObjectForKey:@(task.taskIdentifier)];

    // The iPhone does not load anything unencrypted. Nearly every server has the same file encrypted as well.
    if (!state.error && [error.domain isEqualToString:NSURLErrorDomain] && error.code == NSURLErrorAppTransportSecurityRequiresSecureConnection &&
        [state.request.URL.scheme.lowercaseString isEqualToString:@"http"]) {
        NSURLComponents *parts = [NSURLComponents componentsWithURL:state.request.URL resolvingAgainstBaseURL:YES];
        parts.scheme = @"https";
        NSMutableURLRequest *request = [state.request mutableCopy];
        request.URL = parts.URL;
        state.request = request;
        return [self start:state];
    }

    NSHTTPURLResponse *response = [task.response isKindOfClass:NSHTTPURLResponse.class] ? (NSHTTPURLResponse *)task.response : nil;
    NSError *problem = state.error ?: error;
    NSInteger status = response.statusCode;
    BOOL isUnchanged = status == 304;
    if (!problem && !isUnchanged && (status < 200 || status > 299)) problem = ErrorWith(status == 410 ? LWFeedErrorGone : LWFeedErrorRefused, status);
    if (problem) return state.completion(nil, problem);

    LWWebFile *file = LWWebFile.new;
    file.data = isUnchanged ? nil : state.data;
    file.address = response.URL ?: state.request.URL;
    file.lastingAddress = state.lastingAddress;
    NSString *etag = [response valueForHTTPHeaderField:@"ETag"], *modified = [response valueForHTTPHeaderField:@"Last-Modified"];
    file.etag = etag.length <= kLongestMark ? etag : nil;
    file.modified = modified.length <= kLongestMark ? modified : nil;
    state.completion(file, nil);
}

@end
