//
//  LWShelfPlayerFace.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWShelfPlayerFace.h"
#import "LWEpisode.h"
#import "LWPillButton.h"
#import "LWPlayerAnalyzer.h"
#import "LWPlayerBand.h"
#import "LWShelfLayout.h"
#import "LWShelfLettering.h"
#import "LWShelfMotion.h"
#import "LWShelfPictures.h"
#import "LWShelfPlayerWords.h"
#import "Macros.h"

const CGFloat LWSmallCoverEdge = 76;

static const CGFloat kButtonEdge = 64;
/// How far beside the band a click still counts.
static const CGFloat kBandReach = 8;
/// The edge of the buttons for the two steps, and the room between them.
static const CGFloat kSkipButton = 44, kSkipSign = 30, kSkipGap = 8;
static const CGFloat kSmallMargin = 14, kSmallBandGap = 16, kSmallTextMargin = 3;
static const CGFloat kLargeMargin = 34, kGreatestCover = 452;
/// The room for the controls below the large cover and their margins, without the analyzer.
static const CGFloat kControlsHeight = 326;
/// The analyzer, the room above it and the little that is left between its bars and the band.
static const CGFloat kAnalyzerHeight = 48, kAnalyzerTop = 18, kAnalyzerBottom = 4;
static const CGFloat kRowTop = 24, kRowGap = 18, kBandTop = 22, kBandBottom = 8, kPagesTop = 24, kPagesGap = 6;
/// The weight 720 of San Francisco.
static const NSFontWeight kTitleWeight = 0.43;
static const CGFloat kFaint = 0.13;

/// Text that is only shown. It gets its color with the podcast.
static NSTextField *Label(NSFont *font, NSInteger lines) {
    let label = [NSTextField wrappingLabelWithString:@""];
    label.selectable = NO;
    label.font = font;
    label.maximumNumberOfLines = lines;
    label.cell.truncatesLastVisibleLine = YES;
    return label;
}

/// The height a label needs. A label keeps 2 points on both sides of its text.
static CGFloat HeightOf(NSTextField *label, CGFloat width) {
    return label.stringValue.length ? ceil([label sizeThatFits:NSMakeSize(width, CGFLOAT_MAX)].height) : 0;
}

/// The narrowest width in which a label needs no more lines than in the given one. The lines then come out about
/// equally long, and no word is left alone in the last one.
static CGFloat BalancedWidthOf(NSTextField *label, CGFloat width) {
    let height = HeightOf(label, width);
    var word = 0.0;
    for (NSString *part in [label.stringValue componentsSeparatedByString:@" "]) {
        word = MAX(word, ceil([part sizeWithAttributes:@{NSFontAttributeName: label.font}].width) + 4);
    }
    var best = width;
    while (best - 1 >= word && HeightOf(label, best - 1) <= height) best--;
    return best;
}

@implementation LWShelfPlayerFace {
    @protected
    NSTextField *_live;
}

- (instancetype)initWithPlayer:(LWShelfPlayer *)player { return [self initWithPlayer:player verticalBand:NO]; }

- (instancetype)initWithPlayer:(LWShelfPlayer *)player verticalBand:(BOOL)isVertical {
    if (!(self = [super initWithFrame:NSZeroRect])) return nil;

    _player = player;
    _ground = NSColor.blackColor;
    _ink = NSColor.whiteColor;
    self.wantsLayer = YES;

    @weakify(self);
    _cover = LWShelfHotspot.new;
    [self addSubview:_cover];

    _live = Label([NSFont systemFontOfSize:14 weight:LWShelfStrongWeight], 1);
    [self addSubview:_live];
    _status = Label([NSFont monospacedDigitSystemFontOfSize:15 weight:NSFontWeightRegular], 0);
    [self addSubview:_status];

    _button = [[LWPillButton alloc] initWithTitle:@"" height:kButtonEdge];
    _button.action = ^{ @strongify(self); [self.player toggleSound]; };
    [self addSubview:_button];
    _retry = [[LWPillButton alloc] initWithTitle:LWShelfPlayerWords.tryAgain height:LWPillHeight];
    _retry.action = _button.action;
    [self addSubview:_retry];
    _band = [[LWPlayerBand alloc] initWithPlayer:player vertical:isVertical];
    [self addSubview:_band];
    return self;
}

