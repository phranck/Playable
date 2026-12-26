//
//  Created by Frank Gregor on 21.09.26.
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWAirPlayOutput.h"
#import "LWAirPlayReceiver.h"
#import "Macros.h"
#import "EXTScope.h"

#import "AirplayKit.h"

NSErrorDomain const LWAirPlayOutputErrorDomain = @"work.layered.playable.AirPlayOutput";

// What AirPlay carries. Nothing else goes over the wire, so whatever the stream turned out to be is
// converted to this first.
static const double kAirPlaySampleRate = PA_SAMPLE_RATE;
static const AVAudioChannelCount kAirPlayChannelCount = PA_CHANNELS;

// The quietest attenuation the session carries. Its fraction runs linearly from this to nothing at
// all, and nought means muted rather than one step quieter, so there is nothing below this but
// silence.
static const float kAirPlayQuietestDecibels = -30.0f;

@interface LWAirPlayOutput ()
@property (nonatomic, readwrite) NSArray<LWAirPlayReceiver *> *receivers;
@property (nonatomic, copy) NSString *senderName;

@property (nonatomic, assign) PAGroup *group;

// Built from the first buffer that arrives, because the stream's format is not known before then.
@property (nonatomic, strong, nullable) AVAudioConverter *converter;
@property (nonatomic, strong) AVAudioFormat *airPlayFormat;
/// What the converter took and has not handed out yet, in seconds. Belongs to the thread that writes.
@property (nonatomic, assign) NSTimeInterval heldBack;

// Opening blocks for as long as the pairing takes, and closing waits for the sender's thread, so
// both happen here rather than on whichever thread asked.
@property (nonatomic, strong) dispatch_queue_t sessionQueue;
@property (nonatomic, strong, nullable) dispatch_source_t membershipTimer;

// The group is opened and closed on one queue and written from the audio thread, so the pointer
// itself needs guarding even though what it points at does not.
@property (nonatomic, strong) NSLock *sessionLock;
@property (nonatomic, assign) BOOL closed;
@property (nonatomic, assign) BOOL volumeUpdateQueued;
@property (nonatomic, readwrite) NSDictionary<NSString *, NSNumber *> *speakerVolumes;
@property (nonatomic, readwrite, nullable) NSNumber *groupVolume;

// What the last stretch of writing looked like, summed up rather than said per buffer, because there
// are dozens of those a second and a line each would bury everything else.
@property (nonatomic, assign) NSUInteger framesTaken;
@property (nonatomic, assign) NSUInteger framesRefused;
@property (nonatomic, assign) float peakSinceReport;
@property (nonatomic, assign) NSTimeInterval lastReportedAt;

@end

@implementation LWAirPlayOutput

@synthesize volume = _volume;
@synthesize muted = _muted;

- (instancetype)initWithReceiver:(LWAirPlayReceiver *)receiver senderName:(NSString *)senderName {
    return [self initWithReceivers:@[receiver] senderName:senderName];
}

- (instancetype)initWithReceivers:(NSArray<LWAirPlayReceiver *> *)receivers senderName:(NSString *)senderName {
    self = [super init];
    if (!self) return nil;

    NSParameterAssert(receivers.count > 0);
    _receivers = [receivers copy];
    _senderName = [senderName copy];
    _volume = 1.0f;
    _speakerVolumes = @{};
    _sessionQueue = dispatch_queue_create("work.layered.playable.airplay", DISPATCH_QUEUE_SERIAL);
    _sessionLock = NSLock.new;
    _airPlayFormat = [[AVAudioFormat alloc] initWithCommonFormat:AVAudioPCMFormatInt16
                                                      sampleRate:kAirPlaySampleRate
                                                        channels:kAirPlayChannelCount
                                                     interleaved:YES];

    return self;
}

- (void)dealloc {
    // The ordinary close runs on the control queue. Deallocation cannot queue a block retaining
    // an object whose deallocation has already begun.
    if (_membershipTimer) dispatch_source_cancel(_membershipTimer);
    pa_group_close(_group);
}

// MARK: - Custom Accessors

