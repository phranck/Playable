//
//  LWLiveQueryClientTests.m
//  The LiveQuery client notices a connection that has gone, and says when a subscription stands again.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <XCTest/XCTest.h>

#import "LWPrivateInterfaces.h"

/// The class the subscriptions below watch. Nothing is sent, so it names nothing on a server.
static NSString *const kTestClassName = @"Channel";

/// An address nothing listens on. The tasks made for it are never resumed, so nothing reaches the network.
static NSString *const kUnreachableAddress = @"ws://127.0.0.1:9/";

/// Longer than the first wait before a reconnect, so a reconnect that was going to happen has happened.
static const NSTimeInterval kLongerThanTheFirstReconnectDelay = 1.5;

/**
 A client of its own for every test, rather than the application's, so the application's connection is
 left alone. Messages are handed to it the way the socket hands them over, and a connection is a task that
 is never started.
 */
@interface LWLiveQueryClientTests : XCTestCase
@property (nonatomic, strong) LWLiveQueryClient *client;
@end

@implementation LWLiveQueryClientTests

- (void)setUp {
    [super setUp];

    self.client = [[LWLiveQueryClient alloc] initSingleton];
}

- (void)tearDown {
    [self.client disconnect];

    // The session holds its delegate until it is told to let go, and the delegate is the client.
    [self.client.session invalidateAndCancel];
    self.client = nil;

    [super tearDown];
}

/// A connection as the client holds it once the server has said it is connected.
- (NSURLSessionWebSocketTask *)standingConnection {
    let task = [self.client.session webSocketTaskWithURL:[NSURL URLWithString:kUnreachableAddress]];
    self.client.task = task;
    [self.client setValue:@YES forKey:@"connected"];

    return task;
}

- (void)deliver:(NSDictionary<NSString *, id> *)payload {
    let data = [NSJSONSerialization dataWithJSONObject:payload options:0 error:nil];
    let text = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    [self.client handleMessage:[[NSURLSessionWebSocketMessage alloc] initWithString:text]];
}

- (NSInteger)requestIdOfTheOnlySubscription {
    return [[[[self.client valueForKey:@"subscriptions"] valueForKey:@"requestId"] firstObject] integerValue];
}

// MARK: - Subscriptions standing again

- (void)testEveryConfirmationOfASubscriptionIsPassedOn {
    __block NSUInteger confirmations = 0;
    [self.client subscribeToClassName:kTestClassName where:nil subscribed:^{
        confirmations++;
    } handler:^(LWLiveQueryEvent event, NSDictionary<NSString *, id> *object) {}];

    let requestId = @([self requestIdOfTheOnlySubscription]);
    [self deliver:@{ @"op": @"subscribed", @"requestId": requestId }];
    [self deliver:@{ @"op": @"subscribed", @"requestId": requestId }];

    XCTAssertEqual(confirmations, 2, @"a reconnect's confirmation is the one that matters for catching up");
}

- (void)testAConfirmationOfAnotherSubscriptionIsNotPassedOn {
    __block NSUInteger confirmations = 0;
    [self.client subscribeToClassName:kTestClassName where:nil subscribed:^{
        confirmations++;
    } handler:^(LWLiveQueryEvent event, NSDictionary<NSString *, id> *object) {}];

    [self deliver:@{ @"op": @"subscribed", @"requestId": @([self requestIdOfTheOnlySubscription] + 1) }];

    XCTAssertEqual(confirmations, 0);
}

// MARK: - Noticing a connection that has gone

- (void)testAPingThatFailsDropsTheConnection {
    let task = [self standingConnection];

    [self.client pongArrivedForTask:task error:[NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorNetworkConnectionLost userInfo:nil]];

    XCTAssertNil(self.client.task);
    XCTAssertFalse(self.client.isConnected);
}

- (void)testAPingStillUnansweredWhenTheNextIsDueDropsTheConnection {
    let task = [self standingConnection];
    self.client.awaitingPong = YES;

    [self.client pingTask:task];

    XCTAssertNil(self.client.task, @"a connection that has gone without closing stays in use");
}

- (void)testAnAnsweredPingKeepsTheConnection {
    let task = [self standingConnection];
    self.client.awaitingPong = YES;

    [self.client pongArrivedForTask:task error:nil];

    XCTAssertEqual(self.client.task, task);
    XCTAssertFalse(self.client.awaitingPong);
}

- (void)testAFailedPingOfAReplacedConnectionLeavesTheCurrentOneAlone {
    let current = [self standingConnection];
    let replaced = [self.client.session webSocketTaskWithURL:[NSURL URLWithString:kUnreachableAddress]];

    [self.client pongArrivedForTask:replaced error:[NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorNetworkConnectionLost userInfo:nil]];

    XCTAssertEqual(self.client.task, current);
}

- (void)testADisconnectStopsAReconnectThatIsWaiting {
    let task = [self standingConnection];
    [self.client pongArrivedForTask:task error:[NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorNetworkConnectionLost userInfo:nil]];

    [self.client disconnect];

    let waited = [self expectationWithDescription:@"the first reconnect delay has passed"];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kLongerThanTheFirstReconnectDelay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [waited fulfill];
    });
    [self waitForExpectations:@[waited] timeout:kLongerThanTheFirstReconnectDelay + 1.0];

    XCTAssertNil(self.client.task, @"the client connected again after it was told to stop");
}

@end
