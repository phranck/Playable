//
//  LWAirPlayOutputConversionTests.m
//  What Playable hands a speaker, checked sample by sample.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <XCTest/XCTest.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <sys/sysctl.h>

#import "LWAirPlayReceiver.h"
#import "LWPlayer.h"
#import "LWPrivateInterfaces.h"
#import "AirplayKit.h"
#import "XCTestCase+Playable.h"

/**
 The seam between the player and the speaker.

 The tap produces whatever the stream happens to be, in floating point and split
 by channel, and only interleaved 16-bit stereo at 44100 goes over the wire. A
 mistake in between is heard as distortion and reported as a bad speaker or a
 bad connection, and nothing on that path refuses a wrong sample.
 */
@interface LWAirPlayOutputConversionTests : XCTestCase
@property (nonatomic, strong) LWAirPlayOutput *output;
@end

@interface LWPlayer (VolumeRoutingTests)
- (void)adoptAirPlayVolumesFromOutput:(nullable LWAirPlayOutput *)output;
@end

@interface LWPlayerVolumeRoutingTests : XCTestCase
@end

@implementation LWPlayerVolumeRoutingTests

- (LWPlayer *)playerWithLocalVolume:(float)volume {
    // Do not initialize the singleton: this test must not open the user's volume-memory file.
    LWPlayer *player = [LWPlayer alloc];
    let stream = [[LWAudioStream alloc] initWithURL:[NSURL URLWithString:@"https://test.invalid/audio"]];
    [player setValue:stream forKey:@"stream"];
    player.volume = volume;
    return player;
}

- (LWAirPlayOutput *)testOutput {
    let receiver = [[LWAirPlayReceiver alloc] initWithIdentifier:@"test" name:@"Test"
                                                       host:@"test.invalid" port:7000 model:@"One"
                                               manufacturer:@"Sonos"];
    return [[LWAirPlayOutput alloc] initWithReceiver:receiver senderName:@"Tests"];
}

- (void)testSpeakerFeedbackDoesNotChangeTheMacVolumeWhenReturningFromAirPlay {
    let player = [self playerWithLocalVolume:0.65f];
    LWAudioStream *stream = [player valueForKey:@"stream"];
    let output = [self testOutput];
    [output setValue:@0.2f forKey:@"groupVolume"];
    [output setValue:@{ @"test": @0.2f } forKey:@"speakerVolumes"];
    [player setValue:output forKey:@"airPlayOutput"];
    [player adoptAirPlayVolumesFromOutput:output];

    XCTAssertEqualWithAccuracy(player.volume, 0.2f, 0.001f);
    XCTAssertEqualWithAccuracy(stream.volume, 0.65f, 0.001f,
                               @"speaker feedback must not overwrite the Mac mixer level");

    [player setValue:nil forKey:@"airPlayOutput"];
    [player adoptAirPlayVolumesFromOutput:nil];
    XCTAssertEqualWithAccuracy(player.volume, 0.65f, 0.001f);
    XCTAssertEqualWithAccuracy(stream.volume, 0.65f, 0.001f);
}

- (void)testMainSliderChangesOnlyTheActiveAirPlayDestination {
    let player = [self playerWithLocalVolume:0.65f];
    LWAudioStream *stream = [player valueForKey:@"stream"];
    let output = [self testOutput];
    [player setValue:output forKey:@"airPlayOutput"];
    player.volume = 0.4f;

    XCTAssertEqualWithAccuracy(output.volume, 0.4f, 0.001f);
    XCTAssertEqualWithAccuracy(stream.volume, 0.65f, 0.001f);
    [player setValue:nil forKey:@"airPlayOutput"];
    XCTAssertEqualWithAccuracy(player.volume, 0.65f, 0.001f);
}

@end

@interface LWAirPlayOutput (GroupingTests)
- (NSArray<NSString *> *)removeMissingReceiversFromIdentifiers:(NSSet<NSString *> *)identifiers;
- (void)publishObservedSessionVolumes:(NSDictionary<NSString *, NSNumber *> *)volumes
                         groupVolume:(nullable NSNumber *)groupVolume;