- (BOOL)isRunning {
    [self.sessionLock lock];
    let running = !self.closed && pa_group_is_running(self.group);
    [self.sessionLock unlock];

    return running;
}

- (float)volume {
    [self.sessionLock lock];
    let level = _volume;
    [self.sessionLock unlock];
    return level;
}

- (void)setVolume:(float)volume {
    [self.sessionLock lock];
    _volume = MIN(MAX(volume, 0.0f), 1.0f);
    let schedule = !self.volumeUpdateQueued;
    self.volumeUpdateQueued = YES;
    [self.sessionLock unlock];

    if (!schedule) return;
    dispatch_async(self.sessionQueue, ^{
        [self.sessionLock lock];
        let group = self.closed ? NULL : self.group;
        let level = [LWAirPlayOutput sessionVolumeForVolume:self->_volume];
        self.volumeUpdateQueued = NO;
        [self.sessionLock unlock];
        if (group) {
            let result = pa_group_set_volume_all(group, level);
            if (result != PAResultOK) LWLogError(@"AirPlay group volume: %@", @(pa_result_description(result)));
            [self refreshVolumesFromGroup:group];
        }
    });
}

- (BOOL)isMuted {
    [self.sessionLock lock];
    let muted = _muted;
    [self.sessionLock unlock];
    return muted;
}

- (void)setMuted:(BOOL)muted {
    [self.sessionLock lock];
    let changes = _muted != muted;
    _muted = muted;
    if (changes && self.group) [self tellGroup:self.group muted:muted];
    [self.sessionLock unlock];
}

/// Mutes a group or lets it be heard. Everybody holds `sessionLock`. It waits for no speaker.
- (void)tellGroup:(PAGroup *)group muted:(BOOL)muted {
    let result = pa_group_set_muted(group, muted);
    // A group that has ended is silent anyway.
    if (result != PAResultOK && result != PAResultSessionEnded) LWLogError(@"AirPlay group mute: %@", @(pa_result_description(result)));
}

- (void)setVolume:(float)volume forReceiverIdentifier:(NSString *)identifier
 completionHandler:(void (^)(NSError *_Nullable))handler {
    let level = [LWAirPlayOutput sessionVolumeForVolume:MIN(MAX(volume, 0.0f), 1.0f)];
    dispatch_async(self.sessionQueue, ^{
        [self.sessionLock lock];
        let group = self.closed ? NULL : self.group;
        [self.sessionLock unlock];
        let result = !group ? PAResultSessionEnded
                   : identifier ? pa_group_set_volume(group, identifier.UTF8String, level)
                                : pa_group_set_average_volume(group, level);
        if (group) [self refreshVolumesFromGroup:group];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (handler) handler(result == PAResultOK ? nil : [LWAirPlayOutput errorForResult:result]);
        });
    });
}

/**
 What the group is handed for a volume, so one slider position means one attenuation everywhere.

 The local mixer takes the volume as an amplitude, where 0.3 is an attenuation of 10.5 dB. The
 group takes a fraction of its own range, which runs linearly in decibels from -30 to 0, so the
 same 0.3 passed on unchanged would be 21 dB and the level would jump whenever the destination
 changed. Reading the volume as an amplitude and handing over the fraction that carries those same
 decibels settles it. The two destinations are still not equally loud, because the speakers differ.

 @param volume The volume, from 0 for silence to 1 for full, already in range.
 @return The fraction `pa_group_set_volume_all` takes. Nought is silence, which the group sends as
         muted, and so is anything quieter than -30 dB, which the protocol has no room for.
 */
+ (float)sessionVolumeForVolume:(float)volume {
    if (volume <= 0.0f) return 0.0f;

    let decibels = 20.0f * log10f(MIN(volume, 1.0f));
    if (decibels <= kAirPlayQuietestDecibels) return 0.0f;

    return (decibels - kAirPlayQuietestDecibels) / fabsf(kAirPlayQuietestDecibels);
}

+ (float)volumeForSessionVolume:(float)sessionVolume {
    if (sessionVolume <= 0.0f) return 0.0f;
    let decibels = MIN(sessionVolume, 1.0f) * fabsf(kAirPlayQuietestDecibels)
                   + kAirPlayQuietestDecibels;
    return powf(10.0f, decibels / 20.0f);
}

