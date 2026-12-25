//
//  LWTestServer.h
//  Answers requests inside of the test, so no server is ever asked.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// One answer.
@interface LWTestAnswer : NSObject
@property (nonatomic) NSInteger status;
@property (nonatomic, copy) NSDictionary<NSString *, NSString *> *headers;
@property (nonatomic, copy, nullable) NSData *body;
/// Fails the request instead.
@property (nonatomic, strong, nullable) NSError *error;
/// How long the answer takes, in seconds.
@property (nonatomic) NSTimeInterval delay;

/// @param status  The HTTP status. One that redirects needs `Location` in the headers.
/// @param headers The headers, or `nil`.
/// @param body    The content, or `nil`.
/// @return The answer.
+ (instancetype)answerWithStatus:(NSInteger)status headers:(nullable NSDictionary<NSString *, NSString *> *)headers body:(nullable NSString *)body;
@end

/// Stands in for every server.
@interface LWTestServer : NSURLProtocol
/// A configuration whose requests all end here.
@property (class, nonatomic, readonly) NSURLSessionConfiguration *configuration;
/// Answers a request. Called on any thread. `nil` answers with 404.
@property (class, atomic, copy, nullable) LWTestAnswer *_Nullable (^handler)(NSURLRequest *request);
/// Every request since the handler was set.
@property (class, nonatomic, readonly) NSArray<NSURLRequest *> *requests;
@end

NS_ASSUME_NONNULL_END
