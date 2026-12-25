//
//  LWTodaySheet.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWTodaySheet.h"
#import "LWLiveCard.h"
#import "LWPillButton.h"
#import "LWShelfLists.h"
#import "LWShelfWords.h"
#import "Macros.h"
#import "NSColor+Shelf.h"
#import "NSTextField+Shelf.h"

static const CGFloat kCardGap = 10;
/// The first section begins this far above the room below the heading would, because its title is lower than its line.
static const CGFloat kWelcomeTop = 93;
/// How often the lengths of the broadcasts are counted anew, in seconds.
static const NSTimeInterval kPulse = 10;

@implementation LWTodaySheet {
    LWShelfScrollView *_scroll;
    NSTextField *_section, *_words, *_question;
    LWPillButton *_done, *_import, *_browse, *_signIn;
    NSMutableDictionary<NSString *, LWLiveCard *> *_cards;
    NSArray<LWShelfPodcast *> *_onAir;
    id _levels;
    NSTimer *_pulse;
}

- (instancetype)initWithShelf:(LWShelfView *)shelf source:(id<LWShelfSource>)source {
    if (!(self = [super initWithShelf:shelf source:source])) return nil;

    _cards = NSMutableDictionary.new;
    _onAir = @[];
    _scroll = [LWShelfScrollView new];
    [self addSubview:_scroll];
    let page = _scroll.documentView;
    _section = [NSTextField shelfLabelWithSize:17 weight:NSFontWeightSemibold color:NSColor.shelfTextColor];
    _words = [NSTextField shelfTextWithSize:17 color:NSColor.shelfTextColor];
    _words.stringValue = NSLocalizedString(@"A few suggestions stand on the right. The plus takes them into your shelf. Or simply type a name.", @"First start");
    _question = [NSTextField shelfLabelWithSize:15 weight:NSFontWeightRegular color:NSColor.shelfSecondaryTextColor];
    _question.stringValue = NSLocalizedString(@"Do you have an account already?", @"First start");
    for (NSView *view in @[_words, _section, _question]) [page addSubview:view];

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
    _section.stringValue = isWelcome ? NSLocalizedString(@"Or listen right away, this is live now", @"First start") : NSLocalizedString(@"Live now", @"Section of today");

    let count = [LWShelfLists subscriptionsAmong:self.source.podcasts].count;
    _done.title = [NSString stringWithFormat:NSLocalizedString(@"Done, %ld in the shelf", @"First start"), (long)count];
    _done.hidden = !isWelcome || !count;
    _import.fillColor = count ? nil : NSColor.shelfTextColor;
    _import.letteringColor = count ? nil : NSColor.shelfPaperColor;
    _import.hidden = _browse.hidden = _words.hidden = _question.hidden = _signIn.hidden = !isWelcome;

    _onAir = [LWShelfLists podcastsOnAirAmong:self.source.podcasts];
    let identifiers = [NSSet setWithArray:[_onAir valueForKey:@"identifier"]];
    for (NSString *identifier in _cards.allKeys) if (![identifiers containsObject:identifier]) {
        [_cards[identifier] removeFromSuperview];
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
        }
        card.listening = [podcast.identifier isEqualToString:listeningID];
        card.awake = self.isAwake;
        card.podcast = podcast;
    }
    [self watchLevels:self.isAwake && listeningID && _cards[listeningID]];
    [self watchTime];
    [self place];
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
    else if (self.source.supply == LWShelfSupplyReady) notice = NSLocalizedString(@"Nobody is live right now.", @"Today without a broadcast");
    y = [self showNotice:notice top:y in:_scroll.documentView];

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
