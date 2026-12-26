//
//  LWEpisodePlaybackTests.m
//  How the one session plays episodes and broadcasts in turn.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <XCTest/XCTest.h>
#import "LWShelfPlayerFixture.h"

@interface LWEpisodePlaybackTests : XCTestCase
@property (nonatomic, strong) LWQuietPlayer *player;
@property (nonatomic, strong) LWQuietLibrary *library;
@end

@implementation LWEpisodePlaybackTests

- (void)setUp {
    self.player = LWQuietPlayer.new;
    self.library = LWQuietLibrary.new;
    self.player.library = self.library;
}

- (void)tearDown {
    [self.player stop];
    [self.library close];
}

- (LWEpisode *)play:(int64_t)number from:(NSTimeInterval)position {
    let episode = LWQuietEpisode(number);
    episode.position = position;
    [self.player playEpisode:episode];
    [self.player.lastEpisodeStream arrive];
    return episode;
}

- (void)testItBeginsWhereItWasLeft {
    let episode = [self play:1 from:300];
    XCTAssertEqual(self.player.currentEpisode, episode);
    XCTAssertEqual(self.player.position, 300);
    XCTAssertEqual(self.player.length, 1000);
    XCTAssertEqual(self.player.status, LWPlayerStatusPlaying);
    XCTAssertEqual(self.library.noted.count, 0, @"nothing was heard yet");
}

- (void)testAPauseKeepsTheConnectionAndNotesThePosition {
    let episode = [self play:1 from:0];
    self.player.lastEpisodeStream.place = 120;
    [self.player pause];
    XCTAssertEqual(self.player.status, LWPlayerStatusPaused);
    XCTAssertEqual(episode.position, 120);
    [self.player togglePlayback];
    XCTAssertEqual(self.player.episodeStreams, 1);
    XCTAssertEqualObjects(self.player.lastEpisodeStream.calls, (@[@"play", @"pause", @"play"]));
}

- (void)testOnlyOneThingPlaysAtATime {
    let podcast = LWQuietPodcast(@"live");
    [self.player setupPlayerWithChannel:podcast];
    [self.player.lastStream arrive];
    __block id stopped = nil;
    let watcher = [NSNotificationCenter.defaultCenter addObserverForName:LWPlayerDidStopPlayingNotification object:nil queue:nil
                                                              usingBlock:^(NSNotification *note) { stopped = note.userInfo[kUserInfoPlayingChannelKey]; }];
    let episode = [self play:1 from:0];
    [NSNotificationCenter.defaultCenter removeObserver:watcher];
    XCTAssertEqual(stopped, podcast);
    XCTAssertNil(self.player.currentChannel);

    self.player.lastEpisodeStream.place = 70;
    let stream = self.player.lastEpisodeStream;
    [self.player setupPlayerWithChannel:podcast];
    XCTAssertNil(self.player.currentEpisode);
    XCTAssertEqual(self.player.currentChannel, podcast);
    XCTAssertEqualObjects(stream.calls.lastObject, @"stop");
    XCTAssertEqual(episode.position, 70);
    XCTAssertEqual(self.player.position, 0);
    XCTAssertEqual(self.player.length, 0);
}

- (void)testAnotherEpisodeNotesTheOneBefore {
    let first = [self play:1 from:0];
    self.player.lastEpisodeStream.place = 50;
    [self play:2 from:10];
    XCTAssertEqual(first.position, 50);
    XCTAssertEqual(self.player.position, 10);
}

- (void)testTheSameEpisodeGoesOnUndisturbed {
    [self play:1 from:0];
    self.player.lastEpisodeStream.place = 50;
    let renamed = LWQuietEpisode(1);
    [self.player playEpisode:renamed];
    XCTAssertEqual(self.player.episodeStreams, 1);
    XCTAssertEqual(self.player.position, 50);
    XCTAssertEqual(self.player.currentEpisode, renamed);
}

- (void)testAJumpIsLimitedAndNoted {
    let episode = [self play:1 from:0];
    [self.player jumpTo:400];
    XCTAssertEqual(self.player.position, 400);
    XCTAssertEqual(episode.position, 400);
    [self.player jumpTo:-5];
    XCTAssertEqual(self.player.position, 0);
    [self.player jumpTo:5000];
    XCTAssertEqual(self.player.position, 1000);
    XCTAssertTrue(episode.isHeard);
}

/// Asks for an episode whose file has not told its length yet.
- (LWEpisode *)ask:(int64_t)number feedLength:(NSTimeInterval)length {
    let episode = LWQuietEpisode(number);
    episode.duration = length;
    [self.player playEpisode:episode];
    self.player.lastEpisodeStream.measured = 0;
    return episode;
}

