//
//  LWShelfPlayerTests.m
//  How the player of the shelf follows the transport, tries again and stops by itself.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <XCTest/XCTest.h>

#import "LWCatalogNotifications.h"
#import "LWChannelManager.h"
#import "LWShelfPlayer.h"
#import "LWShelfPlayerFixture.h"

@interface LWShelfPlayerTests : XCTestCase
@property (nonatomic, strong) LWQuietPlayer *transport;
@property (nonatomic, strong) LWShelfPlayer *player;
@property (nonatomic) NSTimeInterval now;
@property (nonatomic) NSUInteger changes;
@end

@implementation LWShelfPlayerTests

- (void)setUp {
    self.now = 1000;
    self.transport = LWQuietPlayer.new;
    self.player = [self newPlayer];
}

- (LWShelfPlayer *)newPlayer {
    @weakify(self);
    let player = [[LWShelfPlayer alloc] initWithPlayer:self.transport clock:^{ @strongify(self); return self.now; }];
    player.didChange = ^{ @strongify(self); self.changes++; };
    return player;
}

- (void)pass:(NSTimeInterval)seconds {
    self.now += seconds;
    [self.player carryOut];
}

- (LWChannel *)listenTo:(NSString *)identifier {
    let podcast = LWQuietPodcast(identifier);
    [self.transport setupPlayerWithChannel:podcast];
    return podcast;
}

// MARK: - Listeners