@property (nonatomic, readonly) NSDictionary<NSString *, NSNumber *> *speakerVolumes;
@property (nonatomic, readonly, nullable) NSNumber *groupVolume;
@property (nonatomic, copy, nullable) void (^volumeChangedHandler)(NSDictionary<NSString *, NSNumber *> *volumes,
                                                                   NSNumber *_Nullable groupVolume);
@end

@implementation LWAirPlayOutputConversionTests

- (void)testCVolumeMemoryDefaultsToOffAndCanBeEnabledWithoutCreatingAFile {
    let folder = [NSTemporaryDirectory() stringByAppendingPathComponent:
                  [NSString stringWithFormat:@"Playable-volume-memory-%@", NSUUID.UUID.UUIDString]];
    let file = [folder stringByAppendingPathComponent:@"volumes.json"];
    PAResult result = PAResultInternal;
    PAVolumeMemory *memory = pa_volume_memory_open(file.UTF8String, false, &result);
    XCTAssertNotEqual(memory, NULL);
    XCTAssertEqual(result, PAResultOK);
    XCTAssertFalse(pa_volume_memory_is_enabled(memory));
    pa_volume_memory_set_enabled(memory, true);
    XCTAssertTrue(pa_volume_memory_is_enabled(memory));
    XCTAssertEqual(pa_volume_memory_last_error(memory, NULL, 0), 0);
    XCTAssertFalse([NSFileManager.defaultManager fileExistsAtPath:file]);
    pa_volume_memory_close(memory);
}

- (void)testCVolumeMemoryRejectsCorruptFileWithoutReplacingIt {
    let folder = [NSTemporaryDirectory() stringByAppendingPathComponent:
                  [NSString stringWithFormat:@"Playable-volume-memory-%@", NSUUID.UUID.UUIDString]];
    XCTAssertTrue([NSFileManager.defaultManager createDirectoryAtPath:folder
                                            withIntermediateDirectories:YES attributes:nil error:nil]);
    @try {
        let file = [folder stringByAppendingPathComponent:@"volumes.json"];
        let corrupt = [@"not-json" dataUsingEncoding:NSUTF8StringEncoding];
        XCTAssertTrue([corrupt writeToFile:file atomically:YES]);
        PAResult result = PAResultOK;
        PAVolumeMemory *memory = pa_volume_memory_open(file.UTF8String, true, &result);
        XCTAssertEqual(memory, NULL);
        XCTAssertEqual(result, PAResultInternal);
        XCTAssertEqualObjects([NSData dataWithContentsOfFile:file], corrupt);
    } @finally {
        [NSFileManager.defaultManager removeItemAtPath:folder error:nil];
    }
}

- (void)setUp {
    [super setUp];

    // No group is opened, because converting does not need one. Nothing here
    // reaches the network.
    let receiver = [[LWAirPlayReceiver alloc] initWithIdentifier:@"test"
                                                            name:@"Test"
                                                            host:@"test.invalid"
                                                            port:7000
                                                           model:@"Test"
                                                    manufacturer:@"Test"];
    self.output = [[LWAirPlayOutput alloc] initWithReceiver:receiver senderName:@"Tests"];
}

// MARK: - Building the input the tap would produce

/// A buffer in the shape a player node's tap hands over: float, split by channel.
- (AVAudioPCMBuffer *)floatBufferAtRate:(double)rate
                               channels:(AVAudioChannelCount)channels
                                 frames:(AVAudioFrameCount)frames
                                 filler:(float (^)(AVAudioChannelCount channel, AVAudioFrameCount frame))filler {
    let format = [[AVAudioFormat alloc] initStandardFormatWithSampleRate:rate channels:channels];
    let buffer = [[AVAudioPCMBuffer alloc] initWithPCMFormat:format frameCapacity:frames];
    buffer.frameLength = frames;

    for (AVAudioChannelCount channel = 0; channel < channels; channel++) {
        for (AVAudioFrameCount frame = 0; frame < frames; frame++) {
            buffer.floatChannelData[channel][frame] = filler(channel, frame);
        }
    }

    return buffer;
}

