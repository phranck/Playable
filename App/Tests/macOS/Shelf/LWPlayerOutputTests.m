//
//  LWPlayerOutputTests.m
//  Where the sound goes when this Mac and AirPlay speakers are chosen together.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <XCTest/XCTest.h>

#import "LWShelfPlayerFixture.h"

@interface LWPlayerOutputTests : XCTestCase
@property (nonatomic, strong) LWQuietPlayer *player;
@property (nonatomic, strong) LWAirPlayReceiver *kitchen;
@end

@implementation LWPlayerOutputTests

- (void)setUp {
    self.player = LWQuietPlayer.new;
    self.kitchen = LWQuietSpeaker(@"kitchen", @"Küche");
}

- (void)testWithoutSpeakersThisMacPlaysAtOnce {
    [self.player setupPlayerWithChannel:LWQuietPodcast(@"a")];
    XCTAssertTrue(self.player.soundsHere);
    XCTAssertFalse(self.player.lastStream.localOutputSilenced);
    XCTAssertEqual(self.player.lastStream.speakerDelay, 0);
}

- (void)testASpeakerReplacesThisMacUnlessBothAreWanted {
    [self.player setupPlayerWithChannel:LWQuietPodcast(@"a")];
    [self.player setAirPlayReceivers:@[self.kitchen] completionHandler:nil];
    XCTAssertFalse(self.player.soundsHere);
    XCTAssertTrue(self.player.lastStream.localOutputSilenced);
    XCTAssertFalse(self.player.lastStream.waitsForSpeakers);

    self.player.playsAlongSpeakers = YES;
    XCTAssertTrue(self.player.soundsHere);
    XCTAssertFalse(self.player.lastStream.localOutputSilenced);
    XCTAssertTrue(self.player.lastStream.waitsForSpeakers);
    XCTAssertGreaterThan(self.player.lastStream.speakerDelay, 2);
}

- (void)testANewStreamKeepsBothOutputs {
    self.player.playsAlongSpeakers = YES;
    [self.player setAirPlayReceivers:@[self.kitchen] completionHandler:nil];
    [self.player setupPlayerWithChannel:LWQuietPodcast(@"a")];
    XCTAssertFalse(self.player.lastStream.localOutputSilenced);
    XCTAssertTrue(self.player.lastStream.waitsForSpeakers);
    XCTAssertTrue(isnan(self.player.lastStream.speakerLatency()), @"a group that is not open knows nothing");
    XCTAssertNotNil(self.player.lastStream.audioHandler);
}

- (void)testThisMacPlaysAtOnceAgainWithoutSpeakers {
    self.player.playsAlongSpeakers = YES;
    [self.player setupPlayerWithChannel:LWQuietPodcast(@"a")];
    [self.player setAirPlayReceivers:@[self.kitchen] completionHandler:nil];
    [self.player setAirPlayReceivers:@[] completionHandler:nil];
    XCTAssertTrue(self.player.soundsHere);
    XCTAssertEqual(self.player.lastStream.speakerDelay, 0);
    XCTAssertNil(self.player.lastStream.audioHandler);
}

- (void)testAChangeIsReported {
    [self.player setAirPlayReceivers:@[self.kitchen] completionHandler:nil];
    [self expectationForNotification:LWPlayerDidChangeAirPlayDestinationNotification object:nil handler:nil];
    self.player.playsAlongSpeakers = YES;
    [self waitForExpectationsWithTimeout:1 handler:nil];
}

- (void)testThisMacKeepsItsOwnVolumeBesideASpeaker {
    self.player.localVolume = 0.4f;
    self.player.playsAlongSpeakers = YES;
    [self.player setAirPlayReceivers:@[self.kitchen] completionHandler:nil];
    [self.player setAirPlayVolume:0.9f forReceiverIdentifier:@"kitchen" completionHandler:nil];
    XCTAssertEqualWithAccuracy(self.player.localVolume, 0.4f, 0.001);
    XCTAssertEqualWithAccuracy(self.player.airPlaySpeakerVolumes[@"kitchen"].floatValue, 0.9f, 0.001);
}

- (void)testLoudnessFadesTheSoundAndMovesNoVolume {
    let player = LWQuietPlayer.new;
    player.localVolume = 0.5F;
    [player setupPlayerWithChannel:LWQuietPodcast(@"a")];
    player.loudness = 0.5F;
    XCTAssertEqualWithAccuracy(player.lastStream.volume, 0.25F, 0.001);
    XCTAssertEqualWithAccuracy(player.localVolume, 0.5F, 0.001);

    [player setAirPlayReceivers:@[LWQuietSpeaker(@"s", @"Kitchen")] completionHandler:nil];
    XCTAssertEqualWithAccuracy(player.output.loudness, 0.5F, 0.001, @"A speaker that joins fades along");
    player.loudness = 1;
    XCTAssertEqualWithAccuracy(player.output.loudness, 1, 0.001);
    XCTAssertEqualWithAccuracy(player.output.volume, 0.5F, 0.001);
}

- (void)testSpeakersGetQuieterSamples {
    let format = [[AVAudioFormat alloc] initWithCommonFormat:AVAudioPCMFormatInt16 sampleRate:44100 channels:2 interleaved:YES];
    let buffer = [[AVAudioPCMBuffer alloc] initWithPCMFormat:format frameCapacity:2];
    buffer.frameLength = 2;
    int16_t *samples = buffer.int16ChannelData[0];
    samples[0] = 1000; samples[1] = -1000; samples[2] = INT16_MAX; samples[3] = INT16_MIN;
    [LWAirPlayOutput scaleBuffer:buffer by:0.5F];
    XCTAssertEqual(samples[0], 500);
    XCTAssertEqual(samples[1], -500);
    XCTAssertEqual(samples[2], INT16_MAX / 2);
    XCTAssertEqual(samples[3], INT16_MIN / 2);
}

@end