- (BOOL)isFlipped { return YES; }

- (void)setFrameSize:(NSSize)size {
    [super setFrameSize:size];
    self.needsLayout = YES;
}

- (void)setGround:(NSColor *)ground ink:(NSColor *)ink {
    _ground = ground;
    _ink = ink;
    for (LWPillButton *button in @[_button, _retry]) {
        button.fillColor = ink;
        button.letteringColor = ground;
    }
    _live.textColor = _status.textColor = ink;
    _band.ink = ink;
}

- (void)refresh {
    let state = self.player.state;
    let offersPause = self.player.offersPause;
    _button.icon = [self iconOf:offersPause ? LWShelfSignPause : LWShelfSignPlay];
    _button.accessibilityLabel = [LWShelfPlayerWords labelOfButton:self.player];
    _button.enabled = state.canPlay;
    _retry.hidden = state.sound != LWShelfPlayerSoundMissing;
    [self refreshTime];
    self.needsLayout = YES;
}

- (NSImage *)iconOf:(LWShelfSign)sign {
    let scale = self.window.backingScaleFactor ?: 2;
    id picture = [LWShelfPictures sign:sign color:NSColor.blackColor scale:scale];
    return [[NSImage alloc] initWithCGImage:(__bridge CGImageRef)picture size:[LWShelfPictures sizeOfPicture:picture scale:scale]];
}

- (void)refreshTime { [self.band refresh]; }

@end

// MARK: -

@implementation LWSmallPlayer

- (instancetype)initWithPlayer:(LWShelfPlayer *)player {
    if (!(self = [super initWithPlayer:player verticalBand:YES])) return nil;

    self.cover.accessibilityLabel = NSLocalizedString(@"Open player", @"VoiceOver label of the cover in the player");
    _live.stringValue = NSLocalizedString(@"Live", @"");
    _live.alignment = self.status.alignment = NSTextAlignmentCenter;
    self.status.font = [NSFont monospacedDigitSystemFontOfSize:13 weight:NSFontWeightMedium];
    return self;
}

- (void)refresh {
    [super refresh];
    // Where something is wrong, that is all there is to say.
    let isBroken = self.player.state.sound >= LWShelfPlayerSoundReconnecting;
    _live.hidden = isBroken || self.player.episode;
    self.button.hidden = !self.retry.isHidden;
}

- (void)refreshTime {
    [super refreshTime];
    self.status.stringValue = [LWShelfPlayerWords messageOfPlayer:self.player] ?: [LWShelfPlayerWords textOfTime:self.player.heardTime];
}

- (void)layout {
    [super layout];
    let width = NSWidth(self.bounds), height = NSHeight(self.bounds);
    self.cover.frame = NSMakeRect((width - LWSmallCoverEdge) / 2, kSmallMargin, LWSmallCoverEdge, LWSmallCoverEdge);
    self.button.frame = NSMakeRect((width - kButtonEdge) / 2, height - kSmallMargin - kButtonEdge, kButtonEdge, kButtonEdge);
    let retry = MIN(self.retry.intrinsicContentSize.width, width - 2 * kSmallTextMargin);
    self.retry.frame = NSMakeRect((width - retry) / 2, NSMidY(self.button.frame) - LWPillHeight / 2, retry, LWPillHeight);

    let text = width - 2 * kSmallTextMargin;
    let status = HeightOf(self.status, text), live = _live.isHidden ? 0 : HeightOf(_live, text);
    let top = NSMinY(self.button.frame) - kSmallMargin - status - live;
    _live.frame = NSMakeRect(kSmallTextMargin, top, text, live);
    let balanced = BalancedWidthOf(self.status, text);
    self.status.frame = NSMakeRect((width - balanced) / 2, top + live, balanced, status);
    let band = kSmallMargin + LWSmallCoverEdge + kSmallBandGap;
    let reach = LWPlayerBandThickness + 2 * kBandReach;
    self.band.frame = NSMakeRect((width - reach) / 2, band, reach, MAX(0, top - kSmallBandGap - band));
}

