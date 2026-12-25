//
//  LWShelfPlayerFace.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWShelfPlayerFace.h"
#import "LWLiveBars.h"
#import "LWPillButton.h"
#import "LWShelfLayout.h"
#import "LWShelfLettering.h"
#import "LWShelfMotion.h"
#import "LWShelfPictures.h"
#import "LWShelfPlayerWords.h"
#import "Macros.h"

const CGFloat LWSmallCoverEdge = 76;
const CGFloat LWLargeControlsHeight = 326;

static const CGFloat kButtonEdge = 64;
static const CGFloat kBand = 12;
static const CGFloat kSmallMargin = 14, kSmallBandGap = 16, kSmallTextMargin = 3;
static const CGFloat kLargeMargin = 34, kGreatestCover = 452;
static const CGFloat kRowTop = 24, kRowGap = 18, kBandTop = 22, kBandBottom = 8, kPagesTop = 24, kPagesGap = 6;
/// The weight 720 of San Francisco.
static const NSFontWeight kTitleWeight = 0.43;
static const CGFloat kFaint = 0.13, kEmptyBand = 0.3;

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
    CALayer *_band;
    NSTextField *_live;
}

- (instancetype)initWithPlayer:(LWShelfPlayer *)player {
    if (!(self = [super initWithFrame:NSZeroRect])) return nil;

    _player = player;
    _ground = NSColor.blackColor;
    _ink = NSColor.whiteColor;
    self.wantsLayer = YES;
    _band = CALayer.layer;
    _band.cornerRadius = kBand / 2;
    [self.layer addSublayer:_band];

    @weakify(self);
    _cover = LWShelfHotspot.new;
    [self addSubview:_cover];

    _live = Label([NSFont systemFontOfSize:14 weight:LWShelfStrongWeight], 1);
    _live.stringValue = NSLocalizedString(@"Live", @"");
    [self addSubview:_live];
    _status = Label([NSFont monospacedDigitSystemFontOfSize:15 weight:NSFontWeightRegular], 0);
    [self addSubview:_status];

    _button = [[LWPillButton alloc] initWithTitle:@"" height:kButtonEdge];
    _button.action = ^{ @strongify(self); [self.player toggleSound]; };
    [self addSubview:_button];
    _retry = [[LWPillButton alloc] initWithTitle:LWShelfPlayerWords.tryAgain height:LWPillHeight];
    _retry.action = _button.action;
    [self addSubview:_retry];
    return self;
}

- (BOOL)isFlipped { return YES; }

- (void)mouseDown:(NSEvent *)event { [self.window performWindowDragWithEvent:event]; }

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
    [self colorBand];
}

/// A broadcast has no end to count to, so the band is full as long as something is heard.
- (void)colorBand {
    let isFull = self.player.state.sound == LWShelfPlayerSoundPlaying || self.player.state.sound == LWShelfPlayerSoundPaused;
    LWShelfAtOnce(^{ self->_band.backgroundColor = [self.ink colorWithAlphaComponent:isFull ? 1 : kEmptyBand].CGColor; });
}

- (void)refresh {
    let state = self.player.state;
    let offersPause = self.player.offersPause;
    id sign = [LWShelfPictures sign:offersPause ? LWShelfSignPause : LWShelfSignPlay color:NSColor.blackColor scale:self.window.backingScaleFactor ?: 2];
    _button.icon = [[NSImage alloc] initWithCGImage:(__bridge CGImageRef)sign size:[LWShelfPictures sizeOfPicture:sign scale:self.window.backingScaleFactor ?: 2]];
    _button.accessibilityLabel = [LWShelfPlayerWords labelOfButton:self.player];
    _button.enabled = state.canPlay;
    _retry.hidden = state.sound != LWShelfPlayerSoundMissing;
    [self colorBand];
    [self refreshTime];
    self.needsLayout = YES;
}

- (void)refreshTime {
    self.status.stringValue = [LWShelfPlayerWords messageOfPlayer:self.player] ?: [LWShelfPlayerWords textOfTime:self.player.heardTime];
}

@end

// MARK: -

@implementation LWSmallPlayer

- (instancetype)initWithPlayer:(LWShelfPlayer *)player {
    if (!(self = [super initWithPlayer:player])) return nil;

    self.cover.accessibilityLabel = NSLocalizedString(@"Open player", @"VoiceOver label of the cover in the player");
    _live.alignment = self.status.alignment = NSTextAlignmentCenter;
    self.status.font = [NSFont monospacedDigitSystemFontOfSize:13 weight:NSFontWeightMedium];
    return self;
}

- (void)refresh {
    [super refresh];
    // Where something is wrong, that is all there is to say.
    let isBroken = self.player.state.sound >= LWShelfPlayerSoundReconnecting;
    _live.hidden = isBroken;
    self.button.hidden = !self.retry.isHidden;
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
    LWShelfAtOnce(^{ self->_band.frame = CGRectMake((width - kBand) / 2, band, kBand, MAX(0, top - kSmallBandGap - band)); });
}

@end

// MARK: -

@implementation LWLargePlayer {
    LWLiveBars *_bars;
    NSTextField *_title, *_listeners;
}

- (CGFloat)controlsTop {
    [self layoutSubtreeIfNeeded];
    return MIN(NSMinY(self.button.frame), NSMinY(_title.frame)) - kRowTop;
}

