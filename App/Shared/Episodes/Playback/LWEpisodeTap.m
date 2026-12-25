//
//  LWEpisodeTap.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <MediaToolbox/MediaToolbox.h>
#import "LWEpisodeTap.h"

/// AVPlayer decodes less than half a second ahead. Anything else is no time.
static const NSTimeInterval kMostAhead = 1;

@implementation LWEpisodeTap {
    NSTimeInterval _longestDelay;
    __weak AVPlayerItem *_item;
    // Everything below belongs to the thread that brings the samples.
    AVAudioFormat *_format;
    /// The last samples of each channel, one after the other, as a ring.
    float *_ring;
    NSUInteger _ringFrames, _ringPosition, _channels;
    /// The time from handing over the first sample until it was heard, or -1 as long as nothing is heard.
    NSTimeInterval _firstAhead;
    NSTimeInterval _firstHandedOver, _firstTime;
}

- (instancetype)initWithLongestDelay:(NSTimeInterval)longestDelay {
    if (!(self = [super init])) return nil;
    _longestDelay = longestDelay;
    _queue = dispatch_queue_create("work.layered.playable.episode-samples", dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_USER_INTERACTIVE, 0));
    return self;
}

- (void)dealloc { free(_ring); }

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
        [(__bridge LWEpisodeTap *)MTAudioProcessingTapGetStorage(tap) take:buffers frames:(NSUInteger)*delivered time:CMTimeGetSeconds(range.start)
                                                                   isStart:(*flagsOut & kMTAudioProcessingTapFlag_StartOfStream) != 0];
    }
}

- (void)prepare:(const AudioStreamBasicDescription *)description {
    BOOL isUsable = description->mFormatID == kAudioFormatLinearPCM && description->mFormatFlags & kAudioFormatFlagIsFloat &&
        description->mFormatFlags & kAudioFormatFlagIsNonInterleaved && description->mBitsPerChannel == 32;
    _channels = isUsable ? description->mChannelsPerFrame : 0;
    // More than two channels need a layout, which a podcast does not have.
    _format = _channels == 1 || _channels == 2 ? [[AVAudioFormat alloc] initStandardFormatWithSampleRate:description->mSampleRate channels:(AVAudioChannelCount)_channels] : nil;
    free(_ring);
    _ring = NULL;
    _ringFrames = _format ? (NSUInteger)ceil(_longestDelay * description->mSampleRate) : 0;
    if (_ringFrames) _ring = calloc(_ringFrames * _channels, sizeof(float));
    _ringPosition = 0;
    _firstAhead = -1;
    _firstHandedOver = 0;
}

- (void)take:(AudioBufferList *)buffers frames:(NSUInteger)frames time:(NSTimeInterval)time isStart:(BOOL)isStart {
    if (!_format || !frames || buffers->mNumberBuffers < _channels) return;
    if (isStart) _firstHandedOver = 0;

    CMTimebaseRef timebase = _item.timebase;
    NSTimeInterval ahead = timebase ? time - CMTimeGetSeconds(CMTimebaseGetTime(timebase)) : 0;
    BOOL isRunning = timebase && CMTimebaseGetRate(timebase) > 0;
    ahead = isfinite(ahead) ? MIN(MAX(ahead, 0), kMostAhead) : 0;
    [self noteTime:time ahead:ahead isRunning:isRunning];

    if (self.isWatched) [self handOver:buffers frames:frames ahead:ahead];
    if (_ring) [self hold:buffers frames:frames];
}

/// Speakers count from the first sample they receive. It was handed over before the player had begun.
- (void)noteTime:(NSTimeInterval)time ahead:(NSTimeInterval)ahead isRunning:(BOOL)isRunning {
    NSTimeInterval now = NSProcessInfo.processInfo.systemUptime;
    if (!_firstHandedOver) {
        _firstHandedOver = now;
        _firstTime = time;
        _firstAhead = -1;
    }
    if (_firstAhead >= 0 || !isRunning) return;
    NSTimeInterval firstHeard = now + ahead - (time - _firstTime);
    _firstAhead = MIN(MAX(firstHeard - _firstHandedOver, 0), kMostAhead);
}

- (void)handOver:(const AudioBufferList *)buffers frames:(NSUInteger)frames ahead:(NSTimeInterval)ahead {
    void (^handler)(AVAudioPCMBuffer *, NSTimeInterval) = self.handler;
    AVAudioPCMBuffer *copy = handler ? [[AVAudioPCMBuffer alloc] initWithPCMFormat:_format frameCapacity:(AVAudioFrameCount)frames] : nil;
    if (!copy) return;
    copy.frameLength = (AVAudioFrameCount)frames;
    for (NSUInteger channel = 0; channel < _channels; channel++) memcpy(copy.floatChannelData[channel], buffers->mBuffers[channel].mData, frames * sizeof(float));
    dispatch_async(_queue, ^{ handler(copy, ahead); });
}

/// Replaces the samples by those of a moment ago.
- (void)hold:(AudioBufferList *)buffers frames:(NSUInteger)frames {
    NSTimeInterval delay = self.delay;
    if (delay > 0) delay = MAX(delay - MAX(_firstAhead, 0), 0);
    NSUInteger late = MIN((NSUInteger)(delay * _format.sampleRate), _ringFrames - 1);
    for (NSUInteger channel = 0; channel < _channels; channel++) {
        float *samples = buffers->mBuffers[channel].mData, *ring = _ring + channel * _ringFrames;
        NSUInteger write = _ringPosition, read = (write + _ringFrames - late) % _ringFrames;
        for (NSUInteger frame = 0; frame < frames; frame++) {
            ring[write] = samples[frame];
            samples[frame] = ring[read];
            if (++write == _ringFrames) write = 0;
            if (++read == _ringFrames) read = 0;
        }
    }
    _ringPosition = (_ringPosition + frames) % _ringFrames;
}

@end