@end

// MARK: -

@implementation LWLargePlayer {
    NSTextField *_title;
}

- (CGFloat)controlsTop {
    [self layoutSubtreeIfNeeded];
    return MIN(NSMinY(self.button.frame), NSMinY(_title.frame)) - kRowTop;
}

- (instancetype)initWithPlayer:(LWShelfPlayer *)player {
    if (!(self = [super initWithPlayer:player])) return nil;

    self.cover.accessibilityLabel = NSLocalizedString(@"Close player", @"VoiceOver label of the cover in the player");
    _showsBars = YES;
    _title = Label([NSFont systemFontOfSize:27 weight:kTitleWeight], 2);
    [self addSubview:_title positioned:NSWindowBelow relativeTo:_live];
    let note = [NSFont monospacedDigitSystemFontOfSize:13.5 weight:NSFontWeightMedium];
    _leftNote = _live;
    _leftNote.font = note;
    _middleNote = Label(note, 1);
    _middleNote.alignment = NSTextAlignmentCenter;
    [self addSubview:_middleNote];
    _rightNote = Label(note, 1);
    _rightNote.alignment = NSTextAlignmentRight;
    [self addSubview:_rightNote];

    // Where both can be pressed, the band wins.
    _analyzer = LWPlayerAnalyzer.new;
    [self addSubview:_analyzer positioned:NSWindowBelow relativeTo:self.band];

    @weakify(self);
    _backButton = [[LWPillButton alloc] initWithTitle:@"" height:kSkipButton];
    _backButton.accessibilityLabel = LWShelfPlayerWords.skipBack;
    _backButton.action = ^{ @strongify(self); [self.player skipBack]; };
    [self addSubview:_backButton positioned:NSWindowBelow relativeTo:_analyzer];
    _aheadButton = [[LWPillButton alloc] initWithTitle:@"" height:kSkipButton];
    _aheadButton.accessibilityLabel = LWShelfPlayerWords.skipAhead;
    _aheadButton.action = ^{ @strongify(self); [self.player skipAhead]; };
    [self addSubview:_aheadButton positioned:NSWindowBelow relativeTo:_analyzer];
    _chaptersButton = [[LWPillButton alloc] initWithTitle:LWShelfPlayerWords.chaptersPage height:LWPillHeightLarge];
    _chaptersButton.action = ^{ @strongify(self); [self.player togglePage:LWShelfPlayerPageChapters]; };
    [self addSubview:_chaptersButton];
    _soundButton = [[LWPillButton alloc] initWithTitle:LWShelfPlayerWords.soundPage height:LWPillHeightLarge];
    _soundButton.action = ^{ @strongify(self); [self.player togglePage:LWShelfPlayerPageSound]; };
    [self addSubview:_soundButton];
    _stopButton = [[LWPillButton alloc] initWithTitle:NSLocalizedString(@"Stop", @"") height:LWPillHeightLarge];
    _stopButton.action = ^{ @strongify(self); [self.player stop]; };
    [self addSubview:_stopButton];
    return self;
}

- (void)setGround:(NSColor *)ground ink:(NSColor *)ink {
    [super setGround:ground ink:ink];
    _title.textColor = _middleNote.textColor = _rightNote.textColor = ink;
    for (LWPillButton *button in @[_backButton, _aheadButton]) {
        button.fillColor = NSColor.clearColor;
        button.letteringColor = ink;
    }
    _analyzer.ink = ink;
    [self colorPages];
}

