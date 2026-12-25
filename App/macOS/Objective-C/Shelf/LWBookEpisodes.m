//
//  LWBookEpisodes.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWBookEpisodes.h"
#import "LWEpisode.h"
#import "LWEpisodeList.h"
#import "LWShelfMotion.h"
#import "LWShelfState.h"
#import "Macros.h"

@implementation LWBookEpisodes {
    id<LWShelfSource> _source;
    NSColor *_ground, *_ink;
    /// Whether the list is being loaded, and whether something changed since.
    BOOL _isLoading, _isOutdated;
}

- (instancetype)initWithPodcast:(LWShelfPodcast *)podcast source:(id<LWShelfSource>)source {
    if (!(self = [super init])) return nil;

    _podcast = podcast;
    _source = source;
    _page = [[LWEpisodesPage alloc] initWithName:podcast.name];
    @weakify(self);
    _page.choose = ^(LWEpisode *episode, BOOL isStep) { @strongify(self); if (self.choose) self.choose(episode.number, isStep); };
    _page.play = ^(LWEpisode *episode) { @strongify(self); [self->_source toggleEpisode:episode]; };
    let center = NSNotificationCenter.defaultCenter;
    [center addObserver:self selector:@selector(sourceDidChange) name:LWShelfSourceDidChangeNotification object:source];
    [center addObserver:self selector:@selector(sourceDidNoteListening:) name:LWShelfSourceDidNoteListeningNotification object:source];
    [self showSupply];
    [self load];
    return self;
}

- (void)dealloc { [NSNotificationCenter.defaultCenter removeObserver:self]; }

- (void)setPodcast:(LWShelfPodcast *)podcast {
    _podcast = podcast;
    self.page.staleSince = podcast.staleSince;
}

- (void)setGround:(NSColor *)ground ink:(NSColor *)ink {
    if ([ground isEqual:_ground] && [ink isEqual:_ink]) return;
    _ground = ground;
    _ink = ink;
    [self.page setGround:ground ink:ink];
    [self.sheet setGround:ground ink:ink];
}

// MARK: - The list

- (void)load {
    if (_isLoading) {
        _isOutdated = YES;
        return;
    }
    _isLoading = YES;
    @weakify(self);
    [_source loadEpisodesOfPodcast:self.podcast.identifier completion:^(NSArray<LWEpisode *> *episodes) {
        @strongify(self);
        if (!self) return;
        self->_isLoading = NO;
        self.page.episodes = episodes;
        self.page.staleSince = self.podcast.staleSince;
        if (!self->_isOutdated) return;
        self->_isOutdated = NO;
        [self load];
    }];
}

- (void)sourceDidChange {
    [self showSupply];
    [self load];
}

- (void)showSupply {
    let isOffline = _source.supply == LWShelfSupplyOffline;
    self.page.playing = _source.listeningEpisode;
    self.page.pale = isOffline;
    self.sheet.playing = self.sheet.episode && self.sheet.episode.number == _source.listeningEpisode;
    self.sheet.playable = !isOffline;
}

- (void)sourceDidNoteListening:(NSNotification *)notification {
    LWEpisode *episode = notification.userInfo[LWShelfSourceEpisodeKey];
    if (!episode) return;
    [self.page noteListeningTo:episode];
    [self.sheet noteListeningTo:episode];
}

// MARK: - The second sheet

- (void)setOpen:(int64_t)open {
    if (open == _open) return;
    _open = open;
    self.page.chosen = open > 0 ? open : 0;
    if (!open) {
        _sheet = nil;
        return;
    }
    if (open == LWShelfWholeText) {
        [self fill:^(LWEpisodeSheet *sheet) { [sheet showText:self.podcast.text name:self.podcast.name]; }];
        return;
    }
    @weakify(self);
    [_source loadEpisode:open completion:^(LWEpisode *episode) {
        @strongify(self);
        if (!self || self.open != open) return;
        if (episode) [self showEpisode:episode];
        else if (self.didLoseEpisode) self.didLoseEpisode();
    }];
}

/// Fills the sheet that is there, or a new one.
- (void)fill:(void (NS_NOESCAPE ^)(LWEpisodeSheet *sheet))change {
    let known = self.sheet;
    let sheet = known ?: [LWEpisodeSheet new];
    if (known) LWShelfDissolve(known.layer, LWShelfFadeTime);
    else {
        @weakify(self);
        sheet.listen = ^(LWEpisode *episode) { @strongify(self); [self->_source toggleEpisode:episode]; };
        sheet.playFrom = ^(LWEpisode *episode, NSTimeInterval start) { @strongify(self); [self->_source playEpisode:episode from:start]; };
        if (_ground && _ink) [sheet setGround:_ground ink:_ink];
        _sheet = sheet;
    }
    change(sheet);
    [self showSupply];
    if (!known && self.didFillSheet) self.didFillSheet();
}

- (void)showEpisode:(LWEpisode *)episode {
    [self fill:^(LWEpisodeSheet *sheet) { [sheet showEpisode:episode]; }];
    @weakify(self);
    [_source loadChaptersOfEpisode:episode.number completion:^(NSArray<LWEpisodeChapter *> *chapters) {
        @strongify(self);
        // They stand below everything else, so nothing moves when a file brings them later.
        if (self.sheet.episode == episode) [self.sheet showChapters:chapters];
    }];
}

// MARK: - Keyboard

- (BOOL)useKey:(NSEvent *)event {
    let step = [LWEpisodeList stepOfEvent:event];
    if (step) {
        [self.page stepBy:step];
        return YES;
    }
    return [event.charactersIgnoringModifiers isEqualToString:@"\r"] && [self.page playChosen];
}

@end
