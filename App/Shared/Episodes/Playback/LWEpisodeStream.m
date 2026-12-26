//
//  LWEpisodeStream.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWEpisodeStream.h"
#import "EXTScope.h"
#import "LWAudioFile.h"
#import "LWAudioStream_Private.h"
#import "LWEpisodeTap.h"
#import "LWWebLoader.h"
#import "Macros.h"

static const int32_t kTimescale = 1000;
/// The distance a jump keeps from the end of a guess, in seconds.
static const NSTimeInterval kReachMargin = 1;

@interface LWEpisodeStream ()
@property (nonatomic, strong, nullable) AVPlayer *player;
@property (nonatomic, readwrite) NSTimeInterval length, guessedLength;
@end

@implementation LWEpisodeStream {
    LWWebLoader *_loader;
    LWAudioFile *_file;
    LWEpisodeTap *_tap;
    /// Where the player is sent or will begin, or -1 once it is there.
    NSTimeInterval _target;
    /// Where the sound began last. Speakers have played nothing from before it.
    NSTimeInterval _start;
    /// How far AVFoundation believes the file to go where it only guesses, or 0. It plays on behind that, but never jumps there.
    NSTimeInterval _reach;
    /// Whether the file is read as a whole before it plays, which takes long but leads everywhere.
    BOOL _isPrecise;
    /// Tells the last jump from those before it.
    NSUInteger _jump;
    BOOL _isPaused, _isAtEnd;
    double _spectrumRate;
}

+ (LWWebLoader *)sharedLoader {
    static LWWebLoader *loader;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ loader = [[LWWebLoader alloc] initWithConfiguration:LWWebLoader.audioConfiguration isLocal:nil]; });
    return loader;
}

- (instancetype)initWithURL:(NSURL *)url position:(NSTimeInterval)position loader:(LWWebLoader *)loader {
    if (!(self = [super initWithURL:url])) return nil;
    _loader = loader;
    _target = MAX(position, 0);
    return self;
}

// MARK: - Playing

- (void)play {
    _isPaused = NO;
    if (_player) {
        if (_isAtEnd) return [self itemDidEnd];
        [self setStatus:LWAudioStreamStatusBuffering error:nil];
        [_player play];
        return;
    }
    [self setStatus:LWAudioStreamStatusBuffering error:nil];
    // It is still being opened and begins to play by itself.
    if (_file) return;
    _file = [[LWAudioFile alloc] initWithAddress:self.url precise:_isPrecise loader:_loader];
    let file = _file;
    @weakify(self);
    file.failureHandler = ^{ @strongify(self); [self fileDidFail]; };
    [file.asset loadTracksWithMediaType:AVMediaTypeAudio completionHandler:^(NSArray<AVAssetTrack *> *tracks, NSError *error) {
        [file tellGuess:^(NSTimeInterval guess) {
            @strongify(self);
            if (!self || self->_file != file) return;
            self->_reach = guess;
            if (self.length <= 0) self.guessedLength = guess;
            if (tracks.count && [self isOutOfReach:self->_target]) [self readWhole];
            else if (tracks.count) [self playTrack:tracks.firstObject];
            else [self failWithError:file.error ?: error ?: [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorCannotDecodeContentData userInfo:nil]];
        }];
    }];
}

- (BOOL)isOutOfReach:(NSTimeInterval)position { return _reach > 0 && position > _reach - kReachMargin; }

/// Opens the file again in the way that leads everywhere.
- (void)readWhole {
    let target = _target;
    [self teardown];
    _target = target;
    _isPrecise = YES;
    if (!_isPaused) [self play];
}

