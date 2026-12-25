//
//  LWShelfPlayer.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWShelfPlayer.h"
#import "LWChannel+Convenience.h"
#import "LWChannel+PodcastText.h"
#import "LWCatalogNotifications.h"
#import "LWChannelManager.h"
#import "LWImageCache.h"
#import "LWPlayer.h"
#import "Macros.h"

/// The time between two steps of a fade, in which something is due all the time.
static const NSTimeInterval kFadeStep = 0.25;

@implementation LWShelfPlayer {
    LWPlayer *_player;
    NSTimeInterval (^_clock)(void);
    NSTimer *_timer;
    /// Tells a new failure from another message about the same one.
    LWPlayerStatus _seen;
}

- (instancetype)initWithPlayer:(LWPlayer *)player clock:(NSTimeInterval (^)(void))clock {
    if (!(self = [super init])) return nil;

    _player = player;
    _clock = [clock copy];
    _state = LWShelfPlayerState.new;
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
    if (podcast) {
        [self followStatus:_player.status of:podcast];
        [_state setOnAir:podcast.isLive];
    }
    else if (_state.podcastID) [_state stop];

    _seen = _player.status;
    [self carryOut];
}

- (void)followStatus:(LWPlayerStatus)status of:(LWChannel *)podcast {
    let now = _clock();
    // The leading registration may change whilst the podcast stays the same.
    let isNew = !_state.podcastID || ![podcast memberWithId:_state.podcastID];
    if (isNew) [_state listenTo:podcast.channelId at:now];

    let sound = _state.sound;
    let hasGivenUp = sound == LWShelfPlayerSoundMissing || sound == LWShelfPlayerSoundEnded;
    switch (status) {
        case LWPlayerStatusWaiting:
            if (sound == LWShelfPlayerSoundPlaying) [_state soundWasLostAt:now];
            else if ((hasGivenUp || sound == LWShelfPlayerSoundPaused) && _seen != status) [_state listenTo:podcast.channelId at:now];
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
    if (hasGivenUp && _player.currentChannel && _player.status != LWPlayerStatusPaused) {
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
    if (_player.status == LWPlayerStatusWaiting) [_player play];
    else if (_player.currentPodcast) [_player setupPlayerWithChannel:_player.currentPodcast];
}

// MARK: - What it shows

- (NSString *)name { return _state.podcastID ? _player.currentPodcast.podcastTitle : nil; }

- (BOOL)offersPause {
    switch (_state.sound) {
        case LWShelfPlayerSoundConnecting:
        case LWShelfPlayerSoundPlaying:
        case LWShelfPlayerSoundReconnecting: return YES;
        default: return NO;
    }
}

- (NSTimeInterval)heardTime { return [_state heardTimeAt:_clock()]; }

- (BOOL)showsLoading { return [_state showsLoadingAt:_clock()]; }

- (NSInteger)listenerCount { return _state.podcastID ? _player.currentChannel.listenerCount : 0; }

- (void)loadCoverDrawnAt:(CGFloat)edge completion:(void (^)(id))completion {
    let podcast = _player.currentPodcast;
    if (!podcast) return;

    void (^deliver)(NSImage *) = ^(NSImage *image) {
        id cover = (__bridge id)[image CGImageForProposedRect:NULL context:nil hints:nil];
        if (cover) completion(cover);
    };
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
    else if (_state.canPlay && _player.currentPodcast) [_player setupPlayerWithChannel:_player.currentPodcast];
}

- (void)stop { [_player stop]; }

- (void)stopAfter:(NSTimeInterval)delay {
    [_state stopAfter:delay from:_clock()];
    [self carryOut];
}

- (void)toggleLarge {
    [_state toggleLarge];
    [self carryOut];
}

- (void)toggleSoundPage {
    [_state toggleSoundPage];
    [self carryOut];
}

- (BOOL)closeOneLevel {
    if (![_state closeOneLevel]) return NO;
    [self carryOut];
    return YES;
}

@end
