//
//  LWShelfPlayerStateTests.m
//  What the player of the shelf shows, from the first sound to the end of a broadcast.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <XCTest/XCTest.h>
#import "LWShelfPlayerState.h"
#import "Macros.h"

@interface LWShelfPlayerStateTests : XCTestCase
@property (nonatomic, strong) LWShelfPlayerState *state;
@end

@implementation LWShelfPlayerStateTests

- (void)setUp {
    self.state = LWShelfPlayerState.new;
}

/// Starts a podcast at 100 seconds. Its sound arrives at once.
- (void)play {
    [self.state listenTo:@"a" at:100];
    [self.state soundArrivedAt:100];
}

/// Every moment at which the state asks for another attempt until `end`, while each attempt fails at once.
- (NSArray<NSNumber *> *)attemptsUntil:(NSTimeInterval)end {
    let attempts = [NSMutableArray<NSNumber *> array];
    while (self.state.nextMoment <= end) {
        let now = self.state.nextMoment;
        if (![self.state advanceTo:now]) continue;
        [attempts addObject:@(now)];
        [self.state soundWasLostAt:now];
    }
    return attempts;
}

// MARK: - The forms

- (void)testNothingIsThereBeforeTheFirstPodcast {
    XCTAssertEqual(self.state.form, LWShelfPlayerFormHidden);
    XCTAssertEqual(self.state.nextMoment, INFINITY);

    [self.state toggleLarge];
    [self.state toggleSpeakers];
    XCTAssertEqual(self.state.form, LWShelfPlayerFormHidden);
    XCTAssertFalse([self.state closeOneLevel]);
}

- (void)testTheFirstPodcastBringsTheSmallForm {
    [self.state listenTo:@"a" at:100];

    XCTAssertEqual(self.state.form, LWShelfPlayerFormSmall);
    XCTAssertEqual(self.state.sound, LWShelfPlayerSoundConnecting);
}

- (void)testTheSpeakersOpenStraightFromTheSmallForm {
    [self play];
    [self.state toggleSpeakers];
    XCTAssertEqual(self.state.form, LWShelfPlayerFormLarge);
    [self.state toggleLarge];
    XCTAssertEqual(self.state.form, LWShelfPlayerFormSmall);
}

- (void)testEscapeClosesOneLevelAfterTheOther {
    [self play];
    [self.state toggleSpeakers];

    XCTAssertTrue([self.state closeOneLevel]);
    XCTAssertEqual(self.state.form, LWShelfPlayerFormLarge);
    XCTAssertTrue([self.state closeOneLevel]);
    XCTAssertEqual(self.state.form, LWShelfPlayerFormSmall);
    XCTAssertFalse([self.state closeOneLevel]);
}

- (void)testAPlayerThatStaysLargeHasNoSmallForm {
    self.state.staysLarge = YES;
    XCTAssertEqual(self.state.form, LWShelfPlayerFormHidden);
    [self play];
    XCTAssertEqual(self.state.form, LWShelfPlayerFormLarge);
    [self.state toggleLarge];
    XCTAssertEqual(self.state.form, LWShelfPlayerFormLarge);
    [self.state toggleSpeakers];
    XCTAssertTrue([self.state closeOneLevel]);
    XCTAssertFalse([self.state closeOneLevel]);
    XCTAssertEqual(self.state.form, LWShelfPlayerFormLarge);

    self.state.staysLarge = NO;
    [self.state toggleLarge];
    [self.state toggleSpeakers];
    [self.state toggleLarge];
    self.state.staysLarge = YES;
    XCTAssertEqual(self.state.form, LWShelfPlayerFormLarge);
    XCTAssertFalse(self.state.showsSpeakers, @"Speakers kept for later close as well");
}

- (void)testAnotherPodcastKeepsTheForm {
    [self play];
    [self.state toggleLarge];
    [self.state listenTo:@"b" at:200];

    XCTAssertEqual(self.state.form, LWShelfPlayerFormLarge);
    XCTAssertEqualObjects(self.state.podcastID, @"b");
}

