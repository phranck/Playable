//
//  LWDelayUnit.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWDelayLine.h"
#import "LWDelayUnit.h"

/// More channels than any broadcast has.
enum { kMostChannels = 8 };

@implementation LWDelayUnit {
    LWDelayLine *_line;
    AUAudioUnitBusArray *_inputs, *_outputs;
    /// Used where the engine brings no memory of its own.
    AVAudioPCMBuffer *_buffer;
}

+ (AVAudioUnit *)nodeWithLine:(LWDelayLine *)line {
    static const AudioComponentDescription description = {
        .componentType = kAudioUnitType_Effect, .componentSubType = 'wait', .componentManufacturer = 'LWpl',
        .componentFlags = kAudioComponentFlag_SandboxSafe
    };
    static dispatch_once_t once;
    dispatch_once(&once, ^{ [AUAudioUnit registerSubclass:self asComponentDescription:description name:@"LAYERED: Wait for speakers" version:1]; });
    AVAudioUnitEffect *node = [[AVAudioUnitEffect alloc] initWithAudioComponentDescription:description];
    ((LWDelayUnit *)node.AUAudioUnit)->_line = line;
    return node;
}

- (instancetype)initWithComponentDescription:(AudioComponentDescription)description options:(AudioComponentInstantiationOptions)options
                                       error:(NSError **)error {
    if (!(self = [super initWithComponentDescription:description options:options error:error])) return nil;
    AVAudioFormat *format = [[AVAudioFormat alloc] initStandardFormatWithSampleRate:44100 channels:2];
    AUAudioUnitBus *input = [[AUAudioUnitBus alloc] initWithFormat:format error:error];
    AUAudioUnitBus *output = [[AUAudioUnitBus alloc] initWithFormat:format error:error];
    if (!input || !output) return nil;
    input.maximumChannelCount = output.maximumChannelCount = kMostChannels;
    _inputs = [[AUAudioUnitBusArray alloc] initWithAudioUnit:self busType:AUAudioUnitBusTypeInput busses:@[input]];
    _outputs = [[AUAudioUnitBusArray alloc] initWithAudioUnit:self busType:AUAudioUnitBusTypeOutput busses:@[output]];
    return self;
}

- (AUAudioUnitBusArray *)inputBusses { return _inputs; }
- (AUAudioUnitBusArray *)outputBusses { return _outputs; }

- (BOOL)allocateRenderResourcesAndReturnError:(NSError **)error {
    if (![super allocateRenderResourcesAndReturnError:error]) return NO;
    AVAudioFormat *format = _outputs[0].format;
    _buffer = [[AVAudioPCMBuffer alloc] initWithPCMFormat:format frameCapacity:self.maximumFramesToRender];
    [_line prepareForRate:format.sampleRate channels:format.channelCount];
    return YES;
}

- (AUInternalRenderBlock)internalRenderBlock {
    // The engine calls this only while the unit exists, and the thread of the sound must not count references.
    __unsafe_unretained LWDelayUnit *unit = self;
    return ^AUAudioUnitStatus(AudioUnitRenderActionFlags *flags, const AudioTimeStamp *time, AUAudioFrameCount frames, NSInteger bus,
                              AudioBufferList *output, const AURenderEvent *events, AURenderPullInputBlock pull) {
        if (!pull) return kAudioUnitErr_NoConnection;
        const AudioBufferList *own = unit->_buffer.audioBufferList;
        if (output->mNumberBuffers > own->mNumberBuffers || output->mNumberBuffers > kMostChannels) return kAudioUnitErr_FormatNotSupported;
        for (UInt32 i = 0; i < output->mNumberBuffers; i++) {
            if (output->mBuffers[i].mData) continue;
            output->mBuffers[i].mData = own->mBuffers[i].mData;
            output->mBuffers[i].mDataByteSize = frames * (UInt32)sizeof(float);
        }
        AudioUnitRenderActionFlags pullFlags = 0;
        AUAudioUnitStatus status = pull(&pullFlags, time, frames, 0, output);
        if (status != noErr) return status;
        float *samples[kMostChannels];
        for (UInt32 i = 0; i < output->mNumberBuffers; i++) samples[i] = output->mBuffers[i].mData;
        [unit->_line process:samples frames:frames];
        // What was held back sounds on although nothing comes in.
        *flags &= ~(AudioUnitRenderActionFlags)kAudioUnitRenderAction_OutputIsSilence;
        return noErr;
    };
}

@end
