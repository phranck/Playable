//
//  LWTodaySheet.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWTodaySheet.h"
#import "LWAppLanguage.h"
#import "LWEpisodeRow.h"
#import "LWLiveCard.h"
#import "LWPillButton.h"
#import "LWPodcastRow.h"
#import "LWShelfLists.h"
#import "LWShelfMotion.h"
#import "LWShelfWords.h"
#import "Macros.h"
#import "NSColor+Shelf.h"
#import "NSTextField+Shelf.h"

static const CGFloat kCardGap = 10;
/// The first section begins this far above the room below the heading would, because its title is lower than its line.
static const CGFloat kWelcomeTop = 93;
/// How often the lengths of the broadcasts are counted anew, in seconds.
static const NSTimeInterval kPulse = 10;
/// How many podcasts are suggested where nothing is left to hear.
static const NSUInteger kSuggestions = 3;
/// A row has room above its letters already, so the first one moves closer to the title of its section.
static const CGFloat kRowLift = 4;

/// How long the page makes room before a card grows into it. The rest of the glide is too slow to be in the way, in seconds.
static const NSTimeInterval kRoomTime = 0.25;

@implementation LWTodaySheet {
    LWShelfScrollView *_scroll;
    NSTextField *_section, *_words, *_question;
    LWPillButton *_done, *_import, *_browse, *_signIn;
    NSMutableDictionary<NSString *, LWLiveCard *> *_cards;
    NSArray<LWShelfPodcast *> *_onAir;
    NSTextField *_startedTitle, *_latestTitle, *_nothingLeft;
    /// The episodes that are seen, `nil` until they were read for the first time.
    NSArray<LWEpisode *> *_started, *_latest;
    /// A row for each of them. A row stays with its episode, so the keyboard focus does too.
    NSMutableDictionary<NSNumber *, LWEpisodeRow *> *_rows;
    /// What is suggested, chosen once, so subscribing takes nothing away from under the pointer.
    NSArray<LWPodcastRow *> *_suggestions;
    BOOL _isLoading, _isOutdated;
    /// The episode whose row the book came out of, or `0`.
    int64_t _openedEpisode;
    id _levels;
    NSTimer *_pulse;
}

