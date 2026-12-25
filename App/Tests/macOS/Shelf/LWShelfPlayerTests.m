//
//  LWShelfPlayerTests.m
//  How the player of the shelf follows the transport, tries again and stops by itself.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <XCTest/XCTest.h>

#import "LWCatalogNotifications.h"
#import "LWChannelManager.h"
#import "LWNowPlayingOutput.h"
#import "LWPlayer+NowPlaying.h"
#import "LWShelfPlayer.h"
#import "LWShelfPlayerFixture.h"

/// Stands in for Control Center.
@interface LWQuietCenter : NSObject <LWNowPlayingOutput>
@property (nonatomic, copy) LWRemoteHandler commandHandler;
@property (nonatomic) LWRemoteCommands enabledCommands;
@property (nonatomic, copy) NSDictionary<NSString *, id> *nowPlayingInfo;
@property (nonatomic) MPNowPlayingPlaybackState playbackState;
@end

@implementation LWQuietCenter
@end

@interface LWNoCovers : NSObject <LWNowPlayingCovers>
@end

@implementation LWNoCovers
- (NSArray *)coverSourcesForChannel:(LWChannel *)channel { return @[]; }
- (MPMediaItemArtwork *)cachedArtworkForSource:(id)source { return nil; }
- (id<LWNowPlayingCoverRequest>)loadArtworkForSource:(id)source revision:(NSUInteger)revision
                                          completion:(void (^)(MPMediaItemArtwork *))completion { return nil; }
@end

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

