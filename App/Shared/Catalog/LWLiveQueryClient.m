//
//  Created by Frank Gregor on 17.09.26.
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWLiveQueryClient.h"
#import "LWBackendSwitch.h"
#import "EXTScope.h"
#import "Macros.h"

// The server puts its LiveQuery endpoint on the same host and port as the REST API, so the address is
// the configured server URL with the scheme swapped for its WebSocket counterpart.
static NSString *const kSchemeHTTPS = @"https";
static NSString *const kSchemeWSS   = @"wss";
static NSString *const kSchemeHTTP  = @"http";
static NSString *const kSchemeWS    = @"ws";

// Idle WebSockets are dropped by proxies long before either end notices, so the client pings often
// enough to stay under the usual timeouts. A ping is also how it notices a connection that has gone
// without closing: one that fails, or that has no answer by the time the next is due, counts as dropped.
static const NSTimeInterval kPingInterval = 30.0;

// A reconnect waits longer after each failure, up to this, so a server that is down is not hammered.
static const NSTimeInterval kReconnectDelayInitial = 1.0;
static const NSTimeInterval kReconnectDelayMaximum = 30.0;


@interface LWLiveQuerySubscription : NSObject
@property (nonatomic, assign) NSInteger requestId;
@property (nonatomic, copy) NSString *className;
@property (nullable, nonatomic, copy) NSDictionary<NSString *, id> *whereClause;
@property (nullable, nonatomic, copy) dispatch_block_t subscribedHandler;
@property (nonatomic, copy) LWLiveQueryEventHandler handler;
@end

@implementation LWLiveQuerySubscription
@end


@interface LWLiveQueryClient () <NSURLSessionWebSocketDelegate>
@property (nonatomic, strong) NSURLSession *session;
@property (nullable, nonatomic, strong) NSURLSessionWebSocketTask *task;
@property (nonatomic, strong) NSMutableArray<LWLiveQuerySubscription *> *subscriptions;
@property (nonatomic, assign) NSInteger nextRequestId;
@property (nonatomic, assign) NSTimeInterval reconnectDelay;
@property (nonatomic, assign, getter=isConnected) BOOL connected;
@property (nonatomic, assign, getter=isStopped) BOOL stopped;

/// Whether the last ping on this connection is still waiting for its answer.
@property (nonatomic, assign) BOOL awaitingPong;
@end

@implementation LWLiveQueryClient

LW_SINGLETON(sharedClient)

- (instancetype)initSingleton {
    self = [super init];
    if (!self) return nil;

    _subscriptions = NSMutableArray.new;
    _nextRequestId = 1;
    _reconnectDelay = kReconnectDelayInitial;
    _session = [NSURLSession sessionWithConfiguration:NSURLSessionConfiguration.defaultSessionConfiguration
                                             delegate:self
                                        delegateQueue:NSOperationQueue.mainQueue];

    return self;
}

// MARK: - Public API

- (void)connect {
    self.stopped = NO;

    if (self.task) {
        return;
    }

    let serverURL = self.liveQueryServerURL;
    if (!serverURL) {
        LWLogError(@"cannot derive a LiveQuery address from '%@'", LWBackendSwitch.serverUrl);
        return;
    }

    LWLogInfo(@"LiveQuery connecting to %@", serverURL);

    self.task = [self.session webSocketTaskWithURL:serverURL];
    self.awaitingPong = NO;
    [self.task resume];

    [self sendConnectMessage];
    [self receiveNextMessage];
    [self schedulePingForTask:self.task];
}

- (void)disconnect {
    self.stopped = YES;
    self.connected = NO;

    [self.task cancelWithCloseCode:NSURLSessionWebSocketCloseCodeNormalClosure reason:nil];
    self.task = nil;
}

- (void)subscribeToClassName:(NSString *)className
                       where:(NSDictionary<NSString *, id> *)whereClause
                  subscribed:(dispatch_block_t)subscribed
                     handler:(LWLiveQueryEventHandler)handler {
    NSParameterAssert(className != nil);
    NSParameterAssert(handler != nil);

    let subscription = LWLiveQuerySubscription.new;
    subscription.requestId = self.nextRequestId++;
    subscription.className = className;
    subscription.whereClause = whereClause;
    subscription.subscribedHandler = subscribed;
    subscription.handler = handler;

    [self.subscriptions addObject:subscription];

    // Subscriptions registered before the server has answered are sent by -handleConnected instead.
    if (self.isConnected) {
        [self sendSubscription:subscription];
    }
}

