//
//  LWShelfSoundTests.m
//  The outputs of the player, their volumes and what does not work.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <XCTest/XCTest.h>

#import "LWAirPlaySpeakerSearch.h"
#import "LWShelfPlayerFixture.h"
#import "LWShelfSound.h"
#import "NSColor+Shelf.h"
#import "NSUserDefaults+Playback.h"

static NSString *const kSuite = @"LWShelfSoundTests";

@interface LWShelfSoundTests : XCTestCase
@property (nonatomic, strong) LWQuietPlayer *transport;
@property (nonatomic, strong) LWQuietBrowser *browser;
@property (nonatomic, strong) NSUserDefaults *defaults;
@property (nonatomic, strong) LWShelfSound *sound;
@property (nonatomic, strong) LWAirPlayReceiver *kitchen, *study;
@end

@implementation LWShelfSoundTests

- (void)setUp {
    self.defaults = [[NSUserDefaults alloc] initWithSuiteName:kSuite];
    [self.defaults removePersistentDomainForName:kSuite];
    self.defaults.volumeLevelPersistenceBehaviour = LWPlayerVolumeLevelPersistenceBehaviourGlobal;
    self.defaults.playerVolume = 0.8F;
    self.transport = LWQuietPlayer.new;
    self.browser = LWQuietBrowser.new;
    self.kitchen = LWQuietSpeaker(@"kitchen", @"Küche");
    self.study = LWQuietSpeaker(@"study", @"Büro");
    self.sound = [self newSound];
}

- (void)tearDown { [self.defaults removePersistentDomainForName:kSuite]; }

- (LWShelfSound *)newSound {
    let browser = self.browser;
    let search = [[LWAirPlaySpeakerSearch alloc] initWithPatience:0.05 browserFactory:^{ return browser; }];
    return [[LWShelfSound alloc] initWithPlayer:self.transport search:search defaults:self.defaults];
}

- (void)findBoth {
    [self.sound open];
    [self.browser report:@[self.study, self.kitchen]];
}

- (NSArray<NSString *> *)on {
    let on = [NSPredicate predicateWithBlock:^BOOL(LWShelfOutput *output, NSDictionary *bindings) { return output.isOn; }];
    return [[self.sound.outputs filteredArrayUsingPredicate:on] valueForKey:@"identifier"];
}

- (float)levelOf:(NSString *)identifier {
    for (LWShelfOutput *output in self.sound.outputs) if ([output.identifier isEqualToString:identifier]) return output.level;
    return -1;
}

// MARK: - Speakers

- (void)testNothingSearchesBeforeThePageOpens {
    XCTAssertEqual(self.browser.starts, 0U);
    XCTAssertEqualObjects([self.sound.outputs valueForKey:@"identifier"], @[LWShelfThisMac]);
    [self findBoth];
    XCTAssertEqual(self.browser.starts, 1U);
    XCTAssertEqualObjects([self.sound.outputs valueForKey:@"name"], (@[self.sound.outputs[0].name, @"Büro", @"Küche"]));
    [self.sound close];
    XCTAssertEqual(self.browser.stops, 1U);
}

/// As Podlive showed it: what stands in the room, not only what its owner calls it.
- (void)testEveryOutputSaysWhichDeviceItIs {
    [self findBoth];
    let outputs = self.sound.outputs;
    XCTAssertGreaterThan(outputs[0].product.length, 0U);
    XCTAssertEqualObjects(outputs[1].product, @"Sonos One");
}

- (void)testTheFullProductNameFollowsFromTheNetwork {
    [self findBoth];
    self.browser.resolvedNames = @{@"study": @"SYMFONISK Bookshelf"};
    XCTAssertEqualObjects(self.sound.outputs[1].product, @"SYMFONISK Bookshelf");
    XCTAssertEqualObjects(self.sound.outputs[2].product, @"Sonos One");
}

- (void)testTheMacAndSpeakersSoundTogether {
    [self findBoth];
    [self.sound toggleOutput:@"kitchen"];
    XCTAssertEqualObjects(self.on, (@[LWShelfThisMac, @"kitchen"]));
    XCTAssertTrue(self.transport.soundsHere);
    [self.sound toggleOutput:@"study"];
    XCTAssertEqual(self.on.count, 3U);

    [self.sound toggleOutput:LWShelfThisMac];
    XCTAssertEqualObjects(self.on, (@[@"study", @"kitchen"]));
    XCTAssertFalse(self.transport.soundsHere);
}

