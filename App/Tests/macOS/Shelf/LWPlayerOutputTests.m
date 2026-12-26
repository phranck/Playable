//
//  LWPlayerOutputTests.m
//  Where the sound goes when this Mac and AirPlay speakers are chosen together.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <XCTest/XCTest.h>

#import "LWShelfPlayerFixture.h"

/// Stands for a group. Nobody may call anything with it.
static PAGroup *const LWNoGroup = (PAGroup *)16;

/// Writes down what its group is told instead of telling it.
@interface LWToldOutput : LWAirPlayOutput
@property (nonatomic, readonly) NSMutableArray<NSNumber *> *told;
/// Has to come before `-close`, which would end the group.
- (void)forgetGroup;
@end

@implementation LWToldOutput
- (instancetype)initWithReceivers:(NSArray<LWAirPlayReceiver *> *)receivers senderName:(NSString *)senderName {
    if ((self = [super initWithReceivers:receivers senderName:senderName])) _told = NSMutableArray.new;
    return self;
}
- (void)tellGroup:(PAGroup *)group muted:(BOOL)muted { [self.told addObject:@(muted)]; }
- (void)forgetGroup { self.group = NULL; }
@end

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

// MARK: - Mute

/// Nothing is heard anywhere, and every volume stays.
- (void)assertMuted:(BOOL)muted {
    XCTAssertEqual(self.player.isMuted, muted);
    XCTAssertEqualWithAccuracy(self.player.lastStream.volume, muted ? 0 : 0.5F, 0.001);
    XCTAssertEqualWithAccuracy(self.player.localVolume, 0.5F, 0.001);
    if (!self.player.airPlayReceivers.count) return;
    XCTAssertEqual(self.player.output.isMuted, muted);
    XCTAssertEqual(self.player.airPlaySpeakerVolumes.count, self.player.airPlayReceivers.count);
    for (NSNumber *volume in self.player.airPlaySpeakerVolumes.allValues) XCTAssertEqualWithAccuracy(volume.floatValue, 0.5F, 0.001);
}

- (void)playHalfAsLoudOn:(NSArray<LWAirPlayReceiver *> *)speakers {
    self.player.localVolume = 0.5F;
    self.player.playsAlongSpeakers = YES;
    [self.player setupPlayerWithChannel:LWQuietPodcast(@"a")];
    [self.player.lastStream arrive];
    [self.player setAirPlayReceivers:speakers completionHandler:nil];
}

- (void)testMuteSilencesEveryOutputAndMovesNoVolume {
    [self playHalfAsLoudOn:@[self.kitchen]];
    [self assertMuted:NO];
    self.player.muted = YES;
    [self assertMuted:YES];
    self.player.muted = NO;
    [self assertMuted:NO];
}

- (void)testAMutedStreamStillFeedsTheSpeakersAndTheAnalyzer {
    [self playHalfAsLoudOn:@[self.kitchen]];
    __block NSUInteger levels = 0;
    id token = [self.player addSpectrumWatcher:^(NSArray<NSNumber *> *bands) { levels++; }];
    self.player.muted = YES;
    XCTAssertNotNil(self.player.lastStream.audioHandler, @"Without audio the speakers would stay silent for two seconds more");
    self.player.lastStream.spectrumHandler(@[@1]);
    XCTAssertEqual(levels, 1U);
    [self.player removeSpectrumWatcher:token];
}

- (void)testNoSpeakerStaysSilentAfterJoiningOrLeaving {
    let bath = LWQuietSpeaker(@"bath", @"Bad");
    [self playHalfAsLoudOn:@[self.kitchen]];
    self.player.muted = YES;
    [self.player setAirPlayReceivers:@[self.kitchen, bath] completionHandler:nil];
    [self assertMuted:YES];
    [self.player setAirPlayReceivers:@[bath] completionHandler:nil];
    [self assertMuted:YES];
    self.player.muted = NO;
    [self assertMuted:NO];
}

- (void)testANewGroupIsMutedAlongAndHeardAgain {
    [self playHalfAsLoudOn:@[]];
    self.player.muted = YES;
    [self.player setAirPlayReceivers:@[self.kitchen] completionHandler:nil];
    let first = self.player.output;
    [self assertMuted:YES];
    [self.player setAirPlayReceivers:@[] completionHandler:nil];
    [self assertMuted:YES];
    [self.player setAirPlayReceivers:@[self.kitchen] completionHandler:nil];
    XCTAssertNotEqual(self.player.output, first);
    [self assertMuted:YES];
    self.player.muted = NO;
    [self assertMuted:NO];
}

- (void)testThisMacStaysMutedWhenTheGroupBreaksAway {
    [self playHalfAsLoudOn:@[self.kitchen]];
    self.player.muted = YES;
    self.player.output.endedHandler();
    XCTAssertEqual(self.player.airPlayReceivers.count, 0U);
    [self assertMuted:YES];
    self.player.muted = NO;
    [self assertMuted:NO];
}

/// The speakers hold about two seconds of the old sound, which would come back when they are heard again.
- (void)testTheOldSoundIsGoneBeforeTheSpeakersAreHeardAgain {
    [self playHalfAsLoudOn:@[self.kitchen]];
    let discards = ^NSUInteger { return self.player.output.discards.count; };
    self.player.muted = YES;
    NSUInteger before = discards();
    [self.player pause];
    XCTAssertGreaterThan(discards(), before, @"pausing");
    [self.player resume];
    before = discards();
    [self.player setupPlayerWithChannel:LWQuietPodcast(@"b")];
    XCTAssertGreaterThan(discards(), before, @"another podcast");
    before = discards();
    [self.player startEpisode:LWQuietEpisode(1) at:0];
    XCTAssertGreaterThan(discards(), before, @"an episode");
    before = discards();
    [self.player jumpTo:100];
    XCTAssertGreaterThan(discards(), before, @"a jump");
    before = discards();
    [self.player stop];
    XCTAssertGreaterThan(discards(), before, @"stopping");
    XCTAssertFalse([self.player.output.discards containsObject:@NO]);
}

- (void)testAMuteEndsWithTheApp {
    [self playHalfAsLoudOn:@[self.kitchen]];
    self.player.muted = YES;
    self.player = LWQuietPlayer.new;
    [self playHalfAsLoudOn:@[self.kitchen]];
    [self assertMuted:NO];
}

- (void)testEveryGroupIsToldBeforeItGetsSound {
    let output = [[LWToldOutput alloc] initWithReceivers:@[self.kitchen] senderName:@"Tests"];
    output.muted = YES;
    XCTAssertEqualObjects(output.told, @[], @"There is no group yet");
    XCTAssertTrue([output adoptGroup:LWNoGroup]);
    XCTAssertEqualObjects(output.told, @[@YES]);
    output.muted = NO;
    XCTAssertEqualObjects(output.told, (@[@YES, @NO]));
    [output forgetGroup];

    [output close];
    XCTAssertFalse([output adoptGroup:LWNoGroup], @"It came too late");
}

@end
