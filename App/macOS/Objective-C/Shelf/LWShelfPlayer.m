//
//  LWShelfPlayer.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWShelfPlayer.h"
#import "LWChannel+Convenience.h"
#import "LWChannel+PodcastText.h"
#import "LWCatalogNotifications.h"
#import "LWChannelManager.h"
#import "LWEpisode.h"
#import "LWImageCache.h"
#import "LWLibraryPodcast.h"
#import "LWPlayer.h"
#import "LWPodcastLibrary.h"
#import "Macros.h"

/// The time between two steps of a fade, in which something is due all the time.
static const NSTimeInterval kFadeStep = 0.25;

@interface LWShelfPlayer ()
@property (nonatomic, copy, readwrite) NSArray<LWEpisodeChapter *> *chapters;
@end

@implementation LWShelfPlayer {
    LWPlayer *_player;
    NSTimeInterval (^_clock)(void);
    NSTimer *_timer;
    /// Tells a new failure from another message about the same one.
    LWPlayerStatus _seen;
    /// The episode `chapters` belongs to.
    int64_t _chapteredEpisode;
}

- (instancetype)initWithPlayer:(LWPlayer *)player clock:(NSTimeInterval (^)(void))clock {
    if (!(self = [super init])) return nil;

    _player = player;
    _clock = [clock copy];
    _state = LWShelfPlayerState.new;
    _chapters = @[];
    _seen = LWPlayerStatusUndefined;

    let center = NSNotificationCenter.defaultCenter;
    [center addObserver:self selector:@selector(follow) name:LWPlaybackDidChangeNotification object:player];
    [center addObserver:self selector:@selector(follow) name:LWCatalogDidFinishLoadingNotification object:nil];
    [center addObserver:self selector:@selector(follow) name:LWCatalogDidRegroupNotification object:nil];
    [center addObserver:self selector:@selector(followSoon) name:LWPushNotificationChannelStateUpdated object:nil];
    [center addObserver:self selector:@selector(followSoon) name:LWPushNotificationChannelListenerCountUpdated object:nil];
    [self follow];

    return self;
}

- (void)dealloc {
    [_timer invalidate];
    _player.triesAgain = NO;
}

// MARK: - Following the transport

/// The message about a broadcast arrives before the catalog knows it.
- (void)followSoon {
    @weakify(self);
    dispatch_async(dispatch_get_main_queue(), ^{ @strongify(self); [self follow]; });
}

- (void)follow {
    let podcast = _player.currentPodcast;
    let episode = _player.currentEpisode;
    if (podcast) {
        // The leading registration may change whilst the podcast stays the same.
        let isNew = _state.episode || !_state.podcastID || ![podcast memberWithId:_state.podcastID];
        [self followStatus:_player.status of:podcast.channelId episode:0 isNew:isNew];
        [_state setOnAir:podcast.isLive];
    }
    else if (episode) [self followStatus:_player.status of:episode.podcastID episode:episode.number isNew:episode.number != _state.episode];
    else if (_state.podcastID) [_state stop];

    if (_state.episode != _chapteredEpisode) [self loadChapters];
    _seen = _player.status;
    [self carryOut];
}

- (void)loadChapters {
    let number = _state.episode;
    _chapteredEpisode = number;
    _chapters = @[];
    if (!number) return;

    @weakify(self);
    [_player.library loadChaptersOfEpisode:number completion:^(NSArray<LWEpisodeChapter *> *chapters) {
        @strongify(self);
        if (!self || self->_chapteredEpisode != number || !chapters.count) return;
        self->_chapters = [chapters copy];
        if (self.didChange) self.didChange();
    }];
}

- (void)followStatus:(LWPlayerStatus)status of:(NSString *)podcastID episode:(int64_t)episode isNew:(BOOL)isNew {
    let now = _clock();
    if (isNew) [_state listenTo:podcastID episode:episode at:now];

    let sound = _state.sound;
    let hasGivenUp = sound == LWShelfPlayerSoundMissing || sound == LWShelfPlayerSoundEnded;
    switch (status) {
        case LWPlayerStatusWaiting:
            // An episode runs dry for a moment after every jump, which is no lost connection.
            if (sound == LWShelfPlayerSoundPlaying && !episode) [_state soundWasLostAt:now];
            else if ((sound == LWShelfPlayerSoundPlaying || hasGivenUp || sound == LWShelfPlayerSoundPaused) && _seen != status) {
                [_state listenTo:podcastID episode:episode at:now];
            }
            break;
        case LWPlayerStatusPlaying:
            [_state soundArrivedAt:now];
            break;
        case LWPlayerStatusPaused:
            if (!hasGivenUp) [_state pauseAt:now];
            break;
        case LWPlayerStatusEnded:
            if (isNew || _seen != status) [_state soundWasLostAt:now];
            break;
        case LWPlayerStatusUndefined:
            break;
    }
}

// MARK: - What happens by itself