- (void)testTheLastOutputStaysOn {
    [self.sound toggleOutput:LWShelfThisMac];
    XCTAssertEqualObjects(self.on, @[LWShelfThisMac]);
    [self findBoth];
    [self.sound toggleOutput:@"kitchen"];
    [self.sound toggleOutput:LWShelfThisMac];
    XCTAssertFalse(self.sound.canSwitchOff);
    [self.sound toggleOutput:@"kitchen"];
    XCTAssertEqualObjects(self.on, @[@"kitchen"]);
}

- (void)testWithoutSpeakersTheMacPlaysAloneAgain {
    [self findBoth];
    [self.sound toggleOutput:@"kitchen"];
    [self.sound toggleOutput:@"kitchen"];
    XCTAssertEqualObjects(self.on, @[LWShelfThisMac]);
    XCTAssertFalse(self.transport.playsAlongSpeakers);
}

- (void)testOnePressTakesTheSoundBackFromAllSpeakers {
    [self findBoth];
    XCTAssertFalse(self.sound.canPlayOnlyHere);
    [self.sound playOnlyHere];
    XCTAssertEqualObjects(self.on, @[LWShelfThisMac]);
    for (NSNumber *isWithMac in @[@YES, @NO]) {
        [self.sound toggleOutput:@"kitchen"];
        [self.sound toggleOutput:@"study"];
        if (!isWithMac.boolValue) [self.sound toggleOutput:LWShelfThisMac];
        self.sound.level = 0.3F;
        XCTAssertTrue(self.sound.canPlayOnlyHere);
        [self.sound playOnlyHere];
        XCTAssertEqualObjects(self.on, @[LWShelfThisMac]);
        XCTAssertTrue(self.transport.soundsHere);
        XCTAssertFalse(self.transport.playsAlongSpeakers);
        XCTAssertEqualWithAccuracy(self.transport.localVolume, 0.3, 0.001, @"It is as loud as before");
        XCTAssertFalse(self.sound.canPlayOnlyHere);
    }
}

- (void)testASpeakerInUseStaysWhenTheSearchEnds {
    [self findBoth];
    [self.sound toggleOutput:@"kitchen"];
    [self.sound close];
    XCTAssertEqualObjects([self.sound.outputs valueForKey:@"identifier"], (@[LWShelfThisMac, @"kitchen"]));
}

- (void)testARefusalIsASentence {
    [self findBoth];
    self.transport.refusal = [NSError errorWithDomain:LWAirPlayOutputErrorDomain code:LWAirPlayOutputErrorUnreachable userInfo:nil];
    [self.sound toggleOutput:@"kitchen"];
    XCTAssertEqualObjects(self.sound.note, self.kitchen.connectionFailureMessage);
    XCTAssertEqualObjects(self.sound.outputs.lastObject.failure, self.sound.note);
    XCTAssertNil(self.sound.outputs.firstObject.failure);
    XCTAssertFalse(self.sound.settingsHelp);
    XCTAssertEqualObjects(self.on, @[LWShelfThisMac]);
    XCTAssertFalse(self.transport.playsAlongSpeakers);

    self.transport.refusal = nil;
    [self.sound toggleOutput:@"kitchen"];
    XCTAssertNil(self.sound.note);
}

- (void)testEveryFailureHasAFewWordsForTheDisplay {
    [self findBoth];
    XCTAssertNil(self.sound.briefNote);
    let failure = ^(NSInteger code) { return [NSError errorWithDomain:LWAirPlayOutputErrorDomain code:code userInfo:nil]; };
    self.transport.refusal = failure(LWAirPlayOutputErrorPairingRefused);
    [self.sound toggleOutput:@"kitchen"];
    XCTAssertEqualObjects(self.sound.outputs.lastObject.briefFailure, NSLocalizedString(@"Access denied", @""));
    XCTAssertEqualObjects(self.sound.briefNote, NSLocalizedString(@"Access denied", @""));
    self.transport.refusal = failure(LWAirPlayOutputErrorUnreachable);
    [self.sound toggleOutput:@"kitchen"];
    XCTAssertEqualObjects(self.sound.briefNote, NSLocalizedString(@"No connection", @""));
    self.transport.refusal = nil;
    [self.sound toggleOutput:@"kitchen"];
    XCTAssertNil(self.sound.briefNote);
    XCTAssertNil(self.sound.outputs.lastObject.briefFailure);
    [self.sound toggleOutput:@"study"];
    self.transport.output.refusal = failure(LWAirPlayOutputErrorSenderFailed);
    [self.sound toggleOutput:@"kitchen"];
    XCTAssertEqualObjects(self.sound.note, self.kitchen.removalFailureMessage);
    XCTAssertEqualObjects(self.sound.briefNote, NSLocalizedString(@"Still connected", @""));
}

