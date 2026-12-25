//
//  LWEpisodesPage.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWEpisodesPage.h"
#import "LWAppLanguage.h"
#import "LWChoiceControl.h"
#import "LWEpisodeList.h"
#import "LWEpisodeWords.h"
#import "LWShelfLettering.h"
#import "Macros.h"
#import "NSColor+Shelf.h"
#import "NSTextField+Shelf.h"

/// The room between the edge of the sheet and its letters.
static const CGFloat kSide = 18;
static const CGFloat kFiltersTop = 10, kListGap = 8;
/// The years: their room at the right, how high one is and how far it is from the edge.
static const CGFloat kYearsWidth = 54, kYearHeight = 28, kYearRight = 6;

/// A year beside the list.
@interface LWEpisodeYear : LWShelfControl
@property (nonatomic) NSInteger year;
@property (nonatomic, getter=isCurrent) BOOL current;
@end

@implementation LWEpisodeYear

- (void)setCurrent:(BOOL)current {
    if (current == _current) return;
    _current = current;
    self.accessibilityValueDescription = current ? NSLocalizedString(@"Reading Here", @"VoiceOver value of a year beside the episodes") : nil;
    [self redraw];
}

- (void)drawRect:(NSRect)dirtyRect {
    let isStrong = self.isCurrent || self.isLit;
    let word = [[LWShelfLettering alloc] initWithText:@(self.year).stringValue
                                                 font:[NSFont monospacedDigitSystemFontOfSize:12.5 weight:self.isCurrent ? NSFontWeightBold : NSFontWeightRegular]
                                                limit:NSWidth(self.bounds)];
    [word drawAtLeft:(NSWidth(self.bounds) - word.width) / 2 middle:NSMidY(self.bounds)
               color:isStrong ? NSColor.shelfTextColor : NSColor.shelfSecondaryTextColor];
}

@end

@implementation LWEpisodesPage {
    LWEpisodeList *_list;
    LWChoiceControl *_filters;
    NSTextField *_stale, *_message;
    /// Every year with an episode, the latest first, and the controls for those there is room for.
    NSArray<NSNumber *> *_years;
    NSArray<LWEpisodeYear *> *_yearControls;
}

- (instancetype)initWithName:(NSString *)name {
    if (!(self = [super initWithFrame:NSZeroRect])) return nil;

    self.wantsLayer = YES;
    _shownEpisodes = @[];
    _years = @[];
    _yearControls = @[];
    _stale = [NSTextField shelfLabelWithSize:12.5 weight:NSFontWeightRegular color:NSColor.shelfSecondaryTextColor];
    _message = [NSTextField shelfTextWithSize:15 color:NSColor.shelfTextColor];
    _list = [[LWEpisodeList alloc] initWithName:[NSString stringWithFormat:NSLocalizedString(@"Episodes of %@", @"VoiceOver name of a list"), name]];
    @weakify(self);
    _list.choose = ^(LWEpisode *episode) { @strongify(self); if (self.choose) self.choose(episode, NO); };
    _list.play = ^(LWEpisode *episode) { @strongify(self); if (self.play) self.play(episode); };
    _list.step = ^(NSInteger step) { @strongify(self); [self stepBy:step]; };
    _list.didScroll = ^{ @strongify(self); [self markYear]; };
    for (NSView *view in @[_stale, _message, _list]) [self addSubview:view];
    [self translate];
    return self;
}

- (BOOL)isFlipped { return YES; }

// MARK: - What is shown