- (instancetype)initWithShelf:(LWShelfView *)shelf source:(id<LWShelfSource>)source {
    if (!(self = [super initWithShelf:shelf source:source])) return nil;

    _cards = NSMutableDictionary.new;
    _onAir = @[];
    _rows = NSMutableDictionary.new;
    _suggestions = @[];
    _scroll = [LWShelfScrollView new];
    [self addSubview:_scroll];
    let page = _scroll.documentView;
    _section = [NSTextField shelfLabelWithSize:17 weight:NSFontWeightSemibold color:NSColor.shelfTextColor];
    _words = [NSTextField shelfTextWithSize:17 color:NSColor.shelfTextColor];
    _words.stringValue = NSLocalizedString(@"A few suggestions stand on the right. The plus takes them into your shelf. Or simply type a name.", @"First start");
    _question = [NSTextField shelfLabelWithSize:15 weight:NSFontWeightRegular color:NSColor.shelfSecondaryTextColor];
    _question.stringValue = NSLocalizedString(@"Do you have an account already?", @"First start");
    _startedTitle = [NSTextField shelfLabelWithSize:17 weight:NSFontWeightSemibold color:NSColor.shelfTextColor];
    _startedTitle.stringValue = NSLocalizedString(@"Continue Listening", @"Section of today");
    _latestTitle = [NSTextField shelfLabelWithSize:17 weight:NSFontWeightSemibold color:NSColor.shelfTextColor];
    _latestTitle.stringValue = NSLocalizedString(@"New", @"Section of today");
    _nothingLeft = [NSTextField shelfTextWithSize:17 color:NSColor.shelfTextColor];
    _nothingLeft.stringValue = NSLocalizedString(@"You've heard everything.", @"In place of the episodes");
    for (NSView *view in @[_words, _section, _startedTitle, _latestTitle, _nothingLeft, _question]) [page addSubview:view];

    @weakify(self);
    _done = [[LWPillButton alloc] initWithTitle:@"" height:LWPillHeightLarge];
    _done.fillColor = NSColor.shelfTextColor;
    _done.letteringColor = NSColor.shelfPaperColor;
    _done.action = ^{ @strongify(self); [self.shelf suggest:nil]; };
    _import = [[LWPillButton alloc] initWithTitle:NSLocalizedString(@"Import Subscriptions", @"First start, reads a file of another podcast app") height:LWPillHeightLarge];
    _import.action = ^{
        @strongify(self);
        if (self.shelf.willImport) self.shelf.willImport();
        [self.shelf togglePage:LWShelfPageSettings];
    };
    _browse = [[LWPillButton alloc] initWithTitle:[LWShelfWords nameOfPage:LWShelfPageBrowse] height:LWPillHeightLarge];
    _browse.action = ^{ @strongify(self); [self.shelf togglePage:LWShelfPageBrowse]; };
    _signIn = [[LWPillButton alloc] initWithTitle:NSLocalizedString(@"Sign In", @"First start, opens the account in the settings") height:LWPillHeight];
    _signIn.action = ^{
        @strongify(self);
        if (self.shelf.willSignIn) self.shelf.willSignIn();
        [self.shelf togglePage:LWShelfPageSettings];
    };
    for (NSView *view in @[_done, _import, _browse, _signIn]) [page addSubview:view];

    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(sourceDidNoteListening:) name:LWShelfSourceDidNoteListeningNotification object:source];
    [self refresh];
    return self;
}

- (void)dealloc {
    [_pulse invalidate];
    if (_levels) [self.source stopWatchingLevels:_levels];
}

- (BOOL)isWelcome { return self.shelf.state.suggestions != nil; }

- (void)refresh {
    let isWelcome = self.isWelcome;
    self.title = isWelcome ? NSLocalizedString(@"What do you enjoy?", @"First start") : [LWShelfWords nameOfPage:LWShelfPageToday];

    let count = [LWShelfLists subscriptionsAmong:self.source.podcasts].count;
    _done.title = [NSString stringWithFormat:NSLocalizedString(@"Done, %ld in the shelf", @"First start"), (long)count];
    _done.hidden = !isWelcome || !count;
    _import.fillColor = count ? nil : NSColor.shelfTextColor;
    _import.letteringColor = count ? nil : NSColor.shelfPaperColor;
    _import.hidden = _browse.hidden = _words.hidden = _question.hidden = _signIn.hidden = !isWelcome;

    _onAir = [LWShelfLists podcastsOnAirAmong:self.source.podcasts];
    let number = [LWAppLanguage textOfNumber:@(_onAir.count) style:NSNumberFormatterDecimalStyle];
    _section.stringValue = isWelcome ? NSLocalizedString(@"Or listen right away, this is live now", @"First start")
                                     : [NSString stringWithFormat:NSLocalizedString(@"%@ live now", @"Section of today"), number];
    let identifiers = [NSSet setWithArray:[_onAir valueForKey:@"identifier"]];
    let isMoving = self.window && !self.prefersNoMotion;
    let places = isMoving ? [self seenPlaces] : nil;
    let partsBefore = self.partsOfEmptyPage;
    let leaving = [NSMutableArray<LWLiveCard *> new], arriving = [NSMutableArray<LWLiveCard *> new];
    for (NSString *identifier in _cards.allKeys) if (![identifiers containsObject:identifier]) {
        [leaving addObject:_cards[identifier]];
        [_cards removeObjectForKey:identifier];
    }
    let listeningID = self.source.listeningID;
    for (LWShelfPodcast *podcast in _onAir) {
        var card = _cards[podcast.identifier];
        if (!card) {
            card = _cards[podcast.identifier] = [[LWLiveCard alloc] initWithSource:self.source];
            @weakify(self, card);
            card.open = ^(NSString *identifier) {
                @strongify(self, card);
                if (LWShelfBroadcastIsAudible(card.podcast.broadcast)) [self.source toggleListening:identifier];
                else [self openBook:identifier];
            };
            [_scroll.documentView addSubview:card];
            [arriving addObject:card];
        }
        card.listening = [podcast.identifier isEqualToString:listeningID];
        card.awake = self.isAwake;
        card.podcast = podcast;
    }
    [self watchLevels:self.isAwake && listeningID && _cards[listeningID]];
    [self watchTime];
    [self loadEpisodes];
    [self showEpisodes];
    [self place];
    if (!isMoving) for (LWLiveCard *card in leaving) [card removeFromSuperview];
    else if (leaving.count || arriving.count) {
        let parts = [self.partsOfEmptyPage filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"NOT SELF IN %@", partsBefore]];
        [self moveFrom:places leaving:leaving arriving:arriving emptyPage:parts];
    }
}