- (void)testSpeakersAndChaptersStandSideBySideAndCloseOneAfterTheOther {
    [self.state toggleSpeakers];
    XCTAssertFalse(self.state.showsSpeakers, @"Nothing plays");
    [self.state listenTo:@"a" episode:1 at:0];
    [self.state toggleSpeakers];
    [self.state toggleChapters];
    XCTAssertEqual(self.state.form, LWShelfPlayerFormLarge);
    XCTAssertTrue(self.state.showsSpeakers && self.state.showsChapters);

    XCTAssertTrue(self.state.closeOneLevel);
    XCTAssertFalse(self.state.showsSpeakers);
    XCTAssertTrue(self.state.closeOneLevel);
    XCTAssertFalse(self.state.showsChapters);
    XCTAssertTrue(self.state.closeOneLevel);
    XCTAssertEqual(self.state.form, LWShelfPlayerFormSmall);
    XCTAssertFalse(self.state.closeOneLevel);
}

- (void)testAnotherEpisodeClosesOnlyTheChapters {
    [self.state listenTo:@"a" episode:1 at:0];
    [self.state toggleSpeakers];
    [self.state toggleChapters];
    [self.state listenTo:@"a" episode:1 at:1];
    XCTAssertTrue(self.state.showsChapters, @"The same episode connects again");
    [self.state listenTo:@"a" episode:2 at:2];
    XCTAssertFalse(self.state.showsChapters);
    XCTAssertTrue(self.state.showsSpeakers);
}

- (void)testTheSmallFormOpensWhatIsAskedFor {
    [self.state listenTo:@"a" at:0];
    [self.state toggleSpeakers];
    [self.state toggleLarge];
    XCTAssertTrue(self.state.showsSpeakers, @"Kept for the next time");
    [self.state toggleSpeakers];
    XCTAssertEqual(self.state.form, LWShelfPlayerFormLarge);
    XCTAssertTrue(self.state.showsSpeakers);
}

- (void)testStoppingTakesThePlayerAway {
    [self play];
    [self.state toggleLarge];
    [self.state stop];

    XCTAssertEqual(self.state.form, LWShelfPlayerFormHidden);
    XCTAssertEqual(self.state.sound, LWShelfPlayerSoundNone);
    XCTAssertNil(self.state.podcastID);
}

// MARK: - The running time

- (void)testTimeCountsOnlyWhileSoundIsHeard {
    [self.state listenTo:@"a" at:100];
    XCTAssertEqual([self.state heardTimeAt:105], 0);
    [self.state soundArrivedAt:105];
    XCTAssertEqual([self.state heardTimeAt:115], 10);
    [self.state pauseAt:120];
    XCTAssertEqual([self.state heardTimeAt:500], 15);

    [self.state listenTo:@"a" at:500];
    [self.state soundArrivedAt:501];
    XCTAssertEqual([self.state heardTimeAt:506], 20, @"goes on after a pause");
}

- (void)testAReconnectionKeepsTheTimeHeardSoFar {
    [self play];
    [self.state soundWasLostAt:130];
    XCTAssertEqual([self.state heardTimeAt:140], 30);
    [self.state soundArrivedAt:140];
    XCTAssertEqual([self.state heardTimeAt:141], 31);
}

- (void)testAnotherPodcastStartsAtZero {
    [self play];
    [self.state listenTo:@"b" at:160];
    [self.state soundArrivedAt:160];
    XCTAssertEqual([self.state heardTimeAt:163], 3);
}

- (void)testSoundThatIsReportedTwiceCountsOnce {
    [self play];
    [self.state soundArrivedAt:110];
    XCTAssertEqual([self.state heardTimeAt:120], 20);
}

// MARK: - Loading

- (void)testLoadingShowsOnlyAfterFourHundredMilliseconds {
    [self.state listenTo:@"a" at:100];
    XCTAssertFalse([self.state showsLoadingAt:100.39]);
    XCTAssertEqualWithAccuracy(self.state.nextMoment, 100.4, 1e-9);
    XCTAssertFalse([self.state advanceTo:100.4]);
    XCTAssertTrue([self.state showsLoadingAt:100.4]);
    [self.state soundArrivedAt:101];
    XCTAssertFalse([self.state showsLoadingAt:102]);
}

// MARK: - Failures

- (void)testAttemptsFollowAfterOneTwoFourEightAndThenEveryFifteenSeconds {
    [self play];
    [self.state soundWasLostAt:200];
    XCTAssertEqual(self.state.sound, LWShelfPlayerSoundReconnecting);

    XCTAssertEqualObjects([self attemptsUntil:262], (@[@201, @203, @207, @215, @230, @245, @260]));
}

