//
//  LWShelfPlayerFace.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWShelfPlayerFace.h"
#import "LWEpisode.h"
#import "LWPillButton.h"
#import "LWPlayerAnalyzer.h"
#import "LWPlayerBand.h"
#import "LWPlayerKey.h"
#import "LWShelfLayout.h"
#import "LWShelfLettering.h"
#import "LWShelfMotion.h"
#import "LWShelfPlayerWords.h"
#import "LWScrollingLabel.h"
#import "Macros.h"
#import "NSTextField+Tools.h"

const CGFloat LWSmallCoverEdge = 76;

static const CGFloat kButtonEdge = 64;
/// How far beside the band a click still counts.
static const CGFloat kBandReach = 11;
/// The size of the signs, and how high the buttons of the large player are.
static const CGFloat kSign = 23, kKeyHeight = 52;
static const CGFloat kSmallMargin = 14, kSmallBandGap = 16, kSmallTextMargin = 3;
static const CGFloat kLargeMargin = 34, kGreatestCover = 452;
/// The room for the controls below the large cover and their margins, without the analyzer.
static const CGFloat kControlsHeight = 302;
/// The analyzer, the room above it and the little that is left between its bars and the band.
static const CGFloat kAnalyzerHeight = 48, kAnalyzerTop = 18, kAnalyzerBottom = 4;
static const CGFloat kRowTop = 24, kRowGap = 18, kBandTop = 22, kBandBottom = 8, kKeysTop = 24, kKeyGap = 6;
/// The weight 720 of San Francisco.
static const NSFontWeight kTitleWeight = 0.43;
static const CGFloat kFaint = 0.13;
/// How much of its ink the small player gets below the pointer and below a press.
static const float kLitByPointer = 0.06F, kLitByPress = 0.12F;

/// Text that is only shown. It gets its color with the podcast.
static NSTextField *Label(NSFont *font, NSInteger lines) {
    let label = [NSTextField wrappingLabelWithString:@""];
    label.selectable = NO;
    label.font = font;
    label.maximumNumberOfLines = lines;
    label.cell.truncatesLastVisibleLine = YES;
    return label;
}

/// A symbol whose lesser parts are paler. The button gives it its color.
static NSImage *LWPlayerSign(NSString *name) {
    let look = [[NSImageSymbolConfiguration configurationWithPointSize:kSign weight:NSFontWeightSemibold]
        configurationByApplyingConfiguration:[NSImageSymbolConfiguration configurationWithHierarchicalColor:NSColor.blackColor]];
    return [[NSImage imageWithSystemSymbolName:name accessibilityDescription:nil] imageWithSymbolConfiguration:look];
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

    _button = [(isVertical ? LWPillButton.class : LWPlayerKey.class).alloc initWithTitle:@"" height:isVertical ? kButtonEdge : kKeyHeight];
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
    _button.icon = LWPlayerSign(offersPause ? @"pause.fill" : @"play.fill");
    _button.accessibilityLabel = [LWShelfPlayerWords labelOfButton:self.player];
    _button.enabled = state.canPlay;
    _retry.hidden = state.sound != LWShelfPlayerSoundMissing;
    [self refreshTime];
    self.needsLayout = YES;
}

- (void)refreshTime { [self.band refresh]; }

@end

// MARK: -

/// Only for the pointer, because the cover already stands for the same action.
@interface LWPlayerSurface : LWShelfHotspot
@end

@implementation LWPlayerSurface
- (BOOL)acceptsFirstResponder { return NO; }
- (BOOL)isAccessibilityElement { return NO; }
@end

// MARK: -

@implementation LWSmallPlayer {
    CALayer *_light;
}