- (void)testItTellsHowManyListen {
    XCTAssertEqual(self.player.listenerCount, 0);
    let podcast = [self listenTo:@"a"];
    let before = self.changes;
    podcast.listenerCount = 214;
    [NSNotificationCenter.defaultCenter postNotificationName:LWPushNotificationChannelListenerCountUpdated object:nil];
    [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
    XCTAssertEqual(self.player.listenerCount, 214);
    XCTAssertGreaterThan(self.changes, before);
}

// MARK: - Following the transport

- (void)testItAppearsWithTheFirstPodcastAndGoesWithStop {
    XCTAssertEqual(self.player.state.form, LWShelfPlayerFormHidden);
    XCTAssertNil(self.player.name);

    [self listenTo:@"a"];
    XCTAssertEqual(self.player.state.form, LWShelfPlayerFormSmall);
    XCTAssertEqual(self.player.state.sound, LWShelfPlayerSoundConnecting);
    XCTAssertEqualObjects(self.player.name, @"a");
    XCTAssertTrue(self.player.offersPause);
    XCTAssertGreaterThan(self.changes, 0);

    [self.transport stop];
    XCTAssertEqual(self.player.state.form, LWShelfPlayerFormHidden);
}

- (void)testTimeCountsOnlyWhilstSoundIsHeard {
    [self listenTo:@"a"];
    [self pass:3];
    [self.transport.lastStream arrive];
    [self pass:10];
    XCTAssertEqualWithAccuracy(self.player.heardTime, 10, 0.001);

    [self.player toggleSound];
    XCTAssertEqual(self.player.state.sound, LWShelfPlayerSoundPaused);
    XCTAssertFalse(self.player.offersPause);
    [self pass:100];
    [self.player toggleSound];
    [self.transport.lastStream arrive];
    [self pass:5];
    XCTAssertEqualWithAccuracy(self.player.heardTime, 15, 0.001);
}

- (void)testItTakesUpWhatPlaysAlready {
    [self listenTo:@"a"];
    [self.transport.lastStream arrive];
    self.player = [self newPlayer];
    XCTAssertEqual(self.player.state.sound, LWShelfPlayerSoundPlaying);

    [self.transport pause];
    self.player = [self newPlayer];
    XCTAssertEqual(self.player.state.sound, LWShelfPlayerSoundPaused);
    XCTAssertEqual(self.player.state.form, LWShelfPlayerFormSmall);
}

- (void)testAnotherPodcastStartsItsOwnTime {
    [self listenTo:@"a"];
    [self.transport.lastStream arrive];
    [self pass:10];
    [self listenTo:@"b"];
    [self.transport.lastStream arrive];
    [self pass:2];
    XCTAssertEqualObjects(self.player.name, @"b");
    XCTAssertEqualWithAccuracy(self.player.heardTime, 2, 0.001);
}

// MARK: - Failures

- (void)testABrokenStreamIsOpenedAgainAfterOneTwoAndFourSeconds {
    [self listenTo:@"a"];
    [self.transport.lastStream arrive];
    [self.transport.lastStream breakOff];
    XCTAssertEqual(self.player.state.sound, LWShelfPlayerSoundReconnecting);
    XCTAssertTrue(self.player.offersPause, @"The attempts can be ended");

    var streams = self.transport.streams.count;
    for (NSNumber *delay in @[@1, @2, @4]) {
        [self pass:delay.doubleValue - 0.1];
        XCTAssertEqual(self.transport.streams.count, streams);
        [self pass:0.1];
        XCTAssertEqual(self.transport.streams.count, ++streams);
        [self.transport.lastStream breakOff];
    }
    [self pass:8];
    [self.transport.lastStream arrive];
    XCTAssertEqual(self.player.state.sound, LWShelfPlayerSoundPlaying);
}

- (void)testASilentConnectionIsReplaced {
    [self listenTo:@"a"];
    [self.transport.lastStream arrive];
    [self.transport.lastStream runDry];
    XCTAssertEqual(self.player.state.sound, LWShelfPlayerSoundReconnecting);

    [self pass:1];
    XCTAssertEqual(self.transport.streams.count, 2U);
    [self pass:15];
    XCTAssertEqual(self.transport.streams.count, 3U, @"The attempt itself never answered");
}

- (void)testAfterTwoMinutesItWaitsForTheListener {
    [self listenTo:@"a"];
    for (NSUInteger second = 0; second < 125; second++) [self pass:1];
    XCTAssertEqual(self.player.state.sound, LWShelfPlayerSoundMissing);
    XCTAssertEqual(self.transport.status, LWPlayerStatusPaused, @"No connection stays open");
    let streams = self.transport.streams.count;
    [self pass:60];
    XCTAssertEqual(self.transport.streams.count, streams);

    [self.player toggleSound];
    XCTAssertEqual(self.player.state.sound, LWShelfPlayerSoundConnecting);
    XCTAssertEqual(self.transport.streams.count, streams + 1);
}

- (void)testPauseEndsTheAttempts {
    [self listenTo:@"a"];
    [self.transport.lastStream breakOff];
    [self.player toggleSound];
    XCTAssertEqual(self.player.state.sound, LWShelfPlayerSoundPaused);
    [self pass:60];
    XCTAssertEqual(self.transport.streams.count, 1U);
}

- (void)testTheEndOfTheBroadcastStaysVisible {
    let podcast = [self listenTo:@"a"];
    [self.transport.lastStream arrive];
    LWQuietEnd(podcast);
    [NSNotificationCenter.defaultCenter postNotificationName:LWCatalogDidRegroupNotification object:nil];
    XCTAssertEqual(self.player.state.sound, LWShelfPlayerSoundPlaying, @"What is left is still heard");

    [self.transport.lastStream breakOff];
    XCTAssertEqual(self.player.state.sound, LWShelfPlayerSoundEnded);
    XCTAssertEqual(self.player.state.form, LWShelfPlayerFormSmall);
    XCTAssertFalse(self.player.offersPause);
    [self pass:60];
    [self.player toggleSound];
    XCTAssertEqual(self.transport.streams.count, 1U, @"Nothing starts again");
}

// MARK: - Stopping by itself

- (void)testItFadesAndPauses {
    [self listenTo:@"a"];
    [self.transport.lastStream arrive];
    self.transport.localVolume = 0.6F;
    [self.player stopAfter:60];
    [self pass:30];
    XCTAssertEqual(self.transport.loudness, 1);
    [self pass:20];
    XCTAssertLessThan(self.transport.loudness, 1);
    XCTAssertEqualWithAccuracy(self.transport.localVolume, 0.6F, 0.001);

    [self pass:10];
    XCTAssertEqual(self.player.state.sound, LWShelfPlayerSoundPaused);
    XCTAssertEqual(self.player.state.stopDelay, 0);
    XCTAssertEqual(self.transport.loudness, 1, @"The next podcast is as loud as before");
}

// MARK: - The timer

- (void)testItActsByItselfOnTime {
    self.player = [[LWShelfPlayer alloc] initWithPlayer:self.transport clock:^{ return NSProcessInfo.processInfo.systemUptime; }];
    [self listenTo:@"a"];
    [self.transport.lastStream breakOff];
    let again = [self expectationWithDescription:@"a new attempt"];
    @weakify(self);
    self.player.didChange = ^{
        @strongify(self);
        if (self.transport.streams.count == 2) { self.player.didChange = nil; [again fulfill]; }
    };
    [self waitForExpectations:@[again] timeout:3];
}

- (void)testItIsReleased {
    __weak LWShelfPlayer *player;
    @autoreleasepool {
        [self listenTo:@"a"];
        [self.transport.lastStream breakOff];
        player = self.player;
        self.player = nil;
    }
    XCTAssertNil(player);
}

@end