- (void)playTrack:(AVAssetTrack *)track {
    let item = [AVPlayerItem playerItemWithAsset:_file.asset];
    _tap = [[LWEpisodeTap alloc] initWithDelayLine:[self newDelayLine]];
    @weakify(self);
    _tap.handler = ^(AVAudioPCMBuffer *buffer, NSTimeInterval heard, BOOL isCertain) { @strongify(self); [self take:buffer heard:heard isCertain:isCertain]; };
    [_tap attachToItem:item track:track];
    [self updateTap];

    let player = [AVPlayer playerWithPlayerItem:item];
    player.allowsExternalPlayback = NO;
    self.player = player;
    [self applyVolume];
    let center = NSNotificationCenter.defaultCenter;
    [center addObserver:self selector:@selector(itemDidEnd) name:AVPlayerItemDidPlayToEndTimeNotification object:item];
    [center addObserver:self selector:@selector(itemDidFail:) name:AVPlayerItemFailedToPlayToEndTimeNotification object:item];
    [player addObserver:self forKeyPath:@"timeControlStatus" options:0 context:NULL];
    [player addObserver:self forKeyPath:@"currentItem.status" options:0 context:NULL];
    if (_target > 0) [self seek];
    else {
        _target = -1;
        _start = 0;
    }
    if (!_isPaused) [player play];
}

- (void)observeValueForKeyPath:(NSString *)path ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    // AVPlayer reports from any thread.
    @weakify(self);
    dispatch_async(dispatch_get_main_queue(), ^{ @strongify(self); if (self && object == self.player) [self followPlayer]; });
}

- (void)followPlayer {
    let item = _player.currentItem;
    if (item.status == AVPlayerItemStatusFailed) return [self failWithError:_file.error ?: item.error];
    if (item.status == AVPlayerItemStatusReadyToPlay && !_reach) {
        let length = CMTimeGetSeconds(item.duration);
        if (isfinite(length) && length > 0) self.length = length;
    }
    if (_isPaused || _isAtEnd) return;
    switch (_player.timeControlStatus) {
        case AVPlayerTimeControlStatusPlaying:
            [self setStatus:LWAudioStreamStatusPlaying error:nil];
            break;
        case AVPlayerTimeControlStatusWaitingToPlayAtSpecifiedRate:
            // What had been loaded is used up, and nothing more comes.
            if (_file.error) [self failWithError:_file.error];
            else [self setStatus:LWAudioStreamStatusBuffering error:nil];
            break;
        case AVPlayerTimeControlStatusPaused:
            break;
    }
}

/// What is loaded goes on playing. Only without any sound the connection counts as lost.
- (void)fileDidFail {
    if (!_isPaused && _player && _player.timeControlStatus != AVPlayerTimeControlStatusPlaying && _file.error) [self failWithError:_file.error];
}

- (void)itemDidFail:(NSNotification *)notification {
    [self failWithError:_file.error ?: notification.userInfo[AVPlayerItemFailedToPlayToEndTimeErrorKey]];
}

- (void)itemDidEnd {
    if (_file.error) return [self failWithError:_file.error];
    _isAtEnd = YES;
    if (self.length <= 0) {
        // Whatever was guessed, this is the end.
        let end = CMTimeGetSeconds(_player.currentTime);
        self.length = isfinite(end) ? end : 0;
        self.guessedLength = 0;
    }
    let jump = _jump;
    @weakify(self);
    // Speakers still play what was handed out last. A group plays its last half second only when more audio follows, and AVPlayer
    // hands out silence behind the end, which is enough for that as long as the player is left alone until then.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(self.speakerDelay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        @strongify(self);
        if (self && self->_isAtEnd && !self->_isPaused && jump == self->_jump && self.finishedHandler) self.finishedHandler();
    });
}

- (void)failWithError:(NSError *)error {
    [self teardown];
    // Nobody waits for a paused episode. It connects again with the next `-play`.
    if (!_isPaused) [self setStatus:LWAudioStreamStatusFailed error:error];
}