// MARK: - What comes out

- (void)testTheResultIsAlwaysInterleavedSixteenBitStereoAtTheRateAirPlayCarries {
    let buffer = [self floatBufferAtRate:48000 channels:2 frames:480 filler:^float(AVAudioChannelCount channel, AVAudioFrameCount frame) {
        return 0.0f;
    }];

    let converted = [self.output convertBuffer:buffer];

    XCTAssertEqual(converted.format.sampleRate, (double)PA_SAMPLE_RATE);
    XCTAssertEqual(converted.format.channelCount, (AVAudioChannelCount)PA_CHANNELS);
    XCTAssertEqual(converted.format.commonFormat, AVAudioPCMFormatInt16);
    XCTAssertTrue(converted.format.isInterleaved);
    XCTAssertNotEqual(converted.int16ChannelData, NULL);
}

- (void)testTheTwoChannelsStayApartAndLandAlternating {
    // Left at a quarter of full scale and right at the negative half, constant,
    // so a swap or a fold to mono is visible in the first two samples.
    let buffer = [self floatBufferAtRate:44100 channels:2 frames:64 filler:^float(AVAudioChannelCount channel, AVAudioFrameCount frame) {
        return (channel == 0) ? 0.25f : -0.5f;
    }];

    let converted = [self.output convertBuffer:buffer];
    XCTAssertEqual(converted.frameLength, (AVAudioFrameCount)64);

    let samples = converted.int16ChannelData[0];

    // Interleaved, so the left channel is at even indices and the right at odd.
    for (AVAudioFrameCount frame = 0; frame < converted.frameLength; frame++) {
        XCTAssertEqualWithAccuracy(samples[frame * 2] / (float)INT16_MAX, 0.25f, 0.001f);
        XCTAssertEqualWithAccuracy(samples[frame * 2 + 1] / (float)INT16_MAX, -0.5f, 0.001f);
    }
}

- (void)testFullScaleFloatArrivesAsFullScaleAndDoesNotWrap {
    // The failure worth catching: a sample at the top of the range coming out
    // at the bottom of it, which is a change of sign at full volume and is
    // heard as a loud crack rather than as anything quiet.
    let buffer = [self floatBufferAtRate:44100 channels:2 frames:32 filler:^float(AVAudioChannelCount channel, AVAudioFrameCount frame) {
        return (frame % 2 == 0) ? 1.0f : -1.0f;
    }];

    let converted = [self.output convertBuffer:buffer];
    let samples = converted.int16ChannelData[0];

    for (AVAudioFrameCount frame = 0; frame < converted.frameLength; frame++) {
        let expected = (frame % 2 == 0) ? 1 : -1;
        XCTAssertEqual(samples[frame * 2] > 0 ? 1 : -1, expected, @"the sign turned over at frame %u", frame);
        XCTAssertGreaterThan(abs(samples[frame * 2]), INT16_MAX / 2, @"full scale came out quiet");
    }
}

- (void)testAMonoStreamReachesBothChannels {
    // Plenty of podcasts are mono, and a receiver takes stereo only.
    let buffer = [self floatBufferAtRate:44100 channels:1 frames:32 filler:^float(AVAudioChannelCount channel, AVAudioFrameCount frame) {
        return 0.5f;
    }];

    let converted = [self.output convertBuffer:buffer];
    XCTAssertEqual(converted.format.channelCount, (AVAudioChannelCount)2);

    let samples = converted.int16ChannelData[0];
    XCTAssertNotEqual(samples[0], 0, @"the left channel is silent");
    XCTAssertNotEqual(samples[1], 0, @"the right channel is silent");
}

