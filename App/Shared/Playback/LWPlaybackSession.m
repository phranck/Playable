#import "LWPlaybackSession_Private.h"
#import "LWChannel.h"
#import "Macros.h"
#import "EXTScope.h"

NSNotificationName const LWPlaybackDidChangeNotification = @"LWPlaybackDidChangeNotification";
NSNotificationName const LWPlaybackClockNotification = @"LWPlaybackClockNotification";

// How often the playing time is reported. Twice a second is often enough that a clock counting seconds
// never looks stuck, and seldom enough to be free.
static const NSTimeInterval kPlayingTimeInterval = 0.5;

/// Private writes keep the externally observable state consistent at publication.
@interface LWPlaybackSession ()
/// Watchers are independent even when two views share the same channel.
@property (nonatomic, strong) NSMutableDictionary<NSUUID *, void (^)(NSArray<NSNumber *> *)> *spectrumWatchers;
/// Weak callback identities are compared against this single strong owner.
@property (nonatomic, strong, nullable) LWAudioStream *stream;
/// A stopped session has no channel.
@property (nonatomic, strong) LWChannel *currentChannel;
@property (nonatomic, strong) NSTimer *playingTimeTimer;
/// Monotonic origin of the running clock, ignored while idle.
@property (nonatomic) NSTimeInterval startedPlayingAt;
/// Last sampled value, retained until a fresh start or stop.
@property (nonatomic) NSTimeInterval elapsed;
/// Only the current stream may change the transport state.
@property (nonatomic, assign) LWPlayerStatus status;
/// Cleared before starting a replacement connection.
@property (nonatomic, strong, nullable) NSError *lastError;
/// How much `loudness` takes away, so that a session starts at full loudness.
@property (nonatomic) float attenuation;
@end

@implementation LWPlaybackSession

- (instancetype)init {
    self = [super init];
    if (!self) return nil;
    _status = LWPlayerStatusUndefined;
    _localVolume = 1;
    _spectrumWatchers = NSMutableDictionary.new;
    return self;
}

- (void)dealloc {
    [_playingTimeTimer invalidate];
    [_stream stop];
}

- (BOOL)timesConnection { return NO; }

- (void)publishPlayback {
    [NSNotificationCenter.defaultCenter postNotificationName:LWPlaybackDidChangeNotification object:self];
}

- (LWAudioStream *)streamForURL:(NSURL *)url { return [[LWAudioStream alloc] initWithURL:url]; }

/// The session knows no catalog. Each platform resolves the podcast in its own.
- (LWChannel *)currentPodcast { return self.currentChannel; }

- (void)routeStreamToDestination {
    self.stream.localOutputSilenced = NO;
}

- (float)initialLocalVolumeForChannel:(LWChannel *)channel { return self.localVolume; }

- (void)startChannel:(LWChannel *)channel {
    [self startChannel:channel atURL:channel.streamURL];
}

- (void)prepareChannel:(LWChannel *)channel {
    [self closeStream];
    self.currentChannel = channel;
    self.status = LWPlayerStatusWaiting;
    self.elapsed = 0;
    self.lastError = nil;
}

- (void)startChannel:(LWChannel *)channel atURL:(NSURL *)url {
    [self prepareChannel:channel];
    /// A weak identity also distinguishes a retry of the same podcast from its previous attempt.
    let stream = [self streamForURL:url];
    self.stream = stream;
    _localVolume = MIN(MAX([self initialLocalVolumeForChannel:channel], 0), 1);
    stream.volume = self.localVolume * self.loudness;
    @weakify(self);
    @weakify(stream);
    stream.statusHandler = ^(LWAudioStreamStatus status, NSError *error) {
        @strongify(self);
        @strongify(stream);
        if (stream && stream == self.stream) [self streamDidReportStatus:status error:error];
    };
    [self updateStreamSpectrumHandler];
    [self routeStreamToDestination];
    if (self.timesConnection) [self startPlayingTimeTimer];
    [stream play];
    [self publishPlayback];
}

/// Detach the identity before cancellation can report a result on the main queue.
- (void)closeStream {
    let stream = self.stream;
    self.stream = nil;
    stream.spectrumHandler = nil;
    [stream stop];
    [self.playingTimeTimer invalidate];
    self.playingTimeTimer = nil;
}

- (void)pause {
    if (!self.currentChannel) return;
    [self closeStream];
    self.status = LWPlayerStatusPaused;
    [self publishPlayback];
}