// MARK: - The group

- (void)openWithCompletionHandler:(void (^)(NSError *_Nullable))handler {
    dispatch_async(self.sessionQueue, ^{
        [self.sessionLock lock];
        let cancelled = self.closed;
        [self.sessionLock unlock];
        if (cancelled) {
            dispatch_async(dispatch_get_main_queue(), ^{
                handler([LWAirPlayOutput errorForResult:PAResultSessionEnded]);
            });
            return;
        }

        let receivers = self.receivers;
        let count = receivers.count;
        const char *identifiers[count];
        const char *hosts[count];
        uint16_t ports[count];
        for (NSUInteger index = 0; index < count; index++) {
            let receiver = receivers[index];
            identifiers[index] = receiver.identifier.UTF8String;
            hosts[index] = receiver.host.UTF8String;
            ports[index] = receiver.port;
        }
        PAResult result = PAResultOK;
        PAGroup *group = self.volumeMemory
            ? pa_group_open_with_volume_memory(identifiers, hosts, ports, count,
                                               self.senderName.UTF8String, self.volumeMemory, &result)
            : pa_group_open(identifiers, hosts, ports, count, self.senderName.UTF8String, &result);

        if (group && ![self adoptGroup:group]) {
            pa_group_close(group);
            group = NULL;
            result = PAResultSessionEnded;
        }
        if (group) {
            [self startMembershipTimer];
            [self refreshVolumesFromGroup:group];
        }

        let error = group ? nil : [LWAirPlayOutput errorForResult:result];

        dispatch_async(dispatch_get_main_queue(), ^{
            handler(error);
        });
    });
}

/**
 Takes a group that was just opened. A new group can be heard, so it is muted before anybody can write to it.

 @param group The open group.
 @return `NO` if the output was closed meanwhile. The group then stays with the caller.
 */
- (BOOL)adoptGroup:(PAGroup *)group {
    [self.sessionLock lock];
    let isWanted = !self.closed;
    if (isWanted) {
        self.group = group;
        if (_muted) [self tellGroup:group muted:YES];
    }
    [self.sessionLock unlock];
    return isWanted;
}

- (void)addReceiver:(LWAirPlayReceiver *)receiver completionHandler:(void (^)(NSError *_Nullable))handler {
    dispatch_async(self.sessionQueue, ^{
        [self.sessionLock lock];
        let group = self.closed ? NULL : self.group;
        [self.sessionLock unlock];
        PAResult result = group ? pa_group_add(group, receiver.identifier.UTF8String,
                                                receiver.host.UTF8String, receiver.port) : PAResultSessionEnded;
        if (group && result != PAResultOK) {
            char reason[512];
            pa_group_failure(group, reason, sizeof(reason));
            LWLogError(@"AirPlay group join: %@ (%@)", @(pa_result_description(result)), @(reason) ?: @"");
        }
        if (result == PAResultOK) self.receivers = [self.receivers arrayByAddingObject:receiver];
        if (result == PAResultOK) [self refreshVolumesFromGroup:group];
        dispatch_async(dispatch_get_main_queue(), ^{
            handler(result == PAResultOK ? nil : [LWAirPlayOutput errorForResult:result]);
        });
    });
}

- (void)removeReceiver:(LWAirPlayReceiver *)receiver completionHandler:(void (^)(NSError *_Nullable))handler {
    dispatch_async(self.sessionQueue, ^{
        [self.sessionLock lock];
        let group = self.closed ? NULL : self.group;
        [self.sessionLock unlock];
        let result = group ? pa_group_remove(group, receiver.identifier.UTF8String) : PAResultSessionEnded;
        if (result == PAResultOK) {
            self.receivers = [self.receivers filteredArrayUsingPredicate:
                [NSPredicate predicateWithBlock:^BOOL(LWAirPlayReceiver *member, NSDictionary *bindings) {
                    return ![member.identifier isEqualToString:receiver.identifier];
                }]];
            [self refreshVolumesFromGroup:group];
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            handler(result == PAResultOK ? nil : [LWAirPlayOutput errorForResult:result]);
        });
    });
}