- (void)testARateThatIsNotTheOneAirPlayCarriesLosesNothingOverAStream {
    // 48000 in, 44100 out, so the frame count has to fall by about eight per
    // cent and no further. A single call comes back short, because the
    // converter keeps what it has not emitted yet and hands it over on the next
    // one. Over a run of buffers that has to come out even: anything missing is
    // audio that was thrown away, and eight per cent of a stream quietly
    // disappearing is heard as roughness rather than as a gap.
    let buffers = 20;
    let framesPerBuffer = 1024;
    AVAudioFrameCount produced = 0;

    for (NSInteger index = 0; index < buffers; index++) {
        let buffer = [self floatBufferAtRate:48000 channels:2 frames:framesPerBuffer filler:^float(AVAudioChannelCount channel, AVAudioFrameCount frame) {
            return sinf(2.0f * (float)M_PI * 440.0f * (index * framesPerBuffer + frame) / 48000.0f) * 0.5f;
        }];

        produced += [self.output convertBuffer:buffer].frameLength;
    }

    let expected = (double)(buffers * framesPerBuffer) * (double)PA_SAMPLE_RATE / 48000.0;

    // One buffer's worth of slack, which is what the converter may still be
    // holding when the last call returns.
    XCTAssertEqualWithAccuracy((double)produced, expected, framesPerBuffer);
}

/// The first sample written next comes that much earlier in the sound than the buffer it is written for.
- (void)testWhatTheConverterHoldsBackIsKnown {
    XCTAssertTrue(isnan(self.output.latency), @"no group is open");
    float (^silence)(AVAudioChannelCount, AVAudioFrameCount) = ^float(AVAudioChannelCount channel, AVAudioFrameCount frame) { return 0; };
    AVAudioFrameCount produced = 0;
    for (NSInteger index = 0; index < 20; index++) {
        produced += [self.output convertBuffer:[self floatBufferAtRate:48000 channels:2 frames:4800 filler:silence]].frameLength;
    }
    XCTAssertEqualWithAccuracy(self.output.heldBack, 2 - (double)produced / PA_SAMPLE_RATE, 0.00001);
    XCTAssertLessThan(fabs(self.output.heldBack), 0.02);

    produced = [self.output convertBuffer:[self floatBufferAtRate:44100 channels:2 frames:4410 filler:silence]].frameLength;
    XCTAssertEqualWithAccuracy(self.output.heldBack, 0.1 - (double)produced / PA_SAMPLE_RATE, 0.00001, @"another format starts anew");
}

- (void)testASingleCallAtTheRateAirPlayCarriesComesOutWhole {
    // No rate change, so there is nothing for the converter to hold back and a
    // buffer that comes out short is a buffer that lost samples.
    let buffer = [self floatBufferAtRate:PA_SAMPLE_RATE channels:2 frames:4096 filler:^float(AVAudioChannelCount channel, AVAudioFrameCount frame) {
        return sinf(2.0f * (float)M_PI * 440.0f * frame / (float)PA_SAMPLE_RATE) * 0.5f;
    }];

    XCTAssertEqual([self.output convertBuffer:buffer].frameLength, (AVAudioFrameCount)4096);
}

- (void)testAnEmptyBufferConvertsToNothingRatherThanToRubbish {
    let buffer = [self floatBufferAtRate:44100 channels:2 frames:0 filler:^float(AVAudioChannelCount channel, AVAudioFrameCount frame) {
        return 0.0f;
    }];

    XCTAssertEqual([self.output convertBuffer:buffer].frameLength, (AVAudioFrameCount)0);
}

// MARK: - The level that gets reported

- (void)testThePeakOfAFloatBufferIsTheLoudestSampleWhicheverChannelItIsIn {
    let buffer = [self floatBufferAtRate:44100 channels:2 frames:16 filler:^float(AVAudioChannelCount channel, AVAudioFrameCount frame) {
        if (channel == 1 && frame == 9) return -0.75f;

        return 0.1f;
    }];

    XCTAssertEqualWithAccuracy([LWAirPlayOutput peakOfBuffer:buffer], 0.75f, 0.0001f);
}

