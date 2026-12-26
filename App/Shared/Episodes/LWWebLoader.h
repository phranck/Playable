//
//  LWWebLoader.h
//  Loads files from addresses that somebody else has written.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// What a server answered.
@interface LWWebFile : NSObject
/// The content, or `nil` where nothing has changed since the last time.
@property (nonatomic, copy, readonly, nullable) NSData *data;
/// Where the content came from after every redirect.
@property (nonatomic, copy, readonly) NSURL *address;
/// The address to ask from now on. It differs from the requested one after a permanent redirect only, and never gives up encryption.
@property (nonatomic, copy, readonly) NSURL *lastingAddress;
/// What the server wants to hear next time to tell whether something has changed, or `nil`.
@property (nonatomic, copy, readonly, nullable) NSString *etag, *modified;
@end

/// @param file  The answer, or `nil`.
/// @param error An error of `NSURLErrorDomain` or `LWFeedErrorDomain`, or `nil`.
typedef void (^LWWebFileHandler)(LWWebFile *_Nullable file, NSError *_Nullable error);

/**
 Loads files over the web and from nowhere else.

 An address of this device or of its local network is never asked, neither directly nor through a redirect or a name
 that leads there. A name that leads somewhere else between that check and the connection is asked once, without any
 secret, and its answer is thrown away. Cookies and passwords are neither kept nor sent.
 */
@interface LWWebLoader : NSObject

/**
 @param configuration How requests are made. Tests hand in one that answers by itself.
 @param isLocal       Tells whether a host leads to this device or its local network. Called on any thread and allowed to wait. `nil` asks the system.
 @return The loader. It lives until `close`.
 */
- (instancetype)initWithConfiguration:(NSURLSessionConfiguration *)configuration
                              isLocal:(BOOL (^_Nullable)(NSString *host))isLocal NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

/// The configuration of the app: nothing is kept, and nobody waits forever.
@property (class, nonatomic, readonly) NSURLSessionConfiguration *configuration;

/// The same for audio, which may take as long as somebody listens.
@property (class, nonatomic, readonly) NSURLSessionConfiguration *audioConfiguration;

/**
 Loads one file.

 @param address    Where it is.
 @param etag       What the server sent as `etag` the last time, or `nil`.
 @param modified   What the server sent as `modified` the last time, or `nil`.
 @param largest    The largest file in bytes that is accepted.
 @param completion Called once on a background queue.
 */
- (void)loadAddress:(NSURL *)address etag:(nullable NSString *)etag modified:(nullable NSString *)modified largest:(NSUInteger)largest
         completion:(LWWebFileHandler)completion;

/**
 Hands on a part of a file while it arrives and keeps nothing of it.

 A server that knows no parts answers with the status 200 and the whole file. What arrives from a name that has led
 somewhere else since the check was handed on already, and the request still ends with an error.

 @param address    Where the file is.
 @param first      The first byte.
 @param last       The last byte, or -1 for everything up to the end.
 @param answer     Receives a response with the status 200 or 206, before any data.
 @param data       Receives each piece in its order.
 @param completion Called once, also after it was called off. The error is `nil` once everything has arrived.
 @return Calls it off. All blocks are called on one background queue.
 */
- (dispatch_block_t)streamAddress:(NSURL *)address from:(int64_t)first to:(int64_t)last answer:(void (^)(NSHTTPURLResponse *response))answer
                             data:(void (^)(NSData *data))data completion:(void (^)(NSError *_Nullable error))completion;

/// Stops everything. Each request that still runs ends with an error, and later ones do as well.
- (void)close;

@end

NS_ASSUME_NONNULL_END