- (void)close {
    [self.sessionLock lock];
    if (self.closed) { [self.sessionLock unlock]; return; }
    self.closed = YES;
    [self.sessionLock unlock];

    dispatch_async(self.sessionQueue, ^{
        if (self.membershipTimer) {
            dispatch_source_cancel(self.membershipTimer);
            self.membershipTimer = nil;
        }
        [self.sessionLock lock];
        let group = self.group;
        self.group = NULL;
        [self.sessionLock unlock];
        pa_group_close(group);
    });
}

- (void)startMembershipTimer {
    let timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, self.sessionQueue);
    self.membershipTimer = timer;
    dispatch_source_set_timer(timer, dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC),
                              NSEC_PER_SEC, NSEC_PER_SEC / 10);
    @weakify(self);
    dispatch_source_set_event_handler(timer, ^{
        @strongify(self);
        if (!self) return;
        [self.sessionLock lock];
        let group = self.closed ? NULL : self.group;
        [self.sessionLock unlock];
        if (!group) return;
        if (!pa_group_is_running(group)) {
            dispatch_source_cancel(self.membershipTimer);
            self.membershipTimer = nil;
            [self reportEnded];
            return;
        }

        let count = pa_group_member_count(group);
        if (count == 0) return;
        let present = NSMutableSet.new;
        for (size_t index = 0; index < count; index++) {
            char identifier[PA_MAX_ID];
            let length = pa_group_member_id(group, index, identifier, sizeof(identifier));
            if (length == 0 || length >= sizeof(identifier)) return;
            [present addObject:@(identifier)];
        }
        if (present.count != count || pa_group_member_count(group) != count) return;
        for (NSString *identifier in [self removeMissingReceiversFromIdentifiers:present]) {
            dispatch_async(dispatch_get_main_queue(), ^{
                if (self.receiverLostHandler) self.receiverLostHandler(identifier);
            });
        }
        [self refreshVolumesFromGroup:group];
    });
    dispatch_resume(timer);
}

- (void)refreshVolumesFromGroup:(PAGroup *)group {
    NSMutableDictionary<NSString *, NSNumber *> *volumes = NSMutableDictionary.new;
    for (LWAirPlayReceiver *receiver in self.receivers) {
        float level = 0.0f;
        if (pa_group_get_volume(group, receiver.identifier.UTF8String, &level)) {
            volumes[receiver.identifier] = @(level);
        }
    }
    float mean = 0.0f;
    let average = pa_group_get_average_volume(group, &mean) ? @(mean) : nil;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self.isRunning) [self publishObservedSessionVolumes:volumes groupVolume:average];
    });
}

- (void)publishObservedSessionVolumes:(NSDictionary<NSString *, NSNumber *> *)volumes
                         groupVolume:(NSNumber *)groupVolume {
    NSMutableDictionary<NSString *, NSNumber *> *display = NSMutableDictionary.new;
    for (NSString *identifier in volumes) {
        display[identifier] = @([LWAirPlayOutput volumeForSessionVolume:volumes[identifier].floatValue]);
    }
    let average = groupVolume ? @([LWAirPlayOutput volumeForSessionVolume:groupVolume.floatValue]) : nil;
    /// A member without a readable level removes the average but leaves the other levels equal.
    /// `isEqualToNumber:` raises an exception for `nil`, `isEqual:` does not.
    if ([self.speakerVolumes isEqualToDictionary:display] &&
        (self.groupVolume == average || [self.groupVolume isEqual:average])) return;
    self.speakerVolumes = display;
    self.groupVolume = average;
    if (self.volumeChangedHandler) self.volumeChangedHandler(self.speakerVolumes, self.groupVolume);
}

- (NSArray<NSString *> *)removeMissingReceiversFromIdentifiers:(NSSet<NSString *> *)identifiers {
    NSMutableArray<NSString *> *missing = NSMutableArray.new;
    NSMutableArray<LWAirPlayReceiver *> *remaining = NSMutableArray.new;
    for (LWAirPlayReceiver *receiver in self.receivers) {
        if ([identifiers containsObject:receiver.identifier]) [remaining addObject:receiver];
        else [missing addObject:receiver.identifier];
    }
    self.receivers = remaining;
    return missing;
}