- (void)testAWithheldNetworkLeadsToTheSettings {
    self.browser.refusal = LWAirPlayBrowserProblemDenied;
    [self.sound open];
    XCTAssertNotNil(self.sound.note);
    XCTAssertTrue(self.sound.settingsHelp);

    self.browser.refusal = LWAirPlayBrowserProblemNone;
    [NSNotificationCenter.defaultCenter postNotificationName:NSApplicationDidBecomeActiveNotification object:NSApp];
    XCTAssertNil(self.sound.note, @"Allowed meanwhile");
    XCTAssertEqual(self.browser.starts, 2U);
}

- (void)testAccessWithdrawnWhilstThePageIsOpenIsSaid {
    [self findBoth];
    XCTAssertNil(self.sound.note);
    self.browser.refusal = LWAirPlayBrowserProblemDenied;
    [self.browser report:@[]];
    XCTAssertTrue(self.sound.settingsHelp);
}

- (void)testAQuietNetworkIsSaidAfterAShortWait {
    [self.sound open];
    XCTAssertNil(self.sound.note);
    [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.3]];
    XCTAssertNotNil(self.sound.note);
    XCTAssertFalse(self.sound.settingsHelp);
}

// MARK: - Volume

- (void)testTheUpperVolumeKeepsTheRatio {
    [self findBoth];
    [self.sound toggleOutput:@"kitchen"];
    [self.sound setLevel:0.4F ofOutput:@"kitchen"];
    XCTAssertEqualWithAccuracy(self.sound.level, 0.8, 0.001);

    self.sound.level = 0.4F;
    XCTAssertEqualWithAccuracy([self levelOf:LWShelfThisMac], 0.4, 0.001);
    XCTAssertEqualWithAccuracy([self levelOf:@"kitchen"], 0.2, 0.001);
    self.sound.level = 0;
    self.sound.level = 1;
    XCTAssertEqualWithAccuracy([self levelOf:@"kitchen"], 0.5, 0.001, @"Silence keeps the ratio as well");
    XCTAssertEqualWithAccuracy(self.transport.airPlaySpeakerVolumes[@"kitchen"].floatValue, 0.5, 0.001);
    XCTAssertEqualWithAccuracy(self.transport.localVolume, 1, 0.001);
}

/// Leaves only the kitchen on.
- (void)playInTheKitchen {
    [self findBoth];
    [self.sound toggleOutput:@"kitchen"];
    [self.sound toggleOutput:LWShelfThisMac];
    XCTAssertEqualObjects(self.on, @[@"kitchen"]);
}

- (void)testTheMacComesBackAsLoudAsTheTotal {
    [self playInTheKitchen];
    self.sound.level = 0.05F;
    [self.sound toggleOutput:LWShelfThisMac];
    XCTAssertEqualWithAccuracy([self levelOf:LWShelfThisMac], 0.05, 0.001);
    XCTAssertEqualWithAccuracy(self.transport.localVolume, 0.05, 0.001);
    XCTAssertEqualWithAccuracy(self.sound.level, 0.05, 0.001);
}

- (void)testTheMacComesBackAsLoudAsTheOnlySpeaker {
    [self playInTheKitchen];
    [self.sound setLevel:0.1F ofOutput:@"kitchen"];
    [self.sound toggleOutput:LWShelfThisMac];
    XCTAssertEqualWithAccuracy(self.transport.localVolume, 0.1, 0.001);

    [self.sound toggleOutput:LWShelfThisMac];
    [self.transport setAirPlayVolume:0.05F forReceiverIdentifier:@"kitchen" completionHandler:nil];
    [self.sound toggleOutput:LWShelfThisMac];
    XCTAssertLessThanOrEqual(self.transport.localVolume, 0.1F, @"Turned down on the speaker itself");
}

