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

/// The shortest wait for what is due, so that a moment already past does not come around at once.
static const NSTimeInterval kShortestWait = 0.25;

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
    else if (_state.podcastID) {
        [_state stop];
        _player.loudness = 1;
    }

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
    if (isNew) {
        [_state listenTo:podcastID episode:episode at:now];
        _player.loudness = 1;
    }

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

    let hasGivenUp = _state.sound == LWShelfPlayerSoundMissing || _state.sound == LWShelfPlayerSoundEnded;
    if (hasGivenUp && (_player.currentChannel || _player.currentEpisode) && _player.status != LWPlayerStatusPaused) {
        // Nobody waits for this connection any more.
        [_player pause];
        return;
    }

    _player.triesAgain = _state.sound == LWShelfPlayerSoundReconnecting;
    [self setTimerFrom:now];
    if (self.didChange) self.didChange();
}

- (void)setTimerFrom:(NSTimeInterval)now {
    [_timer invalidate];
    _timer = nil;
    let moment = _state.nextMoment;
    if (moment == INFINITY) return;

    @weakify(self);
    _timer = [NSTimer timerWithTimeInterval:MAX(moment - now, kShortestWait) repeats:NO block:^(NSTimer *timer) {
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

- (BOOL)isMuted { return _player.loudness == 0; }

- (NSInteger)listenerCount { return _state.podcastID ? _player.currentChannel.listenerCount : 0; }

- (LWChannel *)broadcast { return _state.podcastID && !_state.episode ? _player.currentChannel ?: _player.currentPodcast : nil; }

- (NSString *)creator { return self.broadcast.creator; }

- (NSURL *)chatAddress {
    let address = self.broadcast.chatURL;
    let isUsable = address.host.length && [@[@"http", @"https", @"irc", @"ircs"] containsObject:address.scheme.lowercaseString ?: @""];
    return isUsable ? address : nil;
}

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

// MARK: - Requests

- (void)toggleSound {
    if (self.offersPause) [_player pause];
    else if (_player.currentEpisode) [_player resumeEpisode];
    else if (_state.canPlay && _player.currentPodcast) [_player setupPlayerWithChannel:_player.currentPodcast];
}

- (void)toggleMute {
    if (!_state.podcastID) return;
    _player.loudness = self.isMuted ? 1 : 0;
    if (self.didChange) self.didChange();
}

- (void)stop { [_player stop]; }

- (void)jumpTo:(NSTimeInterval)position { [_player jumpTo:position]; }

- (void)skipBack { [self jumpTo:self.heardTime - LWSkipBackTime]; }

- (void)skipAhead { [self jumpTo:self.heardTime + LWSkipAheadTime]; }

- (void)toggleLarge {
    [_state toggleLarge];
    [self carryOut];
}

- (void)toggleSpeakers {
    [_state toggleSpeakers];
    [self carryOut];
}

- (void)toggleChapters {
    if (!self.chapters.count) return;
    [_state toggleChapters];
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
