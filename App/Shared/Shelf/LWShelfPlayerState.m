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

@interface LWShelfPlayerState ()
@property (nonatomic, copy, nullable) NSString *podcastID;
@property (nonatomic) int64_t episode;
@property (nonatomic) LWShelfPlayerForm form;
@property (nonatomic) LWShelfPlayerPage page;
@property (nonatomic) BOOL showsSpeakers, showsChapters;
@property (nonatomic) LWShelfPlayerSound sound;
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
@end

@implementation LWShelfPlayerState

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

- (void)toggleSpeakers {
    if (self.form == LWShelfPlayerFormHidden) return;
    self.showsSpeakers = self.form == LWShelfPlayerFormSmall || !self.showsSpeakers;
    self.form = LWShelfPlayerFormLarge;
}

- (void)toggleChapters {
    if (self.form == LWShelfPlayerFormHidden) return;
    self.showsChapters = self.form == LWShelfPlayerFormSmall || !self.showsChapters;
    self.form = LWShelfPlayerFormLarge;
}

- (BOOL)closeOneLevel {
    if (self.form <= LWShelfPlayerFormSmall) return NO;
    if (self.showsSpeakers) {
        self.showsSpeakers = NO;
        return YES;
    }
    if (self.showsChapters) {
        self.showsChapters = NO;
        return YES;
    }
    self.form--;
    return YES;
}

// MARK: - The sound

- (void)listenTo:(NSString *)podcastID at:(NSTimeInterval)now { [self listenTo:podcastID episode:0 at:now]; }

- (void)listenTo:(NSString *)podcastID episode:(int64_t)episode at:(NSTimeInterval)now {
    let isSame = [podcastID isEqualToString:self.podcastID] && episode == self.episode;
    self.heard = isSame ? [self heardTimeAt:now] : 0;
    if (!isSame && self.form == LWShelfPlayerFormPage && self.page == LWShelfPlayerPageChapters) self.form = LWShelfPlayerFormLarge;

    if (!isSame) self.showsChapters = NO;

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

    if (!self.onAir) {
        self.sound = LWShelfPlayerSoundEnded;
        return;
    }
    self.sound = LWShelfPlayerSoundReconnecting;
    self.nextAttempt = now + kDelays[MIN(self.failures, kLastDelay)];
    self.failures++;
}

- (void)pauseAt:(NSTimeInterval)now {
    if (!self.podcastID) return;

    self.heard = [self heardTimeAt:now];
    self.sound = self.onAir ? LWShelfPlayerSoundPaused : LWShelfPlayerSoundEnded;
}

- (void)stop {
    self.podcastID = nil;
    self.episode = 0;
    self.sound = LWShelfPlayerSoundNone;
    self.form = LWShelfPlayerFormHidden;
    self.showsSpeakers = self.showsChapters = NO;
    self.heard = 0;
}

- (void)setOnAir:(BOOL)onAir {
    _onAir = onAir;
    if (onAir && self.sound == LWShelfPlayerSoundEnded) self.sound = LWShelfPlayerSoundPaused;
    else if (!onAir && self.podcastID && self.sound != LWShelfPlayerSoundPlaying) self.sound = LWShelfPlayerSoundEnded;
}

- (BOOL)advanceTo:(NSTimeInterval)now {
    if (!self.isWaiting) return NO;

    if (now >= self.waitingSince + kLoadingDelay) self.loadingNoted = YES;
    if (now >= self.waitingSince + kGivingUp) {
        self.sound = LWShelfPlayerSoundMissing;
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
    return moment;
}

- (NSTimeInterval)heardTimeAt:(NSTimeInterval)now {
    return self.sound == LWShelfPlayerSoundPlaying ? self.heard + now - self.playingSince : self.heard;
}

- (BOOL)showsLoadingAt:(NSTimeInterval)now {
    return self.sound == LWShelfPlayerSoundConnecting && now >= self.waitingSince + kLoadingDelay;
}

@end
