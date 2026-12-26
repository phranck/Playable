//
//  LWEpisodeTap.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <MediaToolbox/MediaToolbox.h>
#import "LWDelayLine.h"
#import "LWEpisodeTap.h"

/// AVPlayer decodes 0.3 seconds ahead at 44,100 samples per second, and 1.3 at 8,000. Anything beyond is no time.
static const NSTimeInterval kMostAhead = 2;

@implementation LWEpisodeTap {
    LWDelayLine *_line;
    __weak AVPlayerItem *_item;
    // Everything below belongs to the thread that brings the samples.
    AVAudioFormat *_format;
    NSUInteger _channels;
}

- (instancetype)initWithDelayLine:(LWDelayLine *)line {
    if (!(self = [super init])) return nil;
    _line = line;
    _queue = dispatch_queue_create("work.layered.playable.episode-samples", dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_USER_INTERACTIVE, 0));
    return self;
}

- (void)attachToItem:(AVPlayerItem *)item track:(AVAssetTrack *)track {
    _item = item;
    MTAudioProcessingTapCallbacks callbacks;
    memset(&callbacks, 0, sizeof callbacks);
    callbacks.version = kMTAudioProcessingTapCallbacksVersion_0;
    // Released in `TapFinalize`, so the tap outlives its item for as long as a callback can still come.
    callbacks.clientInfo = (void *)CFBridgingRetain(self);
    callbacks.init = TapInit;
    callbacks.finalize = TapFinalize;
    callbacks.prepare = TapPrepare;
    callbacks.process = TapProcess;
    MTAudioProcessingTapRef tap = NULL;
    if (MTAudioProcessingTapCreate(NULL, &callbacks, kMTAudioProcessingTapCreationFlag_PreEffects, &tap) != noErr || !tap) {
        CFRelease(callbacks.clientInfo);
        return;
    }
    AVMutableAudioMixInputParameters *parameters = [AVMutableAudioMixInputParameters audioMixInputParametersWithTrack:track];
    parameters.audioTapProcessor = tap;
    CFRelease(tap);
    AVMutableAudioMix *mix = [AVMutableAudioMix audioMix];
    mix.inputParameters = @[parameters];
    item.audioMix = mix;
}

// MARK: - On the thread of the sound

static void TapInit(MTAudioProcessingTapRef tap, void *clientInfo, void **storage) { *storage = clientInfo; }

static void TapFinalize(MTAudioProcessingTapRef tap) { CFRelease(MTAudioProcessingTapGetStorage(tap)); }

static void TapPrepare(MTAudioProcessingTapRef tap, CMItemCount most, const AudioStreamBasicDescription *description) {
    [(__bridge LWEpisodeTap *)MTAudioProcessingTapGetStorage(tap) prepare:description];
}

static void TapProcess(MTAudioProcessingTapRef tap, CMItemCount wanted, MTAudioProcessingTapFlags flags, AudioBufferList *buffers,
                       CMItemCount *delivered, MTAudioProcessingTapFlags *flagsOut) {
    CMTimeRange range = kCMTimeRangeInvalid;
    if (MTAudioProcessingTapGetSourceAudio(tap, wanted, buffers, flagsOut, &range, delivered) != noErr) {
        *delivered = 0;
        return;
    }
    @autoreleasepool {
        [(__bridge LWEpisodeTap *)MTAudioProcessingTapGetStorage(tap) take:buffers frames:(NSUInteger)*delivered time:CMTimeGetSeconds(range.start)];
    }
}

- (void)prepare:(const AudioStreamBasicDescription *)description {
    BOOL isUsable = description->mFormatID == kAudioFormatLinearPCM && description->mFormatFlags & kAudioFormatFlagIsFloat &&
        description->mFormatFlags & kAudioFormatFlagIsNonInterleaved && description->mBitsPerChannel == 32;
    _channels = isUsable ? description->mChannelsPerFrame : 0;
    // More than two channels need a layout, which a podcast does not have.
    _format = _channels == 1 || _channels == 2 ? [[AVAudioFormat alloc] initStandardFormatWithSampleRate:description->mSampleRate channels:(AVAudioChannelCount)_channels] : nil;
    if (_format) [_line prepareForRate:description->mSampleRate channels:_channels];
}

- (void)take:(AudioBufferList *)buffers frames:(NSUInteger)frames time:(NSTimeInterval)time {
    if (!_format || !frames || buffers->mNumberBuffers < _channels) return;
    CMTimebaseRef timebase = _item.timebase;
    NSTimeInterval ahead = timebase ? time - CMTimeGetSeconds(CMTimebaseGetTime(timebase)) : 0;
    BOOL isRunning = timebase && CMTimebaseGetRate(timebase) > 0;
    BOOL isCertain = isRunning && ahead >= 0 && ahead <= kMostAhead;
    ahead = isfinite(ahead) ? MIN(MAX(ahead, 0), kMostAhead) : 0;

    if (self.isWatched) [self handOver:buffers frames:frames heard:NSProcessInfo.processInfo.systemUptime + ahead isCertain:isCertain];
    if (!_line) return;
    float *samples[2];
    for (NSUInteger channel = 0; channel < _channels; channel++) samples[channel] = buffers->mBuffers[channel].mData;
    [_line process:samples frames:frames];
}

- (void)handOver:(const AudioBufferList *)buffers frames:(NSUInteger)frames heard:(NSTimeInterval)heard isCertain:(BOOL)isCertain {
    void (^handler)(AVAudioPCMBuffer *, NSTimeInterval, BOOL) = self.handler;
    AVAudioPCMBuffer *copy = handler ? [[AVAudioPCMBuffer alloc] initWithPCMFormat:_format frameCapacity:(AVAudioFrameCount)frames] : nil;
    if (!copy) return;
    copy.frameLength = (AVAudioFrameCount)frames;
    for (NSUInteger channel = 0; channel < _channels; channel++) memcpy(copy.floatChannelData[channel], buffers->mBuffers[channel].mData, frames * sizeof(float));
    dispatch_async(_queue, ^{ handler(copy, heard, isCertain); });
}

@end