- (void)translate {
    let count = self.episodes ? [LWAppLanguage textOfNumber:@(self.episodes.count) style:NSNumberFormatterDecimalStyle] : @"";
    NSString *all = [[NSString stringWithFormat:NSLocalizedString(@"All %@", @"Filter of the episodes, with their number"), count] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    let filters = [[LWChoiceControl alloc] initWithName:NSLocalizedString(@"Show", @"VoiceOver name of the filters of the episodes")
                                                options:@[all, NSLocalizedString(@"Unheard", @"Filter of the episodes"), NSLocalizedString(@"Started", @"Filter of the episodes")]];
    filters.hints = @[
        NSLocalizedString(@"Every episode of this podcast", @"Tooltip of a filter"), NSLocalizedString(@"Only episodes you have not heard yet", @"Tooltip of a filter"),
        NSLocalizedString(@"Only episodes you have started", @"Tooltip of a filter")
    ];
    filters.underlined = YES;
    filters.chosenIndex = self.filter;
    @weakify(self);
    filters.choose = ^(NSInteger index) { @strongify(self); self.filter = index; };
    // Whoever holds the focus in the old one finds it in the new one.
    let owner = self.window.firstResponder;
    let focused = [owner isKindOfClass:NSView.class] ? [_filters.subviews indexOfObjectIdenticalTo:(NSView *)owner] : NSNotFound;
    [_filters removeFromSuperview];
    _filters = filters;
    [self addSubview:filters positioned:NSWindowBelow relativeTo:nil];
    if (focused != NSNotFound) [self.window makeFirstResponder:filters.subviews[focused]];
    [self showStale];
    [self showMessage];
    [_list refresh];
    [self place];
}

- (void)setEpisodes:(NSArray<LWEpisode *> *)episodes {
    let count = _episodes ? (NSInteger)_episodes.count : -1;
    _episodes = [episodes copy];
    [self findYears];
    [self filterKeeping:YES];
    if (count != (_episodes ? (NSInteger)_episodes.count : -1)) [self translate];
}

- (void)setFilter:(NSInteger)filter {
    _filter = filter;
    _filters.chosenIndex = filter;
    [self filterKeeping:NO];
    [_list showFrom:0];
}

- (BOOL)passes:(LWEpisode *)episode {
    switch (self.filter) {
        case 1: return !episode.isHeard;
        case 2: return episode.position > 0;
        default: return YES;
    }
}

- (void)filterKeeping:(BOOL)keeps {
    let kept = [NSSet setWithArray:keeps ? [self.shownEpisodes valueForKey:@"number"] : @[]];
    let shown = [NSMutableArray<LWEpisode *> new];
    for (LWEpisode *episode in self.episodes) if ([self passes:episode] || [kept containsObject:@(episode.number)]) [shown addObject:episode];
    _shownEpisodes = shown;
    _list.items = shown;
    [self showMessage];
    [self markYear];
}

- (void)showMessage {
    var text = @"";
    if (self.episodes && !self.shownEpisodes.count) {
        text = !self.episodes.count ? NSLocalizedString(@"There are no episodes yet.", @"In place of the episodes of a podcast")
             : self.filter == 1     ? NSLocalizedString(@"You've heard everything.", @"In place of the episodes")
                                    : NSLocalizedString(@"You haven't started any episode.", @"In place of the episodes of a podcast");
    }
    _message.stringValue = text;
    _message.hidden = !text.length;
}

- (void)setStaleSince:(NSDate *)staleSince {
    if (staleSince == _staleSince || [staleSince isEqual:_staleSince]) return;
    _staleSince = [staleSince copy];
    [self showStale];
    [self place];
}

- (void)showStale {
    _stale.hidden = !self.staleSince;
    if (self.staleSince) _stale.stringValue = [NSString stringWithFormat:NSLocalizedString(@"Last updated on %@", @"Above the episodes of a podcast whose feed fails"), [LWEpisodeWords longTextOfDate:self.staleSince]];
}

- (int64_t)chosen { return _list.chosen; }
- (void)setChosen:(int64_t)chosen { _list.chosen = chosen; }
- (int64_t)playing { return _list.playing; }
- (void)setPlaying:(int64_t)playing { _list.playing = playing; }
- (BOOL)isPale { return _list.isPale; }
- (void)setPale:(BOOL)pale { _list.pale = pale; }
- (void)setGround:(NSColor *)ground ink:(NSColor *)ink { [_list setGround:ground ink:ink]; }

- (void)noteListeningTo:(LWEpisode *)episode {
    for (LWEpisode *known in self.episodes) {
        if (known.number != episode.number) continue;
        [known takeListeningOf:episode];
        [_list refresh];
        return;
    }
}

// MARK: - Years

/// The year of every episode. One without a date counts to the one before it.
- (NSInteger)yearOf:(LWEpisode *)episode {
    return episode.date ? [NSCalendar.currentCalendar component:NSCalendarUnitYear fromDate:episode.date] : 0;
}

- (void)findYears {
    let years = [NSMutableOrderedSet<NSNumber *> new];
    for (LWEpisode *episode in self.episodes) if (episode.date) [years addObject:@([self yearOf:episode])];
    [years sortUsingComparator:^(NSNumber *one, NSNumber *other) { return [other compare:one]; }];
    let found = years.count > 1 ? years.array : @[];
    if ([found isEqualToArray:_years]) return;
    _years = found;
    [self place];
}

/// Shows as many years as there is room for. In between some are left out, but never the first and the last one.
- (void)showYearsFrom:(CGFloat)top {
    let room = (NSUInteger)MAX(2, floor((NSHeight(self.bounds) - top - kSide) / kYearHeight));
    let count = MIN(room, _years.count);
    let controls = [NSMutableArray<LWEpisodeYear *> new];
    for (NSUInteger i = 0; i < count; i++) {
        let year = _years[count < 2 ? 0 : (NSUInteger)lround((double)i * (_years.count - 1) / (count - 1))].integerValue;
        let old = i < _yearControls.count ? _yearControls[i] : nil;
        let control = old ?: [[LWEpisodeYear alloc] initWithFrame:NSZeroRect];
        if (!old) [self addSubview:control];
        control.frame = NSMakeRect(NSWidth(self.bounds) - kYearRight - (kYearsWidth - 2 * kYearRight), top + (LWEpisodeRowHeight - 2 * kYearHeight) / 2 - 2 + i * kYearHeight, kYearsWidth - 2 * kYearRight, kYearHeight);
        control.year = year;
        control.needsDisplay = YES;
        control.accessibilityLabel = @(year).stringValue;
        @weakify(self);
        control.action = ^{ @strongify(self); [self goToYear:year]; };
        [controls addObject:control];
    }
    for (NSUInteger i = count; i < _yearControls.count; i++) [_yearControls[i] removeFromSuperview];
    _yearControls = controls;
    [self markYear];
}

- (void)goToYear:(NSInteger)year {
    let index = [self.shownEpisodes indexOfObjectPassingTest:^BOOL(LWEpisode *episode, NSUInteger i, BOOL *stop) { return episode.date && [self yearOf:episode] <= year; }];
    if (index != NSNotFound) [_list scrollToIndex:index];
}

- (void)markYear {
    if (!_yearControls.count) return;

    var index = _list.topIndex;
    var year = 0L;
    while (index != NSNotFound && index < self.shownEpisodes.count && !(year = [self yearOf:self.shownEpisodes[index]])) index = index ? index - 1 : NSNotFound;
    // A year that was left out counts to the next later one that is there.
    LWEpisodeYear *current = nil;
    for (LWEpisodeYear *control in _yearControls) if (year && control.year >= year) current = control;
    for (LWEpisodeYear *control in _yearControls) control.current = control == current;
}

// MARK: - Places

- (void)setFrameSize:(NSSize)size {
    let isNew = !NSEqualSizes(size, self.frame.size);
    [super setFrameSize:size];
    if (isNew) [self place];
}

- (void)place {
    let width = NSWidth(self.bounds), height = NSHeight(self.bounds);
    if (width <= 0 || height <= 0) return;

    let room = width - 2 * kSide;
    _filters.frame = NSMakeRect(kSide - LWChoiceReach, kFiltersTop, MIN(room + 2 * LWChoiceReach, _filters.intrinsicContentSize.width), [_filters heightForWidth:room + 2 * LWChoiceReach]);
    var top = NSMaxY(_filters.frame) + kListGap;
    if (self.staleSince) top = [_stale placeAtLeft:kSide top:top width:room] + kListGap / 2;
    let left = kSide - LWEpisodeRowPadding;
    _list.frame = NSMakeRect(left, top, width - left - (_years.count ? kYearsWidth : left), MAX(0, height - top));
    [_message placeAtLeft:kSide top:top + kListGap width:room];
    [self showYearsFrom:top];
}

// MARK: - Keyboard

- (void)stepBy:(NSInteger)step {
    let count = (NSInteger)self.shownEpisodes.count;
    if (!count) return;

    let known = [_list indexOfEpisode:self.chosen];
    let next = known != NSNotFound ? (NSInteger)known + step : (NSInteger)MIN(_list.topIndex, (NSUInteger)count - 1);
    if (next < 0 || next >= count) return;
    if (self.choose) self.choose(self.shownEpisodes[(NSUInteger)next], YES);
    [_list focusEpisodeAt:(NSUInteger)next];
}

- (BOOL)playChosen {
    let index = [_list indexOfEpisode:self.chosen];
    if (index == NSNotFound || !self.play) return NO;
    self.play(self.shownEpisodes[index]);
    return YES;
}

- (void)focusEpisode:(int64_t)number {
    let index = [_list indexOfEpisode:number];
    if (index != NSNotFound) [_list focusEpisodeAt:index];
}

@end