// MARK: - The audio

- (void)writeBuffer:(AVAudioPCMBuffer *)buffer {
    if (buffer.frameLength == 0) return;

    let converted = [self convertBuffer:buffer];
    if (!converted || converted.frameLength == 0) {
        [self noteWriteOfFrames:0 taken:NO peak:0.0f];
        return;
    }

    let frames = converted.int16ChannelData;
    if (!frames) {
        [self noteWriteOfFrames:0 taken:NO peak:0.0f];
        return;
    }

    // Interleaved, so every sample sits in the first channel's block.
    [self.sessionLock lock];
    let group = self.closed ? NULL : self.group;
    let taken = group ? pa_group_write(group, frames[0], converted.frameLength) : NO;
    let running = group ? pa_group_is_running(group) : NO;
    [self.sessionLock unlock];

    [self noteWriteOfFrames:converted.frameLength
                      taken:taken
                       peak:[LWAirPlayOutput peakOfBuffer:converted]];

    if (group && !taken && !running) {
        [self reportEnded];
    }
}

- (NSTimeInterval)latency {
    double seconds = 0;
    [self.sessionLock lock];
    let isKnown = !self.closed && self.group && pa_group_get_latency(self.group, &seconds);
    [self.sessionLock unlock];
    return isKnown ? seconds + self.heldBack : NAN;
}

- (NSUInteger)discardHeldAudio {
    [self.sessionLock lock];
    let group = self.closed ? NULL : self.group;
    let frames = pa_group_discard_held_audio(group);
    [self.sessionLock unlock];

    // The converter is left alone. It keeps what it has not emitted yet between calls, which after a
    // change of podcast is about seven milliseconds belonging to the one that stopped, and clearing
    // it from here would mean writing a pointer the audio thread reads. It replaces itself anyway as
    // soon as the new stream arrives in a different format.
    LWLogInfo(@"AirPlay group: dropped %.2f s not yet sent to the speakers",
              (double)frames / kAirPlaySampleRate);

    return frames;
}

- (nullable AVAudioPCMBuffer *)convertBuffer:(AVAudioPCMBuffer *)buffer {
    if (!self.converter || ![self.converter.inputFormat isEqual:buffer.format]) {
        self.converter = [[AVAudioConverter alloc] initFromFormat:buffer.format toFormat:self.airPlayFormat];
        self.heldBack = 0;
        if (!self.converter) return nil;
    }

    // Room for the rate change, plus a frame so a ratio that does not divide evenly still fits.
    let ratio = self.airPlayFormat.sampleRate / buffer.format.sampleRate;
    let capacity = (AVAudioFrameCount)(buffer.frameLength * ratio) + 1;
    let converted = [[AVAudioPCMBuffer alloc] initWithPCMFormat:self.airPlayFormat frameCapacity:capacity];
    if (!converted) return nil;

    __block BOOL handedOver = NO;
    NSError *error = nil;
    let outcome = [self.converter convertToBuffer:converted error:&error withInputFromBlock:^AVAudioBuffer *(AVAudioPacketCount count, AVAudioConverterInputStatus *status) {
        if (handedOver) {
            *status = AVAudioConverterInputStatus_NoDataNow;
            return nil;
        }

        handedOver = YES;
        *status = AVAudioConverterInputStatus_HaveData;

        return buffer;
    }];

    if (outcome == AVAudioConverterOutputStatus_Error) return nil;
    self.heldBack += buffer.frameLength / buffer.format.sampleRate - converted.frameLength / self.airPlayFormat.sampleRate;
    return converted;
}

// MARK: - Private

/**
 Counts one write, and says every few seconds what the stretch since the last line looked like.

 A speaker plays what it has been sent and reports PLAYING either way, so what a single line cannot
 answer is whether the audio kept arriving. Seconds of frames against seconds of wall clock says
 that: a sender fed in real time takes about as many seconds of audio as pass.

 @param frameCount How many frames the write offered, or zero where the conversion produced none.
 @param taken      Whether the sender took them.
 @param peak       The loudest sample in them, as a fraction of full scale.
 */