/// The open page is filled, all others are pale.
- (void)colorPages {
    let state = self.player.state;
    let pale = [self.ink colorWithAlphaComponent:kFaint];
    for (LWPillButton *button in @[_chaptersButton, _soundButton]) {
        let page = button == _soundButton ? LWShelfPlayerPageSound : LWShelfPlayerPageChapters;
        let isOpen = state.form == LWShelfPlayerFormPage && state.page == page;
        button.fillColor = isOpen ? self.ink : pale;
        button.letteringColor = isOpen ? self.ground : self.ink;
        button.accessibilityExpanded = isOpen;
    }
    _stopButton.fillColor = pale;
    _stopButton.letteringColor = self.ink;
}

- (void)refresh {
    [super refresh];
    let title = NSMutableParagraphStyle.new;
    title.lineHeightMultiple = 0.92;
    title.lineBreakMode = NSLineBreakByWordWrapping;
    _title.attributedStringValue = [[NSAttributedString alloc] initWithString:self.player.episode.title ?: self.player.name ?: @"" attributes:@{
        NSFontAttributeName: _title.font, NSKernAttributeName: @(-0.7), NSForegroundColorAttributeName: self.ink, NSParagraphStyleAttributeName: title
    }];
    let isEpisode = self.player.episode != nil;
    _backButton.hidden = _aheadButton.hidden = !isEpisode || !self.retry.isHidden;
    _backButton.icon = [self iconOf:LWShelfSignSkipBack];
    _aheadButton.icon = [self iconOf:LWShelfSignSkipAhead];
    _chaptersButton.hidden = !self.player.chapters.count;
    [self colorPages];
}

- (void)refreshTime {
    [super refreshTime];
    let player = self.player;
    self.status.stringValue = [LWShelfPlayerWords lineOfPlayer:player];
    let chapter = player.chapterIndex;
    let isOver = player.state.sound == LWShelfPlayerSoundEnded;
    _leftNote.stringValue = player.episode ? [LWShelfPlayerWords textOfTime:player.heardTime] : isOver ? @"" : NSLocalizedString(@"Live", @"");
    _middleNote.stringValue = chapter == NSNotFound ? @"" : player.chapters[chapter].title;
    _rightNote.stringValue = player.episode ? [LWShelfPlayerWords restOfPlayer:player] : isOver ? @"" : [LWShelfPlayerWords textOfListeners:player.listenerCount];
}

- (void)setShowsBars:(BOOL)showsBars {
    if (showsBars == _showsBars) return;
    _showsBars = showsBars;
    _analyzer.hidden = !showsBars;
    self.needsLayout = YES;
}

- (void)setGivesCoverPlaceAway:(BOOL)givesAway {
    _givesCoverPlaceAway = givesAway;
    self.cover.hidden = givesAway;
    self.needsLayout = YES;
}

- (CGRect)coverPlace {
    if (self.givesCoverPlaceAway) return CGRectZero;

    let edge = [self coverEdgeInHeight:NSHeight(self.bounds)];
    return CGRectMake(round((NSWidth(self.bounds) - edge) / 2), kLargeMargin, edge, edge);
}

- (CGFloat)coverEdgeInHeight:(CGFloat)height {
    return MAX(LWSmallCoverEdge, MIN(kGreatestCover, height - kControlsHeight - (self.bandTop - kBandTop) - kLargeMargin));
}

/// The room between the row with the title and the band. The analyzer stands in it.
- (CGFloat)bandTop { return self.showsBars ? kAnalyzerTop + kAnalyzerHeight + kAnalyzerBottom : kBandTop; }