- (instancetype)initWithPlayer:(LWShelfPlayer *)player {
    if (!(self = [super initWithPlayer:player verticalBand:YES])) return nil;

    let light = CALayer.layer;
    light.opacity = 0;
    _light = light;
    _surface = LWPlayerSurface.new;
    [_surface.layer addSublayer:light];
    _surface.look = ^(BOOL over, BOOL down) { LWShelfFade(light, down ? kLitByPress : over ? kLitByPointer : 0, LWShelfFadeTime, 0); };
    @weakify(self);
    _surface.action = ^{
        @strongify(self);
        // The focus goes where a click on the cover itself would leave it.
        [self.window makeFirstResponder:self.cover];
        if (self.cover.action) self.cover.action();
    };
    [self addSubview:_surface positioned:NSWindowBelow relativeTo:self.cover];
    self.cover.accessibilityLabel = NSLocalizedString(@"Open player", @"VoiceOver label of the cover in the player");
    _live.stringValue = NSLocalizedString(@"Live", @"");
    _live.alignment = self.status.alignment = NSTextAlignmentCenter;
    self.status.font = [NSFont monospacedDigitSystemFontOfSize:13 weight:NSFontWeightMedium];
    return self;
}

- (void)setGround:(NSColor *)ground ink:(NSColor *)ink {
    [super setGround:ground ink:ink];
    LWShelfAtOnce(^{ self->_light.backgroundColor = ink.CGColor; });
}

