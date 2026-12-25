//
//  LWShelfPlayerState.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWShelfPlayerState.h"
#import "Macros.h"

static const CGFloat kWidths[] = {0, 104, 520, 1060};

// The seconds before each new attempt. The last one repeats.
static const NSTimeInterval kDelays[] = {1, 2, 4, 8, 15};
static const NSUInteger kLastDelay = sizeof(kDelays) / sizeof(*kDelays) - 1;

// How long an attempt without any answer may take before the next one replaces it.
static const NSTimeInterval kPatience = 15;
static const NSTimeInterval kGivingUp = 120;
static const NSTimeInterval kLoadingDelay = 0.4;
static const NSTimeInterval kFading = 20;

@interface LWShelfPlayerState ()
@property (nonatomic, copy, nullable) NSString *podcastID;
@property (nonatomic) int64_t episode;
@property (nonatomic) LWShelfPlayerForm form;
@property (nonatomic) LWShelfPlayerPage page;
@property (nonatomic) LWShelfPlayerSound sound;
@property (nonatomic) NSTimeInterval stopDelay;
@property (nonatomic) BOOL onAir;
/// The seconds heard before `playingSince`.
@property (nonatomic) NSTimeInterval heard;
@property (nonatomic) NSTimeInterval playingSince;
/// Since when the listener waits for sound.
@property (nonatomic) NSTimeInterval waitingSince;
@property (nonatomic) NSTimeInterval nextAttempt;
/// The attempts that failed since the last sound.
@property (nonatomic) NSUInteger failures;
/// Whether the time for showing the first connection has passed.
@property (nonatomic) BOOL loadingNoted;
@property (nonatomic) NSTimeInterval stopsAt;
@end

@implementation LWShelfPlayerState

- (instancetype)init {
    if (!(self = [super init])) return nil;

    _stopsAt = INFINITY;

    return self;
}

- (CGFloat)width {
    return kWidths[self.form];
}

- (BOOL)canPlay {
    return self.podcastID && self.onAir;
}

/// Whether the listener wants sound and hears none.
- (BOOL)isWaiting {
    return self.sound == LWShelfPlayerSoundConnecting || self.sound == LWShelfPlayerSoundReconnecting;
}

// MARK: - The form

- (void)toggleLarge {
    if (self.form == LWShelfPlayerFormHidden) return;
    self.form = self.form == LWShelfPlayerFormSmall ? LWShelfPlayerFormLarge : LWShelfPlayerFormSmall;
}

- (void)togglePage:(LWShelfPlayerPage)page {
    if (self.form == LWShelfPlayerFormHidden) return;
    let isOpen = self.form == LWShelfPlayerFormPage && self.page == page;
    self.form = isOpen ? LWShelfPlayerFormLarge : LWShelfPlayerFormPage;
    self.page = page;
}

- (BOOL)closeOneLevel {
    if (self.form <= LWShelfPlayerFormSmall) return NO;
    self.form--;
    return YES;
}

// MARK: - The sound

- (void)listenTo:(NSString *)podcastID at:(NSTimeInterval)now { [self listenTo:podcastID episode:0 at:now]; }

- (void)listenTo:(NSString *)podcastID episode:(int64_t)episode at:(NSTimeInterval)now {
    let isSame = [podcastID isEqualToString:self.podcastID] && episode == self.episode;
    self.heard = isSame ? [self heardTimeAt:now] : 0;
    if (!isSame && self.form == LWShelfPlayerFormPage && self.page == LWShelfPlayerPageChapters) self.form = LWShelfPlayerFormLarge;

    self.podcastID = podcastID;
    self.episode = episode;
    self.onAir = YES;
    self.sound = LWShelfPlayerSoundConnecting;
    self.waitingSince = now;
    self.nextAttempt = now + kPatience;
    self.failures = 0;
    self.loadingNoted = NO;
    if (self.form == LWShelfPlayerFormHidden) self.form = LWShelfPlayerFormSmall;
}