- (void)layout {
    [super layout];
    let width = NSWidth(self.bounds) - 2 * kLargeMargin, right = kLargeMargin + width;
    let place = self.coverPlace;
    self.cover.frame = place;

    let retry = self.retry.intrinsicContentSize.width;
    let left = kLargeMargin + kButtonEdge + kRowGap;
    let beside = !self.retry.isHidden ? retry : self.player.episode ? 2 * kSkipButton + kSkipGap : 0;
    // A label begins 2 points before its text.
    let room = right - left - (beside > 0 ? beside + kRowGap : 0) + 4;
    let title = HeightOf(_title, room), status = HeightOf(self.status, room);
    let row = MAX(kButtonEdge, title + 2 + status);
    let notes = ceil(_leftNote.font.ascender - _leftNote.font.descender + _leftNote.font.leading);
    let below = row + self.bandTop + LWPlayerBandThickness + kBandBottom + notes + kPagesTop + LWPillHeightLarge;
    let top = self.givesCoverPlaceAway ? NSHeight(self.bounds) - kLargeMargin - below : CGRectGetMaxY(place) + kRowTop;

    [self layoutRowAt:top + row / 2 title:NSMakeSize(room, title) status:status];
    let band = top + row + self.bandTop;
    self.band.frame = NSMakeRect(kLargeMargin, band - kBandReach, width, LWPlayerBandThickness + 2 * kBandReach);
    _analyzer.frame = NSMakeRect(kLargeMargin, band - kAnalyzerBottom - kAnalyzerHeight, width, kAnalyzerHeight);
    let words = band + LWPlayerBandThickness + kBandBottom;
    [self layoutNotes:NSMakeRect(kLargeMargin - 2, words, width + 4, notes)];
    [self layoutPagesAt:words + notes + kPagesTop];
}

/// The button, what is played, and beside it whatever fits the moment.
- (void)layoutRowAt:(CGFloat)middle title:(NSSize)title status:(CGFloat)status {
    let left = kLargeMargin + kButtonEdge + kRowGap, right = NSWidth(self.bounds) - kLargeMargin;
    self.button.frame = NSMakeRect(kLargeMargin, round(middle - kButtonEdge / 2), kButtonEdge, kButtonEdge);
    let text = round(middle - (title.height + 2 + status) / 2);
    _title.frame = NSMakeRect(left - 2, text, title.width, title.height);
    self.status.frame = NSMakeRect(left - 2, text + title.height + 2, title.width, status);
    let retry = self.retry.intrinsicContentSize.width;
    self.retry.frame = NSMakeRect(right - retry, round(middle - LWPillHeight / 2), retry, LWPillHeight);
    // The signs, not their round ground, end where the band ends.
    _aheadButton.frame = NSMakeRect(right - kSkipButton + (kSkipButton - kSkipSign) / 2, round(middle - kSkipButton / 2), kSkipButton, kSkipButton);
    _backButton.frame = NSOffsetRect(_aheadButton.frame, -kSkipButton - kSkipGap, 0);
}

/// Each has its own share, so the time that goes on moves nothing.
- (void)layoutNotes:(NSRect)line {
    let share = round(NSWidth(line) / 4);
    _leftNote.frame = NSMakeRect(NSMinX(line), NSMinY(line), share, NSHeight(line));
    _middleNote.frame = NSMakeRect(NSMinX(line) + share, NSMinY(line), NSWidth(line) - 2 * share, NSHeight(line));
    // A broadcast has nothing in the middle, and its listeners need more room.
    let right = self.player.episode ? share : NSWidth(line) - share;
    _rightNote.frame = NSMakeRect(NSMaxX(line) - right, NSMinY(line), right, NSHeight(line));
}

/// All pages that there are, equally wide.
- (void)layoutPagesAt:(CGFloat)top {
    let buttons = [NSMutableArray<LWPillButton *> new];
    for (LWPillButton *button in @[_chaptersButton, _soundButton, _stopButton]) if (!button.isHidden) [buttons addObject:button];
    let width = (NSWidth(self.bounds) - 2 * kLargeMargin - kPagesGap * (buttons.count - 1)) / buttons.count;
    for (NSUInteger i = 0; i < buttons.count; i++) buttons[i].frame = NSMakeRect(kLargeMargin + i * (width + kPagesGap), top, width, LWPillHeightLarge);
}

@end
