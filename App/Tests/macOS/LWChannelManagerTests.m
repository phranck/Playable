//
//  LWChannelManagerTests.m
//  What changes on the server reaches whatever shows the podcast, live or caught up on.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <XCTest/XCTest.h>
#import <Cocoa/Cocoa.h>

#import "LWPrivateInterfaces.h"
#import "LWChannel.h"

/// An identifier no podcast on either backend carries, so nothing the host application shows is touched.
static NSString *const kTestChannelId = @"playable-tests-listener-count";

/**
 The channel manager and what it tells the rest of the app about the podcasts it holds.

 The manager fetches the list again whenever a podcast changes state, and the live connection writes a
 new listener count into the channel the manager holds. After the connection has been down, a fetch
 stands in for the events that were missed.

 The manager is the application's own, because it is a singleton, so what it held is put back after
 each test.
 */
@interface LWChannelManagerTests : XCTestCase
@property (nonatomic, copy) NSArray<LWChannel *> *liveChannelsBefore;
@property (nonatomic, copy) NSArray<LWChannel *> *offlineChannelsBefore;

/// Every state and listener count notification about the test podcast, in the order they were posted.
@property (nonatomic, strong) NSMutableArray<NSNotification *> *notifications;
@property (nonatomic, strong) NSArray<id> *observers;
@end

@implementation LWChannelManagerTests

- (void)setUp {
    [super setUp];

    let manager = LWChannelManager.sharedManager;

    XCTAssertFalse([[manager valueForKey:@"fetching"] boolValue], @"the test host started a channel fetch");

    self.liveChannelsBefore = [manager valueForKey:@"liveChannels"];
    self.offlineChannelsBefore = [manager valueForKey:@"offlineChannels"];

    self.notifications = NSMutableArray.new;
    let observers = NSMutableArray.new;
    for (NSNotificationName name in @[ LWPushNotificationChannelStateUpdated, LWPushNotificationChannelListenerCountUpdated ]) {
        @weakify(self);
        [observers addObject:[NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:nil usingBlock:^(NSNotification *note) {
            @strongify(self);
            if ([note.userInfo[kUserInfoChannelIdKey] isEqualToString:kTestChannelId]) {
                [self.notifications addObject:note];
            }
        }]];
    }
    self.observers = observers;
}

- (void)tearDown {
    for (id observer in self.observers) {
        [NSNotificationCenter.defaultCenter removeObserver:observer];
    }

    let manager = LWChannelManager.sharedManager;
    [manager setValue:self.liveChannelsBefore forKey:@"liveChannels"];
    [manager setValue:self.offlineChannelsBefore forKey:@"offlineChannels"];

    [super tearDown];
}

/// The podcast as a fetch hands it over, which is a new object every time.
- (PFObject *)fetchedChannelInState:(NSString *)state listeners:(NSInteger)listeners {
    // Made as a new object rather than one without data, because a channel reads fields this one never
    // sets, and a missing field on an object without data raises where a fetched one answers nil.
    let object = [PFObject objectWithClassName:kLWChannelClassName dictionary:@{
        LWChannelFieldName: @"Playable Tests",
        LWChannelFieldState: state,
        LWChannelFieldListenerCount: @(listeners),
        LWChannelFieldIsEnabled: @YES,
    }];
    object.objectId = kTestChannelId;

    return object;
}

/// The names of the notifications posted about the test podcast.
- (NSArray<NSNotificationName> *)notificationNames {
    return [self.notifications valueForKey:@"name"];
}

// MARK: - Catching up

- (void)testCatchingUpReportsAPodcastThatWentOfflineMeanwhile {
    let manager = LWChannelManager.sharedManager;
    [manager takeFetchedObjects:@[ [self fetchedChannelInState:@"live" listeners:5] ] error:nil];

    [manager catchUpWithFetchedObjects:@[ [self fetchedChannelInState:@"offline" listeners:0] ]];

    XCTAssertEqualObjects(self.notificationNames, (@[ LWPushNotificationChannelStateUpdated ]));
    XCTAssertEqualObjects(self.notifications.firstObject.userInfo[kUserInfoChannelStateKey], @"offline");
}

- (void)testCatchingUpReportsAListenerCountThatChangedMeanwhile {
    let manager = LWChannelManager.sharedManager;
    [manager takeFetchedObjects:@[ [self fetchedChannelInState:@"live" listeners:5] ] error:nil];

    [manager catchUpWithFetchedObjects:@[ [self fetchedChannelInState:@"live" listeners:9] ]];

    XCTAssertEqualObjects(self.notificationNames, (@[ LWPushNotificationChannelListenerCountUpdated ]));
    XCTAssertEqualObjects(self.notifications.firstObject.userInfo[kUserInfoListenerCountKey], @9);
    XCTAssertEqual([manager loadedChannelWithId:kTestChannelId].listenerCount, 9);
}

- (void)testCatchingUpLeavesAPodcastAloneThatDidNotChange {
    let manager = LWChannelManager.sharedManager;
    [manager takeFetchedObjects:@[ [self fetchedChannelInState:@"live" listeners:5] ] error:nil];

    [manager catchUpWithFetchedObjects:@[ [self fetchedChannelInState:@"live" listeners:5] ]];

    XCTAssertEqual(self.notifications.count, 0);
}

- (void)testCatchingUpReportsAPodcastThatWasSwitchedOffMeanwhile {
    let manager = LWChannelManager.sharedManager;
    [manager takeFetchedObjects:@[ [self fetchedChannelInState:@"live" listeners:5] ] error:nil];

    [manager catchUpWithFetchedObjects:@[]];

    XCTAssertEqualObjects(self.notificationNames, (@[ LWPushNotificationChannelStateUpdated ]));
}

- (void)testCatchingUpReportsAPodcastThatIsNew {
    let manager = LWChannelManager.sharedManager;
    [manager takeFetchedObjects:@[] error:nil];

    [manager catchUpWithFetchedObjects:@[ [self fetchedChannelInState:@"live" listeners:5] ]];

    XCTAssertEqualObjects(self.notificationNames, (@[ LWPushNotificationChannelStateUpdated ]));
    XCTAssertEqualObjects(self.notifications.firstObject.userInfo[kUserInfoChannelStateKey], @"live");
}

- (void)testCatchingUpBeforeAnythingIsLoadedReportsNothing {
    let manager = LWChannelManager.sharedManager;
    [manager setValue:nil forKey:@"liveChannels"];
    [manager setValue:nil forKey:@"offlineChannels"];

    [manager catchUpWithFetchedObjects:@[ [self fetchedChannelInState:@"live" listeners:5] ]];

    XCTAssertEqual(self.notifications.count, 0, @"every podcast was reported as new");
}

@end