// MARK: - Motion

/// Where everything on the page is seen right now, also in the middle of a motion.
- (NSMapTable<NSView *, NSNumber *> *)seenPlaces {
    let places = [NSMapTable<NSView *, NSNumber *> strongToStrongObjectsMapTable];
    for (NSView *view in _scroll.documentView.subviews) {
        if (!view.isHidden && view.layer) [places setObject:@((view.layer.presentationLayer ?: view.layer).position.y) forKey:view];
    }
    return places;
}

/**
 Lets cards come and go, in three steps: those that go shrink away, everything else closes up or makes room, and those that come grow out of their places.

 Everything stands in its final place already, so whatever happens meanwhile finds it there.

 @param places   Where everything was seen before.
 @param leaving  Cards that are not on air any more and still stand on the page.
 @param arriving Cards that are new.
 @param parts    What is new of an empty page. It stands where the cards were and waits until they are gone.
 */
- (void)moveFrom:(NSMapTable<NSView *, NSNumber *> *)places leaving:(NSArray<LWLiveCard *> *)leaving arriving:(NSArray<LWLiveCard *> *)arriving
       emptyPage:(NSArray<NSView *> *)parts {
    var delay = 0.0;
    for (LWLiveCard *card in leaving) {
        card.hotspot.hidden = YES;
        card.awake = NO;
        delay = MAX(delay, LWShelfPop(card.layer, NO, 0));
        [places removeObjectForKey:card];
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        for (LWLiveCard *card in leaving) [card removeFromSuperview];
    });

    var hasMoved = NO;
    for (NSView *view in _scroll.documentView.subviews) {
        let from = [places objectForKey:view];
        if (from) {
            hasMoved |= fabs(from.doubleValue - view.layer.position.y) > 0.01;
            LWShelfGlideUpright(view.layer, from.doubleValue, delay);
        }
        else if (!view.isHidden && view.layer && ![view isKindOfClass:LWLiveCard.class]) {
            [self fadeIn:view after:delay];
        }
    }
    for (NSView *part in parts) [self fadeIn:part after:delay];
    for (LWLiveCard *card in arriving) LWShelfPop(card.layer, YES, delay + (hasMoved ? kRoomTime : 0));
}

- (void)fadeIn:(NSView *)view after:(NSTimeInterval)delay {
    LWShelfAtOnce(^{ view.layer.opacity = 0; });
    LWShelfFade(view.layer, 1, LWShelfFadeTime, delay);
}

// MARK: - Episodes