- (void)testThePeakOfAnInterleavedSixteenBitBufferIsAFractionOfFullScale {
    let buffer = [self floatBufferAtRate:44100 channels:2 frames:16 filler:^float(AVAudioChannelCount channel, AVAudioFrameCount frame) {
        return (frame == 3) ? 0.5f : 0.0f;
    }];

    // Measured after conversion, which is what the running application reports,
    // and the two ways of reading a buffer have to agree.
    XCTAssertEqualWithAccuracy([LWAirPlayOutput peakOfBuffer:[self.output convertBuffer:buffer]], 0.5f, 0.001f);
}

- (void)testThePeakOfNothingIsNought {
    XCTAssertEqual([LWAirPlayOutput peakOfBuffer:nil], 0.0f);
}

// MARK: - The volume a caller sets

/**
 What the speaker is attenuated by for a fraction handed to the session.

 The session's own mapping, read from `Session.setVolume` in AirplayKit: the
 fraction runs linearly over the decibels RAOP carries, and nought is muted rather
 than the quietest step. Repeated here because the test asks what the speaker
 hears, and the sender is the only thing that knows it.
 */
- (double)decibelsAtTheSpeakerForSessionVolume:(float)sessionVolume {
    return sessionVolume <= 0 ? -144.0 : sessionVolume * 30.0 - 30.0;
}

- (void)testOneVolumeMeansOneAttenuationWhicheverWayTheAudioGoes {
    // The local mixer takes the volume as an amplitude, so what the speaker is
    // attenuated by has to be what that amplitude is worth in decibels. Passed on
    // unchanged, 0.3 was 21 dB over AirPlay against 10.5 dB locally, and the level
    // moved whenever somebody switched destination.
    for (NSNumber *position in @[ @1.0f, @0.7f, @0.5f, @0.3f, @0.1f, @0.05f ]) {
        let volume = position.floatValue;
        let sessionVolume = [LWAirPlayOutput sessionVolumeForVolume:volume];

        XCTAssertEqualWithAccuracy([self decibelsAtTheSpeakerForSessionVolume:sessionVolume],
                                   20.0 * log10(volume),
                                   0.01,
                                   @"the volume %.2f does not carry its own attenuation", volume);
    }
}

- (void)testFullVolumeIsNotAttenuatedAtAll {
    XCTAssertEqualWithAccuracy([LWAirPlayOutput sessionVolumeForVolume:1.0f], 1.0f, 0.0001f);
}

- (void)testAVolumeOfNoughtAsksForSilence {
    XCTAssertEqual([LWAirPlayOutput sessionVolumeForVolume:0.0f], 0.0f);
}

- (void)testAnythingQuieterThanTheProtocolCarriesArrivesAsSilence {
    // -30 dB is the bottom of the session's range, which is a volume of about
    // 0.0316. Below that there is nothing to send but silence.
    XCTAssertEqual([LWAirPlayOutput sessionVolumeForVolume:0.02f], 0.0f);
    XCTAssertGreaterThan([LWAirPlayOutput sessionVolumeForVolume:0.04f], 0.0f);
}

- (void)testObservedSpeakerVolumeUsesTheSamePercentScaleAsThePlayerSlider {
    XCTAssertEqual([LWAirPlayOutput volumeForSessionVolume:0.0f], 0.0f);
    XCTAssertEqualWithAccuracy([LWAirPlayOutput volumeForSessionVolume:1.0f], 1.0f, 0.0001f);
    for (NSNumber *position in @[ @0.05f, @0.1f, @0.3f, @0.5f, @0.7f ]) {
        let amplitude = position.floatValue;
        let sessionLevel = [LWAirPlayOutput sessionVolumeForVolume:amplitude];
        XCTAssertEqualWithAccuracy([LWAirPlayOutput volumeForSessionVolume:sessionLevel],
                                   amplitude, 0.001f);
    }
}