/// The same number is loud on one device and hardly heard on another.
- (void)testTheMacKeepsItsVolumeBesideASpeakerThatPlaysAtALowOne {
    [self findBoth];
    [self.sound toggleOutput:@"kitchen"];
    [self.sound setLevel:0.08F ofOutput:@"kitchen"];
    [self.sound toggleOutput:LWShelfThisMac];
    XCTAssertEqualWithAccuracy(self.transport.localVolume, 0.8, 0.001);
    [self.sound toggleOutput:LWShelfThisMac];
    [self.sound toggleOutput:@"kitchen"];
    XCTAssertEqualObjects(self.on, @[LWShelfThisMac]);
    XCTAssertEqualWithAccuracy(self.transport.localVolume, 0.8, 0.001);
    XCTAssertEqualWithAccuracy(self.defaults.playerVolume, 0.8, 0.001);
}

- (void)testAMacThatIsOffFollowsTheOthersInTheSameRatio {
    [self findBoth];
    [self.sound toggleOutput:@"kitchen"];
    [self.sound setLevel:0.2F ofOutput:@"kitchen"];
    [self.sound toggleOutput:LWShelfThisMac];
    self.sound.level = 0.1F;
    XCTAssertEqualWithAccuracy(self.transport.localVolume, 0.4, 0.001);
    self.sound.level = 0.9F;
    XCTAssertEqualWithAccuracy(self.transport.localVolume, 1, 0.001);
}

- (void)testAnotherSpeakerDoesNotTurnAMacThatIsOff {
    [self playInTheKitchen];
    [self.sound setLevel:0.2F ofOutput:@"kitchen"];
    let left = self.transport.localVolume;
    [self.sound toggleOutput:@"study"];
    [self.sound toggleOutput:@"kitchen"];
    XCTAssertEqualWithAccuracy(self.transport.localVolume, left, 0.001);
}

- (void)testTheMacKeepsItsVolumeBesideASilentSpeaker {
    [self findBoth];
    [self.sound toggleOutput:@"kitchen"];
    [self.sound setLevel:0 ofOutput:@"kitchen"];
    [self.sound toggleOutput:LWShelfThisMac];
    [self.sound setLevel:0.1F ofOutput:@"kitchen"];
    XCTAssertEqualWithAccuracy(self.transport.localVolume, 0.8, 0.001);
}

- (void)testALostSpeakerLeavesTheMacAsLoudAsItWas {
    [self playInTheKitchen];
    self.sound.level = 0.05F;
    self.transport.output.receiverLostHandler(@"kitchen");
    XCTAssertEqualObjects(self.on, @[LWShelfThisMac]);
    XCTAssertEqualWithAccuracy(self.transport.localVolume, 0.05, 0.001);

    [self playInTheKitchen];
    self.sound.level = 0.02F;
    self.transport.output.endedHandler();
    XCTAssertEqualObjects(self.on, @[LWShelfThisMac]);
    XCTAssertEqualWithAccuracy(self.transport.localVolume, 0.02, 0.001);
}

- (void)testAnotherPodcastDoesNotRaiseAMacThatIsOff {
    self.defaults.volumeLevelPersistenceBehaviour = LWPlayerVolumeLevelPersistenceBehaviourPerChannel;
    [self.defaults setPlayerVolume:0.9F forChannelId:@"b"];
    [self playInTheKitchen];
    self.sound.level = 0.05F;
    [self.transport setupPlayerWithChannel:LWQuietPodcast(@"b")];
    [self.sound toggleOutput:LWShelfThisMac];
    XCTAssertEqualWithAccuracy(self.transport.localVolume, 0.05, 0.001);
}

- (void)testTheNewestVolumeWinsAfterAFailedRequest {
    [self findBoth];
    [self.sound toggleOutput:@"kitchen"];
    let output = self.transport.output;
    output.holdsVolumes = YES;
    [self.sound setLevel:0.5F ofOutput:@"kitchen"];
    [self.sound setLevel:0.2F ofOutput:@"kitchen"];
    [output answer:[NSError errorWithDomain:LWAirPlayOutputErrorDomain code:LWAirPlayOutputErrorSenderFailed userInfo:nil]];
    [output answer:nil];
    XCTAssertEqualWithAccuracy(output.speakerVolumes[@"kitchen"].floatValue, 0.2, 0.001);
    XCTAssertEqualWithAccuracy([self levelOf:@"kitchen"], 0.2, 0.001);

    [self.sound setLevel:0.4F ofOutput:@"kitchen"];
    [output answer:nil];
    XCTAssertEqualWithAccuracy(output.speakerVolumes[@"kitchen"].floatValue, 0.4, 0.001);
}