// MARK: - Address

- (NSURL *)liveQueryServerURL {
    let components = [NSURLComponents componentsWithString:(LWBackendSwitch.serverUrl ?: @"")];
    if (!components.host) {
        return nil;
    }

    if ([components.scheme isEqualToString:kSchemeHTTPS]) {
        components.scheme = kSchemeWSS;
    }
    else if ([components.scheme isEqualToString:kSchemeHTTP]) {
        components.scheme = kSchemeWS;
    }

    return components.URL;
}

// MARK: - Sending

- (void)sendConnectMessage {
    // The client key is what the server checks a LiveQuery connection against. There is no session
    // token here on purpose: the subscription watches public channel data, and sending one would tie
    // the connection to a user whose session may expire underneath it.
    [self sendMessage:@{
        @"op": @"connect",
        @"applicationId": (LWBackendSwitch.applicationId ?: @""),
        @"clientKey": (LWBackendSwitch.clientKey ?: @"")
    }];
}

- (void)sendSubscription:(LWLiveQuerySubscription *)subscription {
    var query = [NSMutableDictionary dictionaryWithObject:subscription.className forKey:@"className"];

    // The server treats a missing where as an error rather than as "everything", so an empty
    // constraint is spelled out.
    query[@"where"] = (subscription.whereClause ?: @{});

    [self sendMessage:@{
        @"op": @"subscribe",
        @"requestId": @(subscription.requestId),
        @"query": query
    }];
}

- (void)sendMessage:(NSDictionary<NSString *, id> *)message {
    NSError *error = nil;
    let data = [NSJSONSerialization dataWithJSONObject:message options:0 error:&error];
    if (!data) {
        LWLogError(@"could not encode a LiveQuery message: %@", error.localizedDescription);
        return;
    }

    let webSocketMessage = [[NSURLSessionWebSocketMessage alloc] initWithString:[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding]];
    [self.task sendMessage:webSocketMessage completionHandler:^(NSError *sendError) {
        if (sendError) {
            LWLogError(@"could not send a LiveQuery message: %@", sendError.localizedDescription);
        }
    }];
}

// MARK: - Receiving

- (void)receiveNextMessage {
    let task = self.task;

    @weakify(self);
    [task receiveMessageWithCompletionHandler:^(NSURLSessionWebSocketMessage *message, NSError *error) {
        @strongify(self);
        if (!self) {
            return;
        }

        // A task that has already been replaced is finishing an old read, and anything it reports
        // belongs to a connection nobody is waiting on any more.
        if (task != self.task) {
            return;
        }

        if (error) {
            LWLogError(@"LiveQuery connection lost: %@", error.localizedDescription);
            [self scheduleReconnect];
            return;
        }

        [self handleMessage:message];
        [self receiveNextMessage];
    }];
}

- (void)handleMessage:(NSURLSessionWebSocketMessage *)message {
    if (message.type != NSURLSessionWebSocketMessageTypeString) {
        return;
    }

    NSError *error = nil;
    NSDictionary<NSString *, id> *payload = [NSJSONSerialization JSONObjectWithData:[message.string dataUsingEncoding:NSUTF8StringEncoding]
                                                                           options:0
                                                                             error:&error];
    if (![payload isKindOfClass:NSDictionary.class]) {
        LWLogError(@"could not read a LiveQuery message: %@", error.localizedDescription);
        return;
    }

    let operation = (NSString *)payload[@"op"];

    if ([operation isEqualToString:@"connected"]) {
        [self handleConnected];
    }
    else if ([operation isEqualToString:@"error"]) {
        LWLogError(@"LiveQuery server error %@: %@", payload[@"code"], payload[@"error"]);
        if ([payload[@"reconnect"] boolValue]) {
            [self scheduleReconnect];
        }
    }
    else if ([operation isEqualToString:@"subscribed"]) {
        LWLogInfo(@"LiveQuery subscribed request %@", payload[@"requestId"]);
        [self handleSubscribedRequestId:[payload[@"requestId"] integerValue]];
    }
    else if ([operation isEqualToString:@"unsubscribed"]) {
        LWLogInfo(@"LiveQuery unsubscribed request %@", payload[@"requestId"]);
    }
    else {
        [self handleEventMessage:payload operation:operation];
    }
}

- (void)handleConnected {
    LWLogInfo(@"LiveQuery connected");

    self.connected = YES;
    self.reconnectDelay = kReconnectDelayInitial;

    // Every subscription goes out again. After a reconnect the server knows nothing of the ones that
    // the previous connection carried.
    for (LWLiveQuerySubscription *subscription in self.subscriptions) {
        [self sendSubscription:subscription];
    }
}