- (void)stop {
    if (!self.currentChannel) return;
    [self closeStream];
    self.status = LWPlayerStatusUndefined;
    self.currentChannel = nil;
    self.lastError = nil;
    self.elapsed = 0;
    [self publishPlayback];
}

/// The stream has already stopped before reporting a failure. The platform decides whether to dismiss it.
- (void)streamDidReportStatus:(LWAudioStreamStatus)status error:(NSError *)error {
    switch (status) {
        case LWAudioStreamStatusIdle:
            return;
        case LWAudioStreamStatusBuffering:
            // The sound ran dry on an open connection. The first gathering is waited for already.
            if (self.status != LWPlayerStatusPlaying) return;
            self.status = LWPlayerStatusWaiting;
            [self publishPlayback];
            return;
        case LWAudioStreamStatusPlaying:
            if (self.status != LWPlayerStatusWaiting) return;
            self.status = LWPlayerStatusPlaying;
            if (!self.playingTimeTimer) [self startPlayingTimeTimer];
            [self publishPlayback];
            return;
        case LWAudioStreamStatusFailed:
            [self failPlaybackWithError:error];
            return;
    }
}

- (void)failPlaybackWithError:(NSError *)error {
    [self closeStream];
    self.lastError = error;
    self.status = LWPlayerStatusEnded;
    [self playbackFailed:error];
}

- (void)playbackFailed:(NSError *)error { [self publishPlayback]; }

/// Only an active timer advances the displayed time. No UI owns its lifetime.
- (void)startPlayingTimeTimer {
    self.startedPlayingAt = NSProcessInfo.processInfo.systemUptime;
    @weakify(self);
    self.playingTimeTimer = [NSTimer scheduledTimerWithTimeInterval:kPlayingTimeInterval repeats:YES block:^(NSTimer *timer) {
        @strongify(self);
        if (self.playingTimeTimer != timer) return;
        self.elapsed = NSProcessInfo.processInfo.systemUptime - self.startedPlayingAt;
        [self clockTick];
    }];
}

- (void)clockTick {
    [NSNotificationCenter.defaultCenter postNotificationName:LWPlaybackClockNotification object:self];
}

- (void)setLocalVolume:(float)localVolume {
    _localVolume = MIN(MAX(localVolume, 0), 1);
    self.stream.volume = _localVolume * self.loudness;
    [self publishPlayback];
}

- (float)loudness { return 1 - _attenuation; }

- (void)setLoudness:(float)loudness {
    _attenuation = 1 - MIN(MAX(loudness, 0), 1);
    self.stream.volume = _localVolume * self.loudness;
}

- (void)setTriesAgain:(BOOL)triesAgain {
    if (_triesAgain == triesAgain) return;
    _triesAgain = triesAgain;
    [self publishPlayback];
}

- (BOOL)offersPause {
    return self.status == LWPlayerStatusPlaying || self.status == LWPlayerStatusWaiting || (self.status == LWPlayerStatusEnded && self.triesAgain);
}

// MARK: - Watching the spectrum

- (id)addSpectrumWatcher:(void (^)(NSArray<NSNumber *> *))handler {
    let token = NSUUID.UUID;
    self.spectrumWatchers[token] = [handler copy];
    [self updateStreamSpectrumHandler];

    return token;
}

- (void)removeSpectrumWatcher:(id)token {
    [self.spectrumWatchers removeObjectForKey:token];
    [self updateStreamSpectrumHandler];
}

// The stream measures whilst it has a handler and not otherwise, so what decides whether anything is
// measured at all is whether anybody has asked to watch.
- (void)updateStreamSpectrumHandler {
    if (!self.stream || self.spectrumWatchers.count == 0) {
        self.stream.spectrumHandler = nil;
        return;
    }

    // A second watcher shares the current FFT window. Only a break in demand ends it.
    if (self.stream.spectrumHandler) return;
    /// Discard frames from previous attempts, including a retry of the same channel.
    let stream = self.stream;
    @weakify(stream);
    @weakify(self);
    self.stream.spectrumHandler = ^(NSArray<NSNumber *> *bands) {
        @strongify(self);
        @strongify(stream);
        if (!stream || self.stream != stream) return;
        for (void (^theWatcher)(NSArray<NSNumber *> *) in self.spectrumWatchers.allValues) {
            theWatcher(bands);
        }
    };
}

@end