- (void)pause {
    if (_isPaused) return;
    let wasAtEnd = _isAtEnd;
    let heard = self.position;
    _isPaused = YES;
    [_player pause];
    // What speakers had not played yet is thrown away and has to come again.
    if (self.speakerDelay > 0 && !wasAtEnd) [self jumpTo:heard];
    [self setStatus:LWAudioStreamStatusIdle error:nil];
}

- (void)teardown {
    [super teardown];
    // Kept for whoever plays again.
    if (_player) _target = self.position;
    [NSNotificationCenter.defaultCenter removeObserver:self];
    [_player removeObserver:self forKeyPath:@"timeControlStatus"];
    [_player removeObserver:self forKeyPath:@"currentItem.status"];
    [_player pause];
    [_player replaceCurrentItemWithPlayerItem:nil];
    _player = nil;
    _tap.handler = nil;
    _tap = nil;
    _file.failureHandler = nil;
    [_file close];
    _file = nil;
}

// MARK: - The position

- (NSTimeInterval)position {
    if (_target >= 0) return _target;
    if (_isAtEnd && _length > 0) return _length;
    let position = CMTimeGetSeconds(_player.currentTime);
    return isfinite(position) ? MAX(position - self.speakerDelay, _start) : _start;
}

- (void)jumpTo:(NSTimeInterval)position {
    _target = MAX(_length > 0 ? MIN(position, _length) : position, 0);
    let wasAtEnd = _isAtEnd;
    _isAtEnd = NO;
    if (!_player) return;
    if ([self isOutOfReach:_target]) return [self readWhole];
    [self seek];
    if (wasAtEnd && !_isPaused) [_player play];
}

- (void)seek {
    let jump = ++_jump;
    _start = _target;
    @weakify(self);
    [_player seekToTime:CMTimeMakeWithSeconds(_target, kTimescale) toleranceBefore:kCMTimeZero toleranceAfter:kCMTimeZero completionHandler:^(BOOL finished) {
        dispatch_async(dispatch_get_main_queue(), ^{
            @strongify(self);
            if (self && finished && jump == self->_jump && self->_player) self->_target = -1;
        });
    }];
}

// MARK: - Sound

- (void)applyVolume { _player.volume = self.isLocalOutputSilenced ? 0 : self.volume; }

- (void)setVolume:(float)volume {
    [super setVolume:volume];
    [self applyVolume];
}

- (void)setLocalOutputSilenced:(BOOL)localOutputSilenced {
    [super setLocalOutputSilenced:localOutputSilenced];
    [self applyVolume];
}

- (void)setSpectrumHandler:(void (^)(NSArray<NSNumber *> *))spectrumHandler {
    [super setSpectrumHandler:spectrumHandler];
    [self updateTap];
}

- (void)setAudioHandler:(void (^)(AVAudioPCMBuffer *))audioHandler {
    [super setAudioHandler:audioHandler];
    [self updateTap];
}

- (void)updateTap { _tap.isWatched = self.spectrumHandler || self.audioHandler; }

/// On the queue of the tap. Speakers have their own delay, the bars wait until the samples are heard.
- (void)take:(AVAudioPCMBuffer *)buffer heard:(NSTimeInterval)heard isCertain:(BOOL)isCertain {
    let audioHandler = self.audioHandler;
    if (audioHandler) {
        if (isCertain) [self noteSamplesHeardAt:heard lasting:buffer.frameLength / buffer.format.sampleRate];
        audioHandler(buffer);
    }
    if (!self.spectrumHandler) return;
    let queue = _tap.queue;
    if (!queue) return;
    let ahead = MAX(heard - NSProcessInfo.processInfo.systemUptime, 0);
    @weakify(self);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(ahead * NSEC_PER_SEC)), queue, ^{
        @strongify(self);
        if (!self || !self.spectrumHandler) return;
        if (self->_spectrumRate != buffer.format.sampleRate) {
            self->_spectrumRate = buffer.format.sampleRate;
            [self prepareSpectrumForSampleRate:self->_spectrumRate];
        }
        [self analyse:buffer];
    });
}

@end
