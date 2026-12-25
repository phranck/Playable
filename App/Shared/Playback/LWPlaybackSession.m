#import "LWPlaybackSession_Private.h"
#import "LWChannel.h"
#import "LWPodcastLibrary.h"
#import "Macros.h"
#import "EXTScope.h"

NSNotificationName const LWPlaybackDidChangeNotification = @"LWPlaybackDidChangeNotification";
NSNotificationName const LWPlaybackClockNotification = @"LWPlaybackClockNotification";

const NSTimeInterval LWSkipBackTime = 15, LWSkipAheadTime = 30;

// How often the playing time is reported. Twice a second is often enough that a clock counting seconds
// never looks stuck, and seldom enough to be free.
static const NSTimeInterval kPlayingTimeInterval = 0.5;

/// How much of an episode a crash may forget, in seconds.
static const NSTimeInterval kNoteInterval = 15;
/// Closer to its end than this an episode begins again, in seconds.
static const NSTimeInterval kEndTolerance = 1;
/// How far a guessed length may be from that of the feed to count as confirmed, as a part of the latter.
static const double kGuessTolerance = 0.05;

/// Private writes keep the externally observable state consistent at publication.
@interface LWPlaybackSession ()
/// Watchers are independent even when two views share the same channel.
@property (nonatomic, strong) NSMutableDictionary<NSUUID *, void (^)(NSArray<NSNumber *> *)> *spectrumWatchers;
/// Weak callback identities are compared against this single strong owner.
@property (nonatomic, strong, nullable) LWAudioStream *stream;
/// A stopped session has no channel.
@property (nonatomic, strong) LWChannel *currentChannel;
@property (nonatomic, strong, nullable) LWEpisode *currentEpisode;
/// The position as long as no stream knows a better one.
@property (nonatomic) NSTimeInterval heldPosition;
/// The measured length as long as no stream knows it.
@property (nonatomic) NSTimeInterval heldLength;
/// Whether the current connection has been heard. Before that nobody knows whether its position exists.
@property (nonatomic) BOOL hasSounded;
/// What `library` knows already.
@property (nonatomic) NSTimeInterval notedPosition;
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
    self.currentEpisode = nil;
    self.currentChannel = channel;
    [self expectSound];
}

- (void)expectSound {
    self.status = LWPlayerStatusWaiting;
    self.elapsed = 0;
    self.lastError = nil;
}

- (void)startChannel:(LWChannel *)channel atURL:(NSURL *)url {
    [self prepareChannel:channel];
    _localVolume = MIN(MAX([self initialLocalVolumeForChannel:channel], 0), 1);
    [self openStream:[self streamForURL:url]];
}

- (void)openStream:(LWAudioStream *)stream {
    /// A weak identity also distinguishes a retry of the same podcast from its previous attempt.
    self.stream = stream;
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

// MARK: - Episodes

- (LWEpisodeStream *)streamForEpisode:(LWEpisode *)episode position:(NSTimeInterval)position {
    return [[LWEpisodeStream alloc] initWithURL:episode.audio position:position loader:LWEpisodeStream.sharedLoader];
}

/// The stream of the current episode, absent whilst a channel plays.
- (LWEpisodeStream *)episodeStream { return self.currentEpisode ? (LWEpisodeStream *)self.stream : nil; }

- (LWLibraryPodcast *)currentEpisodePodcast { return self.currentEpisode ? [self.library podcastWithID:self.currentEpisode.podcastID] : nil; }

- (NSTimeInterval)position {
    if (!self.currentEpisode) return 0;
    return self.episodeStream ? self.episodeStream.position : self.heldPosition;
}

/// Only this one limits a jump and tells what was heard. A feed may be wrong, and so may a guess, but not both in the same way.
- (NSTimeInterval)measuredLength {
    if (!self.currentEpisode) return 0;
    let stream = self.episodeStream;
    if (stream.length > 0) return stream.length;
    let guess = stream.guessedLength, told = self.currentEpisode.duration;
    return guess > 0 && fabs(guess - told) <= told * kGuessTolerance ? MAX(guess, told) : self.heldLength;
}

- (NSTimeInterval)length { return self.measuredLength ?: self.currentEpisode.duration ?: self.episodeStream.guessedLength; }

- (void)playEpisode:(LWEpisode *)episode {
    [self.library refreshListeningOf:episode];
    if (self.currentEpisode.number != episode.number || !self.currentEpisode) return [self startEpisode:episode at:episode.position];
    self.currentEpisode = episode;
    if (!self.offersPause) [self resumeEpisode];
}

- (void)resumeEpisode {
    let episode = self.currentEpisode;
    if (!episode) return;
    let length = self.measuredLength;
    if (length > 0 && self.position >= length - kEndTolerance) return [self startEpisode:episode at:0];
    // A lost connection has no stream, and one that hangs is replaced.
    if (!self.stream || self.status != LWPlayerStatusPaused) return [self startEpisode:episode at:self.position];

    [self expectSound];
    if (self.timesConnection) [self startPlayingTimeTimer];
    [self.stream play];
    [self publishPlayback];
}

- (void)startEpisode:(LWEpisode *)episode at:(NSTimeInterval)position {
    [self closeStream];
    if (self.currentEpisode.number != episode.number) self.heldLength = 0;
    self.hasSounded = NO;
    self.currentChannel = nil;
    self.currentEpisode = episode;
    self.heldPosition = self.notedPosition = position;
    [self expectSound];
    let stream = [self streamForEpisode:episode position:position];
    @weakify(self);
    @weakify(stream);
    stream.finishedHandler = ^{
        @strongify(self);
        @strongify(stream);
        if (stream && stream == self.stream) [self pause];
    };
    [self openStream:stream];
}

- (void)jumpTo:(NSTimeInterval)position {
    if (!self.currentEpisode) return;
    let length = self.measuredLength;
    position = MAX(length > 0 ? MIN(position, length) : position, 0);
    self.heldPosition = position;
    [self.episodeStream jumpTo:position];
    [self noteListening];
    [self publishPlayback];
}

- (void)noteListening {
    let episode = self.currentEpisode;
    let position = self.position, length = self.measuredLength;
    if (!episode || position == self.notedPosition || (!length && !self.hasSounded)) return;
    self.notedPosition = position;
    [self.library notePosition:position length:length ofEpisode:episode];
}

/// Detach the identity before cancellation can report a result on the main queue.
- (void)closeStream {
    [self noteListening];
    self.heldPosition = self.position;
    self.heldLength = self.measuredLength;
    let stream = self.stream;
    self.stream = nil;
    stream.spectrumHandler = nil;
    [stream stop];
    [self stopPlayingTimeTimer];
}

- (void)pause {
    if (!self.currentChannel && !self.currentEpisode) return;
    if (self.currentEpisode) {
        [self noteListening];
        [self.episodeStream pause];
        [self stopPlayingTimeTimer];
    }
    else [self closeStream];
    self.status = LWPlayerStatusPaused;
    [self publishPlayback];
}

- (void)stop {
    if (!self.currentChannel && !self.currentEpisode) return;
    [self closeStream];
    self.status = LWPlayerStatusUndefined;
    self.currentChannel = nil;
    self.currentEpisode = nil;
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
            self.hasSounded = YES;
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
        if (self.status == LWPlayerStatusPlaying && fabs(self.position - self.notedPosition) >= kNoteInterval) [self noteListening];
        [self clockTick];
    }];
}

- (void)stopPlayingTimeTimer {
    [self.playingTimeTimer invalidate];
    self.playingTimeTimer = nil;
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

- (NSTimeInterval)spectrumInterval { return self.stream.spectrumInterval; }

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