/// Takes the podcast off the air.
- (void)end:(LWChannel *)podcast {
    LWQuietEnd(podcast);
    [NSNotificationCenter.defaultCenter postNotificationName:LWCatalogDidRegroupNotification object:nil];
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

- (void)testAPodcastBackOnAirCanBePlayedAgain {
    let podcast = [self listenTo:@"a"];
    [self.transport.lastStream arrive];
    [self end:podcast];
    [self.transport.lastStream breakOff];
    XCTAssertEqual(self.player.state.sound, LWShelfPlayerSoundEnded);

    LWQuietBegin(podcast);
    [NSNotificationCenter.defaultCenter postNotificationName:LWCatalogDidRegroupNotification object:nil];
    XCTAssertEqual(self.player.state.sound, LWShelfPlayerSoundPaused);
    XCTAssertEqual(self.transport.streams.count, 1U, @"Nothing starts by itself");
    [self.player toggleSound];
    [self.transport.lastStream arrive];
    XCTAssertEqual(self.player.state.sound, LWShelfPlayerSoundPlaying);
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

/// Lets the time run out and expects one quiet end.
- (void)expectTheTimerToStopOnce:(NSString *)state {
    [self.player stopAfter:900];
    let sound = self.player.state.sound;
    let before = self.changes;
    for (NSUInteger i = 0; i < 4; i++) [self pass:300];
    XCTAssertEqual(self.player.state.stopDelay, 0, @"%@", state);
    XCTAssertEqual(self.player.state.sound, sound, @"%@", state);
    XCTAssertEqual(self.transport.loudness, 1, @"%@", state);
    XCTAssertLessThan(self.changes - before, 10, @"%@", state);
}

- (void)testTheTimerRunsOutQuietlyWithoutSound {
    let podcast = [self listenTo:@"a"];
    [self.transport.lastStream arrive];
    [self.player toggleSound];
    [self expectTheTimerToStopOnce:@"paused"];

    [self.player toggleSound];
    for (NSUInteger second = 0; second < 125; second++) [self pass:1];
    XCTAssertEqual(self.player.state.sound, LWShelfPlayerSoundMissing);
    [self expectTheTimerToStopOnce:@"missing"];

    [self end:podcast];
    XCTAssertEqual(self.player.state.sound, LWShelfPlayerSoundEnded);
    [self expectTheTimerToStopOnce:@"ended"];
}

- (void)testTheTimerEndsTheAttempts {
    [self listenTo:@"a"];
    [self.transport.lastStream arrive];
    [self.player stopAfter:60];
    [self.transport.lastStream breakOff];
    [self pass:60];
    XCTAssertEqual(self.player.state.sound, LWShelfPlayerSoundPaused);
    XCTAssertEqual(self.transport.status, LWPlayerStatusPaused);
}

// MARK: - Media keys between two attempts

- (void)testMediaKeysOfferAndDoWhatTheButtonDoes {
    [self listenTo:@"a"];
    [self.transport.lastStream arrive];
    let output = LWQuietCenter.new;
    let center = [[LWNowPlaying alloc] initWithPlayer:self.transport output:output loader:LWNoCovers.new];
    [self.transport.lastStream breakOff];
    XCTAssertEqual(self.transport.status, LWPlayerStatusEnded);
    XCTAssertEqual(output.enabledCommands, LWRemoteStop | LWRemotePause | LWRemoteToggle);
    XCTAssertEqual(output.playbackState, MPNowPlayingPlaybackStatePlaying, @"A paused app would lose the media keys");

    XCTAssertEqual(output.commandHandler(LWRemoteToggle), MPRemoteCommandHandlerStatusSuccess);
    XCTAssertEqual(self.player.state.sound, LWShelfPlayerSoundPaused);
    XCTAssertEqual(output.enabledCommands, LWRemoteStop | LWRemotePlay | LWRemoteToggle);
    XCTAssertEqual(output.playbackState, MPNowPlayingPlaybackStatePaused);
    [self pass:60];
    XCTAssertEqual(self.transport.streams.count, 1U, @"The attempts are over");

    [self.player toggleSound];
    [self.transport.lastStream breakOff];
    XCTAssertEqual(output.commandHandler(LWRemoteStop), MPRemoteCommandHandlerStatusSuccess);
    XCTAssertEqual(self.player.state.form, LWShelfPlayerFormHidden);
    XCTAssertNotNil(center);
}

- (void)testTheOldWayToPauseEndsTheAttemptsAsWell {
    [self listenTo:@"a"];
    [self.transport.lastStream breakOff];
    [self.transport togglePlayback];
    XCTAssertEqual(self.player.state.sound, LWShelfPlayerSoundPaused);
    XCTAssertEqual(self.transport.streams.count, 1U);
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

// MARK: - Episodes

- (LWEpisode *)hear:(int64_t)number {
    let library = LWQuietLibrary.new;
    library.podcast = LWLibraryPodcast.new;
    library.podcast.name = @"The Podcast";
    library.chapters = LWQuietChapters(@[@0, @100, @500]);
    self.transport.library = library;
    let episode = LWQuietEpisode(number);
    [self.transport playEpisode:episode];
    return episode;
}

- (void)testAnEpisodeShowsItsPlaceItsChapterAndItsPodcast {
    let episode = [self hear:1];
    XCTAssertEqual(self.player.state.form, LWShelfPlayerFormSmall);
    XCTAssertEqual(self.player.episode, episode);
    XCTAssertEqualObjects(self.player.name, @"The Podcast");
    [self.transport.lastEpisodeStream arrive];
    XCTAssertEqual(self.player.state.sound, LWShelfPlayerSoundPlaying);
    [self pass:60];
    XCTAssertEqual(self.player.heardTime, 0, @"the stream knows the place, not the clock");
    XCTAssertEqual(self.player.chapterIndex, 0);
    self.transport.lastEpisodeStream.place = 499.8;
    XCTAssertEqual(self.player.heardTime, 499.8);
    XCTAssertEqual(self.player.chapterIndex, 2);
    XCTAssertEqual(self.player.length, 1000);
    XCTAssertEqual(self.player.listenerCount, 0);
    [NSNotificationCenter.defaultCenter postNotificationName:LWCatalogDidRegroupNotification object:nil];
    XCTAssertEqual(self.player.state.sound, LWShelfPlayerSoundPlaying);
}

- (void)testAnEpisodeSkipsAndABroadcastDoesNot {
    [self hear:1];
    [self.transport.lastEpisodeStream arrive];
    [self.player jumpTo:300];
    [self.player skipBack];
    XCTAssertEqual(self.player.heardTime, 285);
    [self.player skipAhead];
    XCTAssertEqual(self.player.heardTime, 315);

    [self listenTo:@"a"];
    [self.transport.lastStream arrive];
    [self.player skipAhead];
    XCTAssertEqual(self.player.heardTime, 0);
    XCTAssertNil(self.player.episode);
    XCTAssertEqual(self.player.chapters.count, 0);
}

- (void)testAPausedEpisodeGoesOnWithTheButton {
    [self hear:1];
    [self.transport.lastEpisodeStream arrive];
    self.transport.lastEpisodeStream.place = 40;
    [self.player toggleSound];
    XCTAssertEqual(self.player.state.sound, LWShelfPlayerSoundPaused);
    [self.player toggleSound];
    [self.transport.lastEpisodeStream arrive];
    XCTAssertEqual(self.player.state.sound, LWShelfPlayerSoundPlaying);
    XCTAssertEqual(self.transport.episodeStreams, 1);
}

- (void)testABrokenEpisodeTriesAgainAndGivesUp {
    [self hear:1];
    [self.transport.lastEpisodeStream arrive];
    self.transport.lastEpisodeStream.place = 40;
    [self.transport.lastEpisodeStream breakOff];
    XCTAssertEqual(self.player.state.sound, LWShelfPlayerSoundReconnecting);
    XCTAssertTrue(self.transport.triesAgain);
    [self pass:1];
    XCTAssertEqual(self.transport.episodeStreams, 2);
    XCTAssertEqual(self.player.heardTime, 40);
    // An attempt that hangs is replaced by a new one.
    [self pass:15];
    XCTAssertEqual(self.transport.episodeStreams, 3);
    [self pass:120];
    XCTAssertEqual(self.player.state.sound, LWShelfPlayerSoundMissing);
    XCTAssertEqual(self.transport.status, LWPlayerStatusPaused);
    XCTAssertEqual(self.player.heardTime, 40);
    [self.player toggleSound];
    [self.transport.lastEpisodeStream arrive];
    XCTAssertEqual(self.player.state.sound, LWShelfPlayerSoundPlaying);
}

- (void)testAnEpisodeThatRunsDryAfterAJumpIsNotLost {
    [self hear:1];
    [self.transport.lastEpisodeStream arrive];
    self.transport.lastEpisodeStream.statusHandler(LWAudioStreamStatusBuffering, nil);
    XCTAssertEqual(self.player.state.sound, LWShelfPlayerSoundConnecting);
    [self.transport.lastEpisodeStream arrive];
    XCTAssertEqual(self.player.state.sound, LWShelfPlayerSoundPlaying);
}

- (void)testTheChosenTimePausesAnEpisode {
    let episode = [self hear:1];
    [self.transport.lastEpisodeStream arrive];
    self.transport.lastEpisodeStream.place = 200;
    [self.player stopAfter:900];
    [self pass:890];
    XCTAssertLessThan(self.transport.loudness, 1);
    [self pass:10];
    XCTAssertEqual(self.player.state.sound, LWShelfPlayerSoundPaused);
    XCTAssertEqual(episode.position, 200);
    XCTAssertEqual(self.transport.loudness, 1);
}

- (void)testThePageWithTheChaptersNeedsSomeAndClosesWithTheirEpisode {
    [self listenTo:@"a"];
    [self.player togglePage:LWShelfPlayerPageChapters];
    XCTAssertEqual(self.player.state.form, LWShelfPlayerFormSmall);

    [self hear:1];
    [self.player togglePage:LWShelfPlayerPageChapters];
    XCTAssertEqual(self.player.state.form, LWShelfPlayerFormPage);
    [self.player togglePage:LWShelfPlayerPageSound];
    XCTAssertEqual(self.player.state.form, LWShelfPlayerFormPage);
    XCTAssertEqual(self.player.state.page, LWShelfPlayerPageSound);
    [self.player togglePage:LWShelfPlayerPageChapters];
    [self hear:2];
    XCTAssertEqual(self.player.state.form, LWShelfPlayerFormLarge);
    [self.player togglePage:LWShelfPlayerPageChapters];
    [self.player togglePage:LWShelfPlayerPageChapters];
    XCTAssertEqual(self.player.state.form, LWShelfPlayerFormLarge);
}

@end