/// Reads both lists. Whoever asks again meanwhile gets one more reading afterwards.
- (void)loadEpisodes {
    if (self.isWelcome) return;
    if (_isLoading) {
        _isOutdated = YES;
        return;
    }
    _isLoading = YES;
    _isOutdated = NO;
    @weakify(self);
    [self.source loadStartedEpisodes:^(NSArray<LWEpisode *> *started) {
        @strongify(self);
        [self.source loadNewEpisodes:^(NSArray<LWEpisode *> *latest) {
            @strongify(self);
            if (!self) return;
            self->_isLoading = NO;
            [self takeStarted:started latest:latest];
            if (self->_isOutdated) [self loadEpisodes];
        }];
    }];
}

- (void)takeStarted:(NSArray<LWEpisode *> *)started latest:(NSArray<LWEpisode *> *)latest {
    _started = started;
    let known = [NSSet setWithArray:[started valueForKey:@"number"]];
    // A new episode that was started stands above already.
    _latest = [latest filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(LWEpisode *episode, NSDictionary *bindings) {
        return ![known containsObject:@(episode.number)];
    }]];
    [self showEpisodes];
    [self place];
}

/// Gives every episode its row. One whose podcast the source does not know yet waits for the next change.
- (void)showEpisodes {
    let names = [NSMutableDictionary<NSString *, NSString *> new];
    if (!self.isWelcome && _started.count + _latest.count) for (LWShelfPodcast *podcast in self.source.podcasts) names[podcast.identifier] = podcast.name;
    let left = [NSMutableSet<NSNumber *> setWithArray:_rows.allKeys];
    for (LWEpisode *episode in [_started ?: @[] arrayByAddingObjectsFromArray:_latest ?: @[]]) {
        NSString *podcast = [self.source podcastOfRegistration:episode.podcastID];
        NSString *name = podcast ? names[podcast] : nil;
        if (!name) continue;

        let number = @(episode.number);
        [left removeObject:number];
        var row = _rows[number];
        if (!row) {
            row = _rows[number] = [[LWEpisodeRow alloc] initWithFrame:NSZeroRect];
            [_scroll.documentView addSubview:row];
        }
        row.episode = episode;
        row.line = name;
        row.playing = episode.number == self.source.listeningEpisode;
        row.pale = self.source.supply == LWShelfSupplyOffline;
        @weakify(self);
        row.action = ^{
            @strongify(self);
            if (!self) return;
            self->_openedEpisode = episode.number;
            [self.shelf openEpisode:episode.number ofPodcast:podcast];
        };
    }
    for (NSNumber *number in left) {
        [_rows[number] removeFromSuperview];
        [_rows removeObjectForKey:number];
    }
    [self showSuggestions];
}

- (void)openBook:(NSString *)identifier {
    _openedEpisode = 0;
    [super openBook:identifier];
}

/// An episode that was heard to its end meanwhile has no row any more.
- (NSView *)placeOfReturn { return _openedEpisode ? _rows[@(_openedEpisode)] : super.placeOfReturn; }

/// Whether every episode was heard. Whoever follows only live podcasts has none that could be.
- (BOOL)hasNothingLeft {
    if (self.isWelcome || !_latest || _rows.count) return NO;
    for (LWShelfPodcast *podcast in self.source.podcasts) if (podcast.isSubscribed && podcast.hasEpisodes) return YES;
    return NO;
}

- (void)showSuggestions {
    if (!self.hasNothingLeft) {
        for (LWPodcastRow *row in _suggestions) [row removeFromSuperview];
        _suggestions = @[];
        return;
    }
    let podcasts = [NSMutableDictionary<NSString *, LWShelfPodcast *> new];
    let others = [NSMutableArray<LWShelfPodcast *> new];
    for (LWShelfPodcast *podcast in self.source.podcasts) {
        podcasts[podcast.identifier] = podcast;
        // Whoever is on air has a card already.
        if (!podcast.isSubscribed && podcast.broadcast == LWShelfBroadcastNone) [others addObject:podcast];
    }
    for (LWPodcastRow *row in _suggestions) row.podcast = podcasts[row.podcast.identifier] ?: row.podcast;
    if (_suggestions.count) return;

    let rows = [NSMutableArray<LWPodcastRow *> new];
    for (LWShelfPodcast *podcast in [LWShelfLists suggestionsAmong:others limit:kSuggestions]) {
        let row = [[LWPodcastRow alloc] initWithWidth:0 source:self.source compact:NO];
        row.podcast = podcast;
        @weakify(self);
        row.open = ^(NSString *identifier) { @strongify(self); [self openBook:identifier]; };
        [_scroll.documentView addSubview:row];
        [rows addObject:row];
    }
    _suggestions = rows;
}

