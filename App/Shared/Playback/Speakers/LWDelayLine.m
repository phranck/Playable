//
//  LWDelayLine.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWDelayLine.h"

static const NSTimeInterval kLongestDelay = 6;
/// The largest change that glides. Beyond it that would take too long.
static const NSTimeInterval kLongestGlide = 0.05;
/// How far the distance moves with each sample. It changes the pitch by 5 cents.
static const double kGlide = 0.003;
static const NSTimeInterval kFade = 0.02;

@implementation LWDelayLine {
    /// The samples of each channel, one channel after the other.
    float *_ring;
    NSUInteger _frames, _channels, _position;
    double _rate;
    /// The distance in samples, and the one the sound fades away from.
    double _distance, _formerDistance;
    /// How many samples of a fade are left.
    NSUInteger _fade;
    BOOL _hasBegun;
}

+ (NSTimeInterval)longestDelay { return kLongestDelay; }

- (void)dealloc { free(_ring); }

- (void)prepareForRate:(double)rate channels:(NSUInteger)channels {
    free(_ring);
    // The sample that is just written, and one more to read between two.
    _frames = (NSUInteger)ceil(kLongestDelay * rate) + 2;
    _ring = calloc(_frames * channels, sizeof(float));
    _rate = rate;
    _channels = channels;
    _position = _fade = 0;
    _hasBegun = NO;
}

/// The sample at this distance behind the one written last, between two samples where the distance is.
static inline float LWRead(const float *ring, NSUInteger frames, NSUInteger position, double distance) {
    NSUInteger whole = (NSUInteger)distance;
    float part = (float)(distance - (double)whole);
    NSUInteger at = position >= whole ? position - whole : position + frames - whole;
    if (part <= 0) return ring[at];
    float before = ring[at ? at - 1 : frames - 1];
    return ring[at] + (before - ring[at]) * part;
}

- (void)process:(float *const *)samples frames:(NSUInteger)count {
    if (!_ring) return;
    double target = round(MIN(MAX(self.delay, 0), kLongestDelay) * _rate);
    if (!_hasBegun) {
        _hasBegun = YES;
        _distance = target;
    }
    NSUInteger fadeLength = (NSUInteger)(kFade * _rate);
    for (NSUInteger frame = 0; frame < count; frame++) {
        if (!_fade && fabs(target - _distance) > kLongestGlide * _rate) {
            _formerDistance = _distance;
            _distance = target;
            _fade = fadeLength;
        }
        else if (!_fade && _distance != target) {
            _distance = _distance < target ? MIN(_distance + kGlide, target) : MAX(_distance - kGlide, target);
        }
        for (NSUInteger channel = 0; channel < _channels; channel++) {
            float *ring = _ring + channel * _frames;
            ring[_position] = samples[channel][frame];
            float sample = LWRead(ring, _frames, _position, _distance);
            if (_fade) sample += (LWRead(ring, _frames, _position, _formerDistance) - sample) * (float)_fade / (float)fadeLength;
            samples[channel][frame] = sample;
        }
        if (_fade) _fade--;
        if (++_position == _frames) _position = 0;
    }
}

@end