- (void)noteWriteOfFrames:(AVAudioFrameCount)frameCount taken:(BOOL)taken peak:(float)peak {
    // Often enough to see a stream dry up, seldom enough to stay readable.
    static const NSTimeInterval kReportInterval = 5.0;

    if (taken) {
        self.framesTaken += frameCount;
    }
    else {
        self.framesRefused += frameCount;
    }

    self.peakSinceReport = MAX(self.peakSinceReport, peak);

    let now = NSDate.timeIntervalSinceReferenceDate;
    if (self.lastReportedAt == 0.0) {
        self.lastReportedAt = now;
        return;
    }

    let elapsed = now - self.lastReportedAt;
    if (elapsed < kReportInterval) return;

    let secondsTaken = (double)self.framesTaken / kAirPlaySampleRate;
    let secondsRefused = (double)self.framesRefused / kAirPlaySampleRate;
    let loudest = self.peakSinceReport;
    self.framesTaken = 0;
    self.framesRefused = 0;
    self.peakSinceReport = 0.0f;
    self.lastReportedAt = now;

    // Keep diagnostics away from the audio callback, where conversion and copying have deadlines.
    @weakify(self);
    dispatch_async(self.sessionQueue, ^{
        @strongify(self);
        if (!self) return;

        NSArray<NSString *> *names = [self.receivers valueForKey:@"name"];
        LWLogInfo(@"AirPlay group '%@': %.1f s taken, %.1f s refused, over %.1f s, "
                   "peak %.4f, %.2f s buffered",
                  names, secondsTaken, secondsRefused, elapsed, loudest,
                  (double)pa_group_held_frames(self.group) / kAirPlaySampleRate);
    });
}

/// The loudest sample in a buffer, as a fraction of full scale, whatever format it is carried in.
+ (float)peakOfBuffer:(nullable AVAudioPCMBuffer *)buffer {
    if (!buffer || buffer.frameLength == 0) return 0.0f;

    let channels = buffer.format.channelCount;
    let frames = buffer.frameLength;
    let blocks = (buffer.format.isInterleaved ? 1 : channels);
    let samplesPerBlock = (buffer.format.isInterleaved ? frames * channels : frames);

    float peak = 0.0f;

    if (buffer.floatChannelData) {
        for (AVAudioChannelCount block = 0; block < blocks; block++) {
            let samples = buffer.floatChannelData[block];
            for (AVAudioFrameCount index = 0; index < samplesPerBlock; index++) {
                peak = MAX(peak, fabsf(samples[index]));
            }
        }
    }
    else if (buffer.int16ChannelData) {
        for (AVAudioChannelCount block = 0; block < blocks; block++) {
            let samples = buffer.int16ChannelData[block];
            for (AVAudioFrameCount index = 0; index < samplesPerBlock; index++) {
                peak = MAX(peak, fabsf((float)samples[index]) / (float)INT16_MAX);
            }
        }
    }

    return peak;
}

- (void)reportEnded {
    @weakify(self);
    dispatch_async(dispatch_get_main_queue(), ^{
        @strongify(self);
        if (!self.endedHandler) return;

        self.endedHandler();
    });
}

+ (NSError *)errorForResult:(PAResult)result {
    LWAirPlayOutputError code;
    switch (result) {
        case PAResultUnreachable:    code = LWAirPlayOutputErrorUnreachable;    break;
        case PAResultPairingRefused: code = LWAirPlayOutputErrorPairingRefused; break;
        case PAResultSessionEnded:   code = LWAirPlayOutputErrorSessionEnded;   break;
        default:                     code = LWAirPlayOutputErrorSenderFailed;   break;
    }

    // The library's own sentence is written for a log. What a person reads comes from whoever shows
    // the failure, which knows the name of the speaker and this does not.
    let reason = @(pa_result_description(result));

    return [NSError errorWithDomain:LWAirPlayOutputErrorDomain
                               code:code
                           userInfo:@{ NSDebugDescriptionErrorKey: reason }];
}

@end