- (instancetype)initWithPlayer:(LWShelfPlayer *)player {
    if (!(self = [super initWithPlayer:player])) return nil;

    self.cover.accessibilityLabel = NSLocalizedString(@"Close player", @"VoiceOver label of the cover in the player");
    _showsBars = YES;
    _bars = LWLiveBars.layer;
    [self.layer addSublayer:_bars];
    _title = Label([NSFont systemFontOfSize:27 weight:kTitleWeight], 2);
    [self addSubview:_title positioned:NSWindowBelow relativeTo:_live];
    _live.font = [NSFont systemFontOfSize:13.5 weight:NSFontWeightMedium];
    _listeners = Label([NSFont monospacedDigitSystemFontOfSize:13.5 weight:NSFontWeightMedium], 1);
    _listeners.alignment = NSTextAlignmentRight;
    [self addSubview:_listeners];

    @weakify(self);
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
    _title.textColor = _listeners.textColor = ink;
    _bars.color = ink.CGColor;
    [self colorPages];
}

/// The open page is filled, all others are pale.
- (void)colorPages {
    let isOpen = self.player.state.form == LWShelfPlayerFormPage;
    let pale = [self.ink colorWithAlphaComponent:kFaint];
    _soundButton.fillColor = isOpen ? self.ink : pale;
    _soundButton.letteringColor = isOpen ? self.ground : self.ink;
    _soundButton.accessibilityExpanded = isOpen;
    _stopButton.fillColor = pale;
    _stopButton.letteringColor = self.ink;
}

- (void)refresh {
    [super refresh];
    let title = NSMutableParagraphStyle.new;
    title.lineHeightMultiple = 0.92;
    title.lineBreakMode = NSLineBreakByWordWrapping;
    _title.attributedStringValue = [[NSAttributedString alloc] initWithString:self.player.name ?: @"" attributes:@{
        NSFontAttributeName: _title.font, NSKernAttributeName: @(-0.7), NSForegroundColorAttributeName: self.ink, NSParagraphStyleAttributeName: title
    }];
    _live.hidden = self.player.state.sound == LWShelfPlayerSoundEnded;
    _listeners.stringValue = _live.isHidden ? @"" : [LWShelfPlayerWords textOfListeners:self.player.listenerCount];
    [self hideBars];
    [self colorPages];
}

- (void)hideBars { LWShelfAtOnce(^{ self->_bars.hidden = !self.showsBars || !self.retry.isHidden || !self.player.state.canPlay; }); }

- (void)setShowsBars:(BOOL)showsBars {
    if (showsBars == _showsBars) return;
    _showsBars = showsBars;
    [self hideBars];
    self.needsLayout = YES;
}

- (void)setGivesCoverPlaceAway:(BOOL)givesAway {
    _givesCoverPlaceAway = givesAway;
    self.cover.hidden = givesAway;
    self.needsLayout = YES;
}

- (CGRect)coverPlace {
    if (self.givesCoverPlaceAway) return CGRectZero;

    let width = NSWidth(self.bounds);
    let edge = MAX(LWSmallCoverEdge, MIN(MIN(kGreatestCover, width - 2 * kLargeMargin), NSHeight(self.bounds) - LWLargeControlsHeight - kLargeMargin));
    return CGRectMake(round((width - edge) / 2), kLargeMargin, edge, edge);
}

- (void)showLevels:(NSArray<NSNumber *> *)bands { [_bars showLevels:bands]; }

- (void)layout {
    [super layout];
    let width = NSWidth(self.bounds) - 2 * kLargeMargin, right = kLargeMargin + width;
    let place = self.coverPlace;
    self.cover.frame = place;

    let bars = LWLiveBars.size;
    let retry = self.retry.intrinsicContentSize.width;
    let left = kLargeMargin + kButtonEdge + kRowGap;
    let beside = !self.retry.isHidden ? retry : self.showsBars ? bars.width : 0;
    // A label begins 2 points before its text.
    let room = right - left - (beside > 0 ? beside + kRowGap : 0) + 4;
    let title = HeightOf(_title, room), status = HeightOf(self.status, room);
    let row = MAX(kButtonEdge, title + 2 + status);
    let below = row + kBandTop + kBand + kBandBottom + HeightOf(_live, width) + kPagesTop + LWPillHeightLarge;
    let top = self.givesCoverPlaceAway ? NSHeight(self.bounds) - kLargeMargin - below : CGRectGetMaxY(place) + kRowTop;
    let middle = top + row / 2;

    self.button.frame = NSMakeRect(kLargeMargin, round(middle - kButtonEdge / 2), kButtonEdge, kButtonEdge);
    let text = round(middle - (title + 2 + status) / 2);
    _title.frame = NSMakeRect(left - 2, text, room, title);
    self.status.frame = NSMakeRect(left - 2, text + title + 2, room, status);
    self.retry.frame = NSMakeRect(right - retry, round(middle - LWPillHeight / 2), retry, LWPillHeight);

    let band = top + row + kBandTop;
    LWShelfAtOnce(^{
        self->_bars.position = CGPointMake(right - bars.width / 2, round(middle));
        self->_band.frame = CGRectMake(kLargeMargin, band, width, kBand);
    });
    let words = band + kBand + kBandBottom;
    _live.frame = NSMakeRect(kLargeMargin - 2, words, width / 2, HeightOf(_live, width));
    _listeners.frame = NSMakeRect(kLargeMargin + width / 2, words, width / 2 + 2, NSHeight(_live.frame));
    let pages = NSMaxY(_live.frame) + kPagesTop, page = (width - kPagesGap) / 2;
    _soundButton.frame = NSMakeRect(kLargeMargin, pages, page, LWPillHeightLarge);
    _stopButton.frame = NSMakeRect(right - page, pages, page, LWPillHeightLarge);
}

@end
