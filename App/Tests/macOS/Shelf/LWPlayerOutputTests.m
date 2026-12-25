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
    XCTAssertEqual(self.player.lastStream.localOutputDelay, 0);
}

- (void)testASpeakerReplacesThisMacUnlessBothAreWanted {
    [self.player setupPlayerWithChannel:LWQuietPodcast(@"a")];
    [self.player setAirPlayReceivers:@[self.kitchen] completionHandler:nil];
    XCTAssertFalse(self.player.soundsHere);
    XCTAssertTrue(self.player.lastStream.localOutputSilenced);

    self.player.playsAlongSpeakers = YES;
    XCTAssertTrue(self.player.soundsHere);
    XCTAssertFalse(self.player.lastStream.localOutputSilenced);
    XCTAssertEqual(self.player.lastStream.localOutputDelay, 2, @"the speakers play about two seconds later");
}

- (void)testANewStreamKeepsBothOutputs {
    self.player.playsAlongSpeakers = YES;
    [self.player setAirPlayReceivers:@[self.kitchen] completionHandler:nil];
    [self.player setupPlayerWithChannel:LWQuietPodcast(@"a")];
    XCTAssertFalse(self.player.lastStream.localOutputSilenced);
    XCTAssertEqual(self.player.lastStream.localOutputDelay, 2);
    XCTAssertNotNil(self.player.lastStream.audioHandler);
}

- (void)testThisMacPlaysAtOnceAgainWithoutSpeakers {
    self.player.playsAlongSpeakers = YES;
    [self.player setupPlayerWithChannel:LWQuietPodcast(@"a")];
    [self.player setAirPlayReceivers:@[self.kitchen] completionHandler:nil];
    [self.player setAirPlayReceivers:@[] completionHandler:nil];
    XCTAssertTrue(self.player.soundsHere);
    XCTAssertEqual(self.player.lastStream.localOutputDelay, 0);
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

@end