- (void)soundArrivedAt:(NSTimeInterval)now {
    if (!self.podcastID || self.sound == LWShelfPlayerSoundPlaying) return;

    self.sound = LWShelfPlayerSoundPlaying;
    self.playingSince = now;
    self.failures = 0;
}

- (void)soundWasLostAt:(NSTimeInterval)now {
    if (self.sound == LWShelfPlayerSoundPlaying) {
        self.heard = [self heardTimeAt:now];
        self.waitingSince = now;
    }
    else if (!self.isWaiting) return;

    if (!self.onAir) return [self giveUp:LWShelfPlayerSoundEnded];
    self.sound = LWShelfPlayerSoundReconnecting;
    self.nextAttempt = now + kDelays[MIN(self.failures, kLastDelay)];
    self.failures++;
}

/// No sound comes by itself any more, so there is nothing left to stop either.
- (void)giveUp:(LWShelfPlayerSound)sound {
    self.sound = sound;
    [self stopAfter:0 from:0];
}

- (void)pauseAt:(NSTimeInterval)now {
    if (!self.podcastID) return;

    self.heard = [self heardTimeAt:now];
    self.sound = self.onAir ? LWShelfPlayerSoundPaused : LWShelfPlayerSoundEnded;
    [self stopAfter:0 from:now];
}

- (void)stop {
    self.podcastID = nil;
    self.episode = 0;
    self.sound = LWShelfPlayerSoundNone;
    self.form = LWShelfPlayerFormHidden;
    self.heard = 0;
    [self stopAfter:0 from:0];
}

- (void)setOnAir:(BOOL)onAir {
    _onAir = onAir;
    if (onAir && self.sound == LWShelfPlayerSoundEnded) self.sound = LWShelfPlayerSoundPaused;
    else if (!onAir && self.podcastID && self.sound != LWShelfPlayerSoundPlaying) [self giveUp:LWShelfPlayerSoundEnded];
}

- (BOOL)advanceTo:(NSTimeInterval)now {
    if (!self.isWaiting) return NO;

    if (now >= self.waitingSince + kLoadingDelay) self.loadingNoted = YES;
    if (now >= self.waitingSince + kGivingUp) {
        [self giveUp:LWShelfPlayerSoundMissing];
        return NO;
    }
    if (now < self.nextAttempt) return NO;

    self.sound = LWShelfPlayerSoundReconnecting;
    self.nextAttempt = now + kPatience;
    return YES;
}

- (NSTimeInterval)nextMoment {
    NSTimeInterval moment = INFINITY;
    if (self.isWaiting) {
        moment = MIN(self.nextAttempt, self.waitingSince + kGivingUp);
        if (self.sound == LWShelfPlayerSoundConnecting && !self.loadingNoted) {
            moment = MIN(moment, self.waitingSince + kLoadingDelay);
        }
    }
    return MIN(moment, self.stopsAt - kFading);
}

- (NSTimeInterval)heardTimeAt:(NSTimeInterval)now {
    return self.sound == LWShelfPlayerSoundPlaying ? self.heard + now - self.playingSince : self.heard;
}

- (BOOL)showsLoadingAt:(NSTimeInterval)now {
    return self.sound == LWShelfPlayerSoundConnecting && now >= self.waitingSince + kLoadingDelay;
}

// MARK: - Stopping by itself

- (void)stopAfter:(NSTimeInterval)delay from:(NSTimeInterval)now {
    self.stopDelay = delay;
    self.stopsAt = delay > 0 ? now + delay : INFINITY;
}

- (float)loudnessAt:(NSTimeInterval)now {
    return (float)MAX(0, MIN(1, (self.stopsAt - now) / kFading));
}

- (BOOL)shouldStopAt:(NSTimeInterval)now {
    return now >= self.stopsAt;
}

@end