- (void)testAVolumeTheSpeakerDidNotTakeGoesBack {
    [self findBoth];
    [self.sound toggleOutput:@"kitchen"];
    [self.sound setLevel:0.5F ofOutput:@"kitchen"];
    let output = self.transport.output;
    output.holdsVolumes = YES;
    __block NSUInteger changes = 0;
    self.sound.didChange = ^{ changes++; };
    for (NSNumber *level in @[@0.9F, @0.52F]) {
        [self.sound setLevel:level.floatValue ofOutput:@"kitchen"];
        XCTAssertEqualWithAccuracy([self levelOf:@"kitchen"], level.floatValue, 0.001);
        changes = 0;
        [output answer:[NSError errorWithDomain:LWAirPlayOutputErrorDomain code:LWAirPlayOutputErrorSenderFailed userInfo:nil]];
        XCTAssertEqualWithAccuracy([self levelOf:@"kitchen"], 0.5, 0.001);
        XCTAssertEqual(changes, 1U);
    }
    self.sound.level = 0.4F;
    XCTAssertEqualWithAccuracy([self levelOf:@"kitchen"], 0.25, 0.001, @"The ratio is the real one again");
}

- (void)testAnUnknownVolumeIsNotTheOneOfTheMac {
    [self findBoth];
    self.transport.silentSpeakers = [NSSet setWithObject:@"kitchen"];
    [self.sound toggleOutput:@"kitchen"];
    XCTAssertEqualObjects(self.on, (@[LWShelfThisMac, @"kitchen"]));
    XCTAssertTrue(self.sound.canSwitchOff);
    XCTAssertTrue(self.sound.outputs.firstObject.knowsLevel);
    XCTAssertFalse(self.sound.outputs.lastObject.knowsLevel);
    let output = self.transport.output;
    output.holdsVolumes = YES;
    self.sound.level = 0.4F;
    [self.sound setLevel:0.3F ofOutput:@"kitchen"];
    XCTAssertFalse(self.sound.outputs.lastObject.knowsLevel, @"Nobody turns what nobody knows");
    output.holdsVolumes = NO;

    [self.sound toggleOutput:LWShelfThisMac];
    XCTAssertEqualObjects(self.on, @[@"kitchen"]);
    XCTAssertFalse(self.sound.knowsLevel);
    XCTAssertEqualWithAccuracy(self.transport.localVolume, 0.4, 0.001);
    [self.sound toggleOutput:LWShelfThisMac];
    XCTAssertTrue(self.sound.knowsLevel);

    output.silentSpeakers = nil;
    [self.transport setAirPlayVolume:0.2F forReceiverIdentifier:@"kitchen" completionHandler:nil];
    XCTAssertTrue(self.sound.outputs.lastObject.knowsLevel);
    XCTAssertEqualWithAccuracy([self levelOf:@"kitchen"], 0.2, 0.001);
    self.sound.level = 0.8F;
    XCTAssertEqualWithAccuracy([self levelOf:@"kitchen"], 0.4, 0.001, @"From here on it has a ratio");
}

- (void)testAVolumeChangedElsewhereIsShown {
    [self findBoth];
    [self.sound toggleOutput:@"kitchen"];
    [self.transport setAirPlayVolume:0.1F forReceiverIdentifier:@"kitchen" completionHandler:nil];
    XCTAssertEqualWithAccuracy([self levelOf:@"kitchen"], 0.1, 0.001);
    self.transport.localVolume = 0.3F;
    XCTAssertEqualWithAccuracy([self levelOf:LWShelfThisMac], 0.3, 0.001);
}

- (void)testOneVolumeForAllPodcastsIsKept {
    XCTAssertEqualWithAccuracy(self.transport.localVolume, 0.8, 0.001);
    self.sound.level = 0.3F;
    XCTAssertEqualWithAccuracy(self.defaults.playerVolume, 0.3, 0.001);
}

- (void)testEveryPodcastCanKeepItsOwnVolume {
    self.defaults.volumeLevelPersistenceBehaviour = LWPlayerVolumeLevelPersistenceBehaviourPerChannel;
    [self.defaults setPlayerVolume:0.6F forChannelId:@"b"];
    [self.transport setupPlayerWithChannel:LWQuietPodcast(@"a")];
    self.sound.level = 0.2F;
    [self.transport setupPlayerWithChannel:LWQuietPodcast(@"b")];
    XCTAssertEqualWithAccuracy(self.sound.level, 0.6, 0.001);
    [self.transport setupPlayerWithChannel:LWQuietPodcast(@"a")];
    XCTAssertEqualWithAccuracy(self.sound.level, 0.2, 0.001);
}

@end