- (void)testTheVolumeIsBroughtIntoRangeRatherThanPassedOn {
    self.output.volume = 2.5f;
    XCTAssertEqual(self.output.volume, 1.0f);

    self.output.volume = -1.0f;
    XCTAssertEqual(self.output.volume, 0.0f);

    self.output.volume = 0.3f;
    XCTAssertEqualWithAccuracy(self.output.volume, 0.3f, 0.0001f);
}

- (void)testAReceiverLostByTheGroupLeavesTheOtherReceiverSelected {
    let first = [[LWAirPlayReceiver alloc] initWithIdentifier:@"first" name:@"First"
                                                      host:@"first.invalid" port:7000 model:@"One" manufacturer:@"Sonos"];
    let second = [[LWAirPlayReceiver alloc] initWithIdentifier:@"second" name:@"Second"
                                                       host:@"second.invalid" port:7000 model:@"One" manufacturer:@"Sonos"];
    let output = [[LWAirPlayOutput alloc] initWithReceivers:@[first, second] senderName:@"Tests"];

    XCTAssertEqualObjects([output removeMissingReceiversFromIdentifiers:[NSSet setWithObject:@"second"]],
                          (@[@"first"]));
    XCTAssertEqualObjects(output.receivers, (@[second]));
}

- (void)testGroupOutputKeepsBothSelectedReceivers {
    let first = [[LWAirPlayReceiver alloc] initWithIdentifier:@"first" name:@"First"
                                                      host:@"first.invalid" port:7000 model:@"One" manufacturer:@"Sonos"];
    let second = [[LWAirPlayReceiver alloc] initWithIdentifier:@"second" name:@"Second"
                                                       host:@"second.invalid" port:7000 model:@"One" manufacturer:@"Sonos"];
    let output = [[LWAirPlayOutput alloc] initWithReceivers:@[first, second] senderName:@"Tests"];

    XCTAssertEqual(output.receivers.count, 2);
    XCTAssertEqualObjects(output.receivers[0].identifier, @"first");
    XCTAssertEqualObjects(output.receivers[1].identifier, @"second");
}

- (void)testObservedDeviceLevelUpdatesTheSpeakerAndGroupPercentages {
    let sessionLevel = [LWAirPlayOutput sessionVolumeForVolume:0.3f];
    __block NSDictionary<NSString *, NSNumber *> *reported = nil;
    self.output.volumeChangedHandler = ^(NSDictionary<NSString *, NSNumber *> *volumes, NSNumber *groupVolume) {
        reported = volumes;
    };

    [self.output publishObservedSessionVolumes:@{ @"test": @(sessionLevel) }
                                  groupVolume:@(sessionLevel)];

    XCTAssertEqualWithAccuracy(self.output.speakerVolumes[@"test"].floatValue, 0.3f, 0.001f);
    XCTAssertEqualWithAccuracy(self.output.groupVolume.floatValue, 0.3f, 0.001f);
    XCTAssertEqualObjects(reported, self.output.speakerVolumes);
}

/// The Mac app carries German for every reason it can show.
- (void)testSpeakerFailuresAreTranslated {
    let path = [[NSBundle bundleForClass:LWAirPlayReceiver.class] pathForResource:@"de" ofType:@"lproj"];
    let german = [NSBundle bundleWithPath:path];
    XCTAssertNotNil(german);
    for (NSString *key in @[@"Could not connect to %@.", @"%@ could not be disconnected.",
                            @"%@ refused the connection. It may need a password or accept only certain devices."]) {
        XCTAssertNotEqualObjects([german localizedStringForKey:key value:key table:@"AirPlay"], key);
    }

    let speaker = [[LWAirPlayReceiver alloc] initWithIdentifier:@"a" name:@"Studio" host:@"example.invalid" port:7000 model:@"" manufacturer:@""];
    for (NSString *message in @[speaker.refusalMessage, speaker.connectionFailureMessage, speaker.removalFailureMessage]) {
        XCTAssertTrue([message containsString:@"Studio"], @"%@", message);
    }
}

@end