- (void)sourceDidNoteListening:(NSNotification *)notification {
    LWEpisode *heard = notification.userInfo[LWShelfSourceEpisodeKey];
    let row = heard ? _rows[@(heard.number)] : nil;
    if (!row) return;

    let episode = row.episode;
    [episode takeListeningOf:heard];
    row.episode = episode;
}

/// Places a section of episodes and returns its lower edge.
- (CGFloat)placeEpisodes:(NSArray<LWEpisode *> *)episodes below:(NSTextField *)title top:(CGFloat)top isFirst:(BOOL)isFirst {
    let width = NSWidth(self.bounds) - 2 * LWSpineSheetMargin;
    var y = top + (isFirst ? 0 : LWShelfSectionGap);
    let start = y;
    for (LWEpisode *episode in episodes) {
        let row = _rows[@(episode.number)];
        if (!row) continue;
        if (y == start) y += LWShelfSectionHead - kRowLift;
        row.frame = NSMakeRect(LWSpineSheetMargin - LWEpisodeRowPadding, y, width + 2 * LWEpisodeRowPadding, LWEpisodeRowHeight);
        y += LWEpisodeRowHeight;
    }
    title.hidden = y == start;
    if (title.isHidden) return top;
    [title placeAtLeft:LWSpineSheetMargin top:start width:width];
    return y;
}