// Events start from here. What changed while there was no subscription is not reported, so the caller is
// told the subscription stands and catches up for itself.
- (void)handleSubscribedRequestId:(NSInteger)requestId {
    let subscribed = [self subscriptionWithRequestId:requestId].subscribedHandler;
    if (subscribed) {
        subscribed();
    }
}

- (nullable LWLiveQuerySubscription *)subscriptionWithRequestId:(NSInteger)requestId {
    for (LWLiveQuerySubscription *subscription in self.subscriptions) {
        if (subscription.requestId == requestId) {
            return subscription;
        }
    }

    return nil;
}

- (void)handleEventMessage:(NSDictionary<NSString *, id> *)payload operation:(NSString *)operation {
    LWLiveQueryEvent event;
    if ([operation isEqualToString:@"create"])      { event = LWLiveQueryEventCreate; }
    else if ([operation isEqualToString:@"enter"])  { event = LWLiveQueryEventEnter; }
    else if ([operation isEqualToString:@"update"]) { event = LWLiveQueryEventUpdate; }
    else if ([operation isEqualToString:@"leave"])  { event = LWLiveQueryEventLeave; }
    else if ([operation isEqualToString:@"delete"]) { event = LWLiveQueryEventDelete; }
    else {
        return;
    }

    let object = (NSDictionary<NSString *, id> *)payload[@"object"];
    if (![object isKindOfClass:NSDictionary.class]) {
        return;
    }

    // Into the persisted log, one line per event. Whether the server sends anything at all is the first
    // question whenever a list stands still, and without this line the log names the connection and the
    // subscription and then nothing, which reads the same whether events are missing or not due.
    LWLog(@"LiveQuery %@ %@ %@", operation, object[@"className"], object[@"objectId"]);

    let subscription = [self subscriptionWithRequestId:[payload[@"requestId"] integerValue]];
    if (subscription) {
        subscription.handler(event, object);
    }
}

// MARK: - Keeping the connection

// One chain per connection, ending with it, so a reconnect does not leave the previous chain pinging
// beside the new one.
- (void)schedulePingForTask:(NSURLSessionWebSocketTask *)task {
    @weakify(self);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kPingInterval * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        @strongify(self);
        if (!self || task != self.task || self.isStopped) {
            return;
        }

        [self pingTask:task];
        [self schedulePingForTask:task];
    });
}

- (void)pingTask:(NSURLSessionWebSocketTask *)task {
    if (self.awaitingPong) {
        LWLogError(@"LiveQuery ping went unanswered for %.0fs", kPingInterval);
        [self scheduleReconnect];
        return;
    }

    self.awaitingPong = YES;

    @weakify(self);
    [task sendPingWithPongReceiveHandler:^(NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            @strongify(self);
            [self pongArrivedForTask:task error:error];
        });
    }];
}

// An answer for a connection that has been replaced says nothing about the one in use.
- (void)pongArrivedForTask:(NSURLSessionWebSocketTask *)task error:(nullable NSError *)error {
    if (task != self.task) {
        return;
    }

    self.awaitingPong = NO;

    if (error) {
        LWLogError(@"LiveQuery ping failed: %@", error.localizedDescription);
        [self scheduleReconnect];
    }
}

- (void)scheduleReconnect {
    if (self.isStopped) {
        return;
    }

    self.connected = NO;
    [self.task cancel];
    self.task = nil;

    let delay = self.reconnectDelay;
    self.reconnectDelay = MIN(self.reconnectDelay * 2, kReconnectDelayMaximum);

    LWLogInfo(@"LiveQuery reconnecting in %.0fs", delay);

    // Asked again when the wait is over, because -connect clears the flag and a -disconnect in between
    // would otherwise be undone by the reconnect it was meant to stop.
    @weakify(self);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        @strongify(self);
        if (!self || self.isStopped) {
            return;
        }

        [self connect];
    });
}

// MARK: - NSURLSessionWebSocketDelegate

- (void)URLSession:(NSURLSession *)session
      webSocketTask:(NSURLSessionWebSocketTask *)webSocketTask
didCloseWithCode:(NSURLSessionWebSocketCloseCode)closeCode
            reason:(NSData *)reason {
    if (webSocketTask != self.task) {
        return;
    }

    LWLogInfo(@"LiveQuery socket closed with code %ld", (long)closeCode);
    [self scheduleReconnect];
}

@end