- (void)testAChapterBehindATooShortLengthOfTheFeedNeitherEndsTheEpisodeNorCountsAsHeard {
    let episode = [self ask:1 feedLength:100];
    [self.player jumpTo:400];
    XCTAssertEqual(self.player.position, 400);
    XCTAssertEqual(self.library.noted.count, 0);
    [self.player pause];
    [self.player togglePlayback];
    XCTAssertEqual(self.player.position, 400, @"it does not begin again");
    XCTAssertFalse(episode.isHeard);

    self.player.lastEpisodeStream.measured = 1000;
    [self.player.lastEpisodeStream arrive];
    [self.player pause];
    XCTAssertEqual(episode.position, 400);
    XCTAssertEqual(episode.duration, 1000);
    XCTAssertFalse(episode.isHeard);
}

- (void)testAJumpBeforeALostConnectionIsNotForgotten {
    let episode = [self ask:1 feedLength:100];
    [self.player jumpTo:400];
    [self.player.lastEpisodeStream breakOff];
    XCTAssertEqual(self.player.position, 400);
    [self.player resume];
    XCTAssertEqual(self.player.lastEpisodeStream.place, 400);
    XCTAssertFalse(episode.isHeard);
}

- (void)testAGuessedLengthLimitsNothingAndMakesNothingHeard {
    let episode = [self ask:1 feedLength:300];
    self.player.lastEpisodeStream.guessed = 155;
    [self.player.lastEpisodeStream arrive];
    XCTAssertEqual(self.player.length, 300, @"the feed knows better");
    [self.player jumpTo:298];
    [self.player pause];
    XCTAssertEqual(episode.position, 298);
    XCTAssertEqual(episode.duration, 300);
    XCTAssertFalse(episode.isHeard);
    self.player.lastEpisodeStream.measured = 300;
    [self.player.lastEpisodeStream finish];
    XCTAssertTrue(episode.isHeard, @"its end was reached");

    let silent = [self ask:2 feedLength:0];
    self.player.lastEpisodeStream.guessed = 155;
    [self.player.lastEpisodeStream arrive];
    XCTAssertEqual(self.player.length, 155);
    self.player.lastEpisodeStream.place = 154;
    [self.player pause];
    XCTAssertEqual(silent.position, 154);
    XCTAssertEqual(silent.duration, 0);
    XCTAssertFalse(silent.isHeard);
}

- (void)testAGuessThatTheFeedConfirmsCounts {
    let episode = [self ask:1 feedLength:1000];
    self.player.lastEpisodeStream.guessed = 1003;
    [self.player.lastEpisodeStream arrive];
    self.player.lastEpisodeStream.place = 990;
    [self.player pause];
    XCTAssertTrue(episode.isHeard);
}

- (void)testALostConnectionGoesOnWhereItBroke {
    let episode = [self play:1 from:0];
    self.player.lastEpisodeStream.place = 222;
    [self.player.lastEpisodeStream breakOff];
    XCTAssertEqual(self.player.status, LWPlayerStatusEnded);
    XCTAssertNotNil(self.player.lastError);
    XCTAssertEqual(self.player.position, 222);
    XCTAssertEqual(episode.position, 222);
    [self.player jumpTo:230];
    [self.player resume];
    XCTAssertEqual(self.player.episodeStreams, 2);
    XCTAssertEqual(self.player.lastEpisodeStream.place, 230);
}

- (void)testAtItsEndItIsHeardAndBeginsAgain {
    let episode = [self play:1 from:900];
    [self.player.lastEpisodeStream finish];
    XCTAssertEqual(self.player.status, LWPlayerStatusPaused);
    XCTAssertTrue(episode.isHeard);
    XCTAssertEqual(episode.position, 0);
    [self.player togglePlayback];
    XCTAssertEqual(self.player.position, 0);
    XCTAssertTrue(episode.isHeard);
}

- (void)testWhilePlayingItIsNotedSparingly {
    [self play:1 from:0];
    self.player.lastEpisodeStream.place = 10;
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.7]];
    XCTAssertEqual(self.library.noted.count, 0);
    self.player.lastEpisodeStream.place = 16;
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:1.2]];
    XCTAssertEqualObjects(self.library.noted, @[@16]);
    self.player.lastEpisodeStream.place = 20;
    [self.player noteListening];
    XCTAssertEqualObjects(self.library.noted.lastObject, @20);
}

- (void)testStoppingNotesAndForgets {
    let episode = [self play:1 from:0];
    self.player.lastEpisodeStream.place = 33;
    [self.player stop];
    XCTAssertEqual(episode.position, 33);
    XCTAssertNil(self.player.currentEpisode);
    XCTAssertEqual(self.player.status, LWPlayerStatusUndefined);
}

- (void)testSpeakersMoveThePositionToWhatIsHeard {
    [self play:1 from:100];
    [self.player setAirPlayReceivers:@[LWQuietSpeaker(@"a", @"A")] completionHandler:nil];
    XCTAssertGreaterThan(self.player.lastEpisodeStream.speakerDelay, 2);
    XCTAssertTrue(self.player.lastEpisodeStream.isLocalOutputSilenced);
    [self.player setAirPlayReceivers:@[] completionHandler:nil];
    XCTAssertEqual(self.player.lastEpisodeStream.speakerDelay, 0);
    XCTAssertFalse(self.player.lastEpisodeStream.isLocalOutputSilenced);
}

@end