- (void)testAfterTwoMinutesItWaitsForTheListener {
    [self play];
    [self.state soundWasLostAt:200];
    [self attemptsUntil:1000];

    XCTAssertEqual(self.state.sound, LWShelfPlayerSoundMissing);
    XCTAssertEqual(self.state.nextMoment, INFINITY);

    [self.state listenTo:@"a" at:1000];
    XCTAssertEqual(self.state.sound, LWShelfPlayerSoundConnecting);
    [self.state soundWasLostAt:1001];
    XCTAssertEqual(self.state.nextMoment, 1002, @"the attempts begin anew");
}

- (void)testTheTwoMinutesEndExactly {
    [self play];
    [self.state soundWasLostAt:200];
    [self attemptsUntil:319.9];
    XCTAssertEqual(self.state.sound, LWShelfPlayerSoundReconnecting);
    XCTAssertFalse([self.state advanceTo:320]);
    XCTAssertEqual(self.state.sound, LWShelfPlayerSoundMissing);
}

- (void)testAnAttemptWithoutAnAnswerIsFollowedByTheNext {
    [self play];
    [self.state soundWasLostAt:200];
    XCTAssertTrue([self.state advanceTo:201]);
    XCTAssertFalse([self.state advanceTo:203], @"a slow connection gets its time");
    XCTAssertTrue([self.state advanceTo:216]);
}

- (void)testAFirstConnectionWithoutAnAnswerIsAttemptedAgain {
    [self.state listenTo:@"a" at:100];
    XCTAssertFalse([self.state advanceTo:114]);
    XCTAssertTrue([self.state advanceTo:115]);
    XCTAssertEqual(self.state.sound, LWShelfPlayerSoundReconnecting);
}

- (void)testSoundResetsTheAttempts {
    [self play];
    [self.state soundWasLostAt:200];
    [self attemptsUntil:230];
    [self.state soundArrivedAt:231];
    XCTAssertEqual(self.state.nextMoment, INFINITY);
    [self.state soundWasLostAt:300];
    XCTAssertEqual(self.state.nextMoment, 301);
}

- (void)testPausingEndsTheAttempts {
    [self play];
    [self.state soundWasLostAt:200];
    [self.state pauseAt:200.5];
    XCTAssertEqual(self.state.sound, LWShelfPlayerSoundPaused);
    XCTAssertEqual(self.state.nextMoment, INFINITY);
    [self.state soundWasLostAt:201];
    XCTAssertEqual(self.state.sound, LWShelfPlayerSoundPaused);
}

// MARK: - The end of a broadcast

- (void)testLostSoundAfterTheBroadcastIsItsEnd {
    [self play];
    [self.state setOnAir:NO];
    XCTAssertEqual(self.state.sound, LWShelfPlayerSoundPlaying, @"what has arrived is still heard");
    [self.state soundWasLostAt:200];

    XCTAssertEqual(self.state.sound, LWShelfPlayerSoundEnded);
    XCTAssertEqual(self.state.form, LWShelfPlayerFormSmall);
    XCTAssertEqual(self.state.nextMoment, INFINITY);
    XCTAssertEqual([self.state heardTimeAt:900], 100);
}

- (void)testTheEndIsAlsoNoticedWhileReconnectingPausedOrMissing {
    [self play];
    [self.state soundWasLostAt:200];
    [self.state setOnAir:NO];
    XCTAssertEqual(self.state.sound, LWShelfPlayerSoundEnded);

    [self.state listenTo:@"b" at:300];
    [self.state soundArrivedAt:300];
    [self.state pauseAt:310];
    [self.state setOnAir:NO];
    XCTAssertEqual(self.state.sound, LWShelfPlayerSoundEnded);

    [self.state listenTo:@"c" at:400];
    [self.state soundWasLostAt:401];
    [self attemptsUntil:1000];
    [self.state setOnAir:NO];
    XCTAssertEqual(self.state.sound, LWShelfPlayerSoundEnded);
}

- (void)testOnlyABroadcastOnAirCanBePlayedAgain {
    [self play];
    XCTAssertTrue(self.state.canPlay);
    [self.state setOnAir:NO];
    [self.state soundWasLostAt:200];
    XCTAssertFalse(self.state.canPlay);
    [self.state setOnAir:YES];
    XCTAssertTrue(self.state.canPlay);
    XCTAssertEqual(self.state.sound, LWShelfPlayerSoundPaused, @"it waits for the listener and is no longer over");
}

@end