- (void)place {
    let width = NSWidth(self.bounds);
    if (width <= 0) return;

    let isWelcome = self.isWelcome;
    let top = isWelcome ? kWelcomeTop : LWSpineSheetTop;
    _scroll.frame = NSMakeRect(0, top, width, NSHeight(self.bounds) - top);
    let room = width - 2 * LWSpineSheetMargin;
    var y = 0.0;
    if (isWelcome) {
        y = [_words placeAtLeft:LWSpineSheetMargin top:0 width:room] + 18;
        var x = LWSpineSheetMargin;
        for (LWPillButton *pill in @[_done, _import, _browse]) {
            if (pill.isHidden) continue;
            let size = pill.intrinsicContentSize;
            if (x > LWSpineSheetMargin && x + size.width > width - LWSpineSheetMargin) {
                x = LWSpineSheetMargin;
                y += LWPillHeightLarge + 10;
            }
            pill.frame = NSMakeRect(x, y, size.width, size.height);
            x += size.width + 10;
        }
        y += LWPillHeightLarge + 38;
    }
    else y = 4;

    _section.hidden = !_onAir.count;
    let missing = [self supplyTextWhenUnreachable:NSLocalizedString(@"Playable cannot tell right now whether anybody is live.", @"Today without the server")];
    if (_onAir.count) {
        [_section placeAtLeft:LWSpineSheetMargin top:y width:room];
        y += LWShelfSectionHead;
        for (LWShelfPodcast *podcast in _onAir) {
            [_cards[podcast.identifier] setFrameOrigin:NSMakePoint(LWSpineSheetMargin, y)];
            y += LWLiveCardHeight + kCardGap;
        }
        y -= kCardGap;
    }
    NSString *notice = missing;
    if (_onAir.count) {
        // What is heard goes on without the server. Of everybody else nothing is known.
        notice = self.isCutOff ? missing : nil;
        if (notice) y += LWShelfSectionGap;
    }
    else if (self.source.supply == LWShelfSupplyReady && (isWelcome || (_latest && !_rows.count && !self.hasNothingLeft))) {
        // Without any episode the page would be empty.
        notice = NSLocalizedString(@"Nobody is live right now.", @"Today without a broadcast");
    }
    // Beside episodes one sentence is enough. A page without anything on it says more.
    let isEmpty = !_onAir.count && !isWelcome && !_rows.count && !self.hasNothingLeft;
    NSArray<NSString *> *words = isEmpty ? self.wordsWhenCutOff : nil;
    if (isEmpty && notice && self.source.supply == LWShelfSupplyReady) {
        words = @[@"waveform.slash", NSLocalizedString(@"Nobody is live right now", @"Today without a broadcast"),
                  NSLocalizedString(@"A podcast going on air shows up here.", @"Today without a broadcast, explanation")];
    }
    [self showEmptyPage:words in:NSMakeRect(0, top + y, width, NSHeight(self.bounds) - top - y)];
    if (!words) y = [self showNotice:notice top:y in:_scroll.documentView];

    var isFirst = !_onAir.count && !notice;
    y = [self placeEpisodes:_started below:_startedTitle top:y isFirst:isFirst];
    isFirst = isFirst && _startedTitle.isHidden;
    y = [self placeEpisodes:_latest below:_latestTitle top:y isFirst:isFirst];
    _nothingLeft.hidden = !self.hasNothingLeft;
    if (!_nothingLeft.isHidden) {
        if (!isFirst) y += LWShelfSectionGap;
        y = [_nothingLeft placeAtLeft:LWSpineSheetMargin top:y width:room];
        if (_suggestions.count) y += 14;
        for (LWPodcastRow *row in _suggestions) {
            row.frame = NSMakeRect(LWSpineSheetMargin - LWPodcastRowReach, y, room + 2 * LWPodcastRowReach, LWPodcastRowHeight);
            y += LWPodcastRowHeight;
        }
    }

    if (isWelcome) {
        y += LWShelfSectionGap;
        let button = _signIn.intrinsicContentSize;
        [_question placeAtLeft:LWSpineSheetMargin top:y + (button.height - 19) / 2 width:MIN(room - button.width - 10, ceil(_question.intrinsicContentSize.width))];
        _signIn.frame = NSMakeRect(NSMaxX(_question.frame) + 10, y, button.width, button.height);
        y += button.height;
    }
    _scroll.contentHeight = y + LWSpineSheetMargin;
}

- (void)watchLevels:(BOOL)isWanted {
    if (isWanted == (_levels != nil)) return;

    if (!isWanted) {
        [self.source stopWatchingLevels:_levels];
        _levels = nil;
        return;
    }
    @weakify(self);
    _levels = [self.source watchLevels:^(NSArray<NSNumber *> *bands) {
        @strongify(self);
        let identifier = self.source.listeningID;
        if (self && identifier) [self->_cards[identifier] showLevels:bands];
    }];
}

- (void)watchTime {
    let isNeeded = _onAir.count && self.isWatched;
    if (isNeeded == (_pulse != nil)) return;

    [_pulse invalidate];
    _pulse = nil;
    if (!isNeeded) return;

    @weakify(self);
    _pulse = [NSTimer scheduledTimerWithTimeInterval:kPulse repeats:YES block:^(NSTimer *timer) {
        @strongify(self);
        for (LWLiveCard *card in self->_cards.allValues) [card refresh];
    }];
    _pulse.tolerance = 2;
}

- (void)viewDidMoveToWindow {
    [super viewDidMoveToWindow];
    if (self.window) return;
    [self watchTime];
    [self watchLevels:NO];
    // Outside of a window the bars lose their motion. The refresh on the way back wakes them again.
    for (LWLiveCard *card in _cards.allValues) card.awake = NO;
}

@end