/// Cover, text, a band without a place to go to and the free ground are one surface.
- (NSView *)hitTest:(NSPoint)point {
    let hit = [super hitTest:point];
    for (NSView *view in @[self.button, self.retry, self.band]) if ([hit isDescendantOf:view]) return hit;
    return hit ? _surface : nil;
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
    _surface.frame = self.bounds;
    LWShelfAtOnce(^{ self->_light.frame = self.bounds; });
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

@implementation LWLargePlayer

- (CGFloat)controlsTop {
    [self layoutSubtreeIfNeeded];
    return NSMinY(_title.frame) - kRowTop;
}

- (instancetype)initWithPlayer:(LWShelfPlayer *)player {
    if (!(self = [super initWithPlayer:player])) return nil;

    self.cover.accessibilityLabel = NSLocalizedString(@"Close player", @"VoiceOver label of the cover in the player");
    _showsBars = YES;
    _title = LWScrollingLabel.new;
    _title.translatesAutoresizingMaskIntoConstraints = YES;
    _title.font = [NSFont systemFontOfSize:27 weight:kTitleWeight];
    _title.tracking = -0.7;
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
    _backButton = [self keyWithSign:[NSString stringWithFormat:@"gobackward.%ld", (long)LWSkipBackTime] label:LWShelfPlayerWords.skipBack
                             action:^{ @strongify(self); [self.player skipBack]; }];
    // The keyboard goes from left to right.
    [self addSubview:self.button];
    _aheadButton = [self keyWithSign:[NSString stringWithFormat:@"goforward.%ld", (long)LWSkipAheadTime] label:LWShelfPlayerWords.skipAhead
                              action:^{ @strongify(self); [self.player skipAhead]; }];
    _stopButton = [self keyWithSign:@"stop.fill" label:NSLocalizedString(@"Stop", @"") action:^{ @strongify(self); [self.player stop]; }];
    _chaptersButton = [self keyWithSign:@"list.bullet" label:LWShelfPlayerWords.chaptersPage
                                 action:^{ @strongify(self); [self.player togglePage:LWShelfPlayerPageChapters]; }];
    _soundButton = [self keyWithSign:@"airplay.audio" label:NSLocalizedString(@"AirPlay", @"")
                              action:^{ @strongify(self); [self.player togglePage:LWShelfPlayerPageSound]; }];
    return self;
}

/// A button of the row at the lower edge. It has only a sign, so its label is also shown below the pointer.
- (LWPillButton *)keyWithSign:(NSString *)sign label:(NSString *)label action:(dispatch_block_t)action {
    let key = [[LWPlayerKey alloc] initWithTitle:@"" height:kKeyHeight];
    key.icon = LWPlayerSign(sign);
    key.accessibilityLabel = key.toolTip = label;
    key.action = action;
    [self addSubview:key];
    return key;
}

/// The buttons at the lower edge from left to right, also those that are hidden right now.
- (NSArray<LWPillButton *> *)keys { return @[_backButton, self.button, _aheadButton, _stopButton, _chaptersButton, _soundButton]; }

- (void)setGround:(NSColor *)ground ink:(NSColor *)ink {
    [super setGround:ground ink:ink];
    _title.textColor = _middleNote.textColor = _rightNote.textColor = ink;
    _analyzer.ink = ink;
    [self colorKeys];
}

/// The button of the open page is filled, all others are pale.
- (void)colorKeys {
    let state = self.player.state;
    let pale = [self.ink colorWithAlphaComponent:kFaint];
    let open = state.form != LWShelfPlayerFormPage ? nil : state.page == LWShelfPlayerPageSound ? _soundButton : _chaptersButton;
    for (LWPillButton *button in self.keys) {
        button.fillColor = button == open ? self.ink : pale;
        button.letteringColor = button == open ? self.ground : self.ink;
    }
    for (LWPillButton *button in @[_chaptersButton, _soundButton]) button.accessibilityExpanded = button == open;
}

- (void)refresh {
    [super refresh];
    _title.stringValue = self.player.episode.title ?: self.player.name ?: @"";
    let isEpisode = self.player.episode != nil;
    _backButton.hidden = _aheadButton.hidden = !isEpisode || !self.retry.isHidden;
    self.button.toolTip = self.button.accessibilityLabel;
    _chaptersButton.hidden = !self.player.chapters.count;
    [self colorKeys];
}

- (void)refreshTime {
    [super refreshTime];
    let player = self.player;
    self.status.stringValue = [LWShelfPlayerWords lineOfPlayer:player];
    let chapter = player.chapterIndex;
    let isOver = player.state.sound == LWShelfPlayerSoundEnded;
    _leftNote.stringValue = player.episode ? [LWShelfPlayerWords textOfTime:player.heardTime] : isOver ? @"" : NSLocalizedString(@"Live", @"");
    _middleNote.stringValue = chapter == NSNotFound ? @"" : player.chapters[chapter].title;
    if (player.episode) _rightNote.stringValue = [LWShelfPlayerWords restOfPlayer:player];
    else [self showListeners:isOver ? @"" : [LWShelfPlayerWords textOfListeners:player.listenerCount]];
}

/// The old number of listeners gives way to the new one.
- (void)showListeners:(NSString *)text {
    if ([text isEqualToString:_rightNote.stringValue]) return;
    [_rightNote setStringValue:text animated:self.window && !self.isHiddenOrHasHiddenAncestor && !self.standsStill];
}

- (void)setStandsStill:(BOOL)standsStill { _standsStill = _title.standsStill = standsStill; }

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
    // A label begins 2 points before its text.
    let room = width - (self.retry.isHidden ? 0 : retry + kRowGap) + 4;
    let title = _title.intrinsicContentSize.height, status = HeightOf(self.status, room);
    let row = title + 2 + status;
    let notes = ceil(_leftNote.font.ascender - _leftNote.font.descender + _leftNote.font.leading);
    let below = row + self.bandTop + LWPlayerBandThickness + kBandBottom + notes + kKeysTop + kKeyHeight;
    let top = self.givesCoverPlaceAway ? NSHeight(self.bounds) - kLargeMargin - below : CGRectGetMaxY(place) + kRowTop;

    _title.frame = NSMakeRect(kLargeMargin - 2, round(top), room, title);
    self.status.frame = NSMakeRect(kLargeMargin - 2, round(top) + title + 2, room, status);
    self.retry.frame = NSMakeRect(right - retry, round(top + (row - LWPillHeight) / 2), retry, LWPillHeight);
    let band = top + row + self.bandTop;
    self.band.frame = NSMakeRect(kLargeMargin, band - kBandReach, width, LWPlayerBandThickness + 2 * kBandReach);
    _analyzer.frame = NSMakeRect(kLargeMargin, band - kAnalyzerBottom - kAnalyzerHeight, width, kAnalyzerHeight);
    let words = band + LWPlayerBandThickness + kBandBottom;
    [self layoutNotes:NSMakeRect(kLargeMargin - 2, words, width + 4, notes)];
    [self layoutKeysAt:words + notes + kKeysTop];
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

/// All buttons that there are, equally wide.
- (void)layoutKeysAt:(CGFloat)top {
    let keys = [self.keys filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"hidden == NO"]];
    let width = (NSWidth(self.bounds) - 2 * kLargeMargin - kKeyGap * (keys.count - 1)) / keys.count;
    for (NSUInteger i = 0; i < keys.count; i++) keys[i].frame = NSMakeRect(kLargeMargin + i * (width + kKeyGap), top, width, kKeyHeight);
}

@end