- (void)carryOut {
    let now = _clock();
    if ([_state advanceTo:now]) [self connectAgain];
    if ([_state shouldStopAt:now]) {
        // Taken back first, because the pause reports back here. Where nothing sounds, that is all.
        [_state stopAfter:0 from:now];
        if (self.offersPause) {
            [_player pause];
            return;
        }
    }

    let hasGivenUp = _state.sound == LWShelfPlayerSoundMissing || _state.sound == LWShelfPlayerSoundEnded;
    if (hasGivenUp && (_player.currentChannel || _player.currentEpisode) && _player.status != LWPlayerStatusPaused) {
        // Nobody waits for this connection any more.
        [_player pause];
        return;
    }

    _player.triesAgain = _state.sound == LWShelfPlayerSoundReconnecting;
    _player.loudness = [_state loudnessAt:now];
    [self setTimerFrom:now];
    if (self.didChange) self.didChange();
}

- (void)setTimerFrom:(NSTimeInterval)now {
    [_timer invalidate];
    _timer = nil;
    let moment = _state.nextMoment;
    if (moment == INFINITY) return;

    @weakify(self);
    _timer = [NSTimer timerWithTimeInterval:MAX(moment - now, kFadeStep) repeats:NO block:^(NSTimer *timer) {
        @strongify(self);
        [self carryOut];
    }];
    [NSRunLoop.mainRunLoop addTimer:_timer forMode:NSRunLoopCommonModes];
}

- (void)connectAgain {
    // A request for the podcast would pause an attempt that still waits.
    if (_player.currentEpisode) [_player resumeEpisode];
    else if (_player.status == LWPlayerStatusWaiting) [_player play];
    else if (_player.currentPodcast) [_player setupPlayerWithChannel:_player.currentPodcast];
}

// MARK: - What it shows

- (NSString *)name { return self.episode ? _player.currentEpisodePodcast.name : _state.podcastID ? _player.currentPodcast.podcastTitle : nil; }

- (LWEpisode *)episode { return _state.episode ? _player.currentEpisode : nil; }

- (NSTimeInterval)length { return _player.length; }

- (NSUInteger)chapterIndex {
    let position = self.heardTime;
    var index = (NSUInteger)NSNotFound;
    // A jump to the start of a chapter may land just before it.
    for (NSUInteger i = 0; i < self.chapters.count && self.chapters[i].start <= position + 0.5; i++) index = i;
    return index;
}

- (BOOL)offersPause {
    switch (_state.sound) {
        case LWShelfPlayerSoundConnecting:
        case LWShelfPlayerSoundPlaying:
        case LWShelfPlayerSoundReconnecting: return YES;
        default: return NO;
    }
}

- (NSTimeInterval)heardTime { return _state.episode ? _player.position : [_state heardTimeAt:_clock()]; }

- (BOOL)showsLoading { return [_state showsLoadingAt:_clock()]; }

- (NSInteger)listenerCount { return _state.podcastID ? _player.currentChannel.listenerCount : 0; }

- (void)loadCoverDrawnAt:(CGFloat)edge completion:(void (^)(id))completion {
    void (^deliver)(NSImage *) = ^(NSImage *image) {
        id cover = (__bridge id)[image CGImageForProposedRect:NULL context:nil hints:nil];
        if (cover) completion(cover);
    };
    if (_player.currentEpisode) {
        let address = _player.currentEpisodePodcast.cover;
        if (address) [LWImageCache.sharedInstance loadFeedCover:address drawnAt:edge completion:deliver];
        return;
    }
    let podcast = _player.currentPodcast;
    if (!podcast) return;

    let placeholder = NSImage.new;
    [NSImage loadCoverOfChannel:podcast drawnAt:edge placeholderImage:placeholder prefetchHandler:^(NSImage *known) {
        if (known != placeholder) deliver(known);
    } fetchCompletion:^(NSImage *image, BOOL isCached) { deliver(image); }];
}

- (id)watchLevels:(void (^)(NSArray<NSNumber *> *))handler { return [_player addSpectrumWatcher:handler]; }

- (void)stopWatchingLevels:(id)token { [_player removeSpectrumWatcher:token]; }

- (NSTimeInterval)levelInterval { return _player.spectrumInterval; }

// MARK: - Requests

- (void)toggleSound {
    if (self.offersPause) [_player pause];
    else if (_player.currentEpisode) [_player resumeEpisode];
    else if (_state.canPlay && _player.currentPodcast) [_player setupPlayerWithChannel:_player.currentPodcast];
}

- (void)stop { [_player stop]; }

- (void)jumpTo:(NSTimeInterval)position { [_player jumpTo:position]; }

- (void)skipBack { [self jumpTo:self.heardTime - LWSkipBackTime]; }

- (void)skipAhead { [self jumpTo:self.heardTime + LWSkipAheadTime]; }

- (void)stopAfter:(NSTimeInterval)delay {
    [_state stopAfter:delay from:_clock()];
    [self carryOut];
}

- (void)toggleLarge {
    [_state toggleLarge];
    [self carryOut];
}

- (void)togglePage:(LWShelfPlayerPage)page {
    if (page == LWShelfPlayerPageChapters && !self.chapters.count) return;
    [_state togglePage:page];
    [self carryOut];
}

- (BOOL)closeOneLevel {
    if (![_state closeOneLevel]) return NO;
    [self carryOut];
    return YES;
}

@end
