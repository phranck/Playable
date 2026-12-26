//
//  LWShelfPlayerView.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWShelfPlayerView.h"
#import "LWCoverPalette.h"
#import "LWPlayerAnalyzer.h"
#import "LWPlayerTint.h"
#import "LWPillButton.h"
#import "LWEpisode.h"
#import "LWShelfChaptersPage.h"
#import "LWShelfHeading.h"
#import "LWShelfLayout.h"
#import "LWShelfMotion.h"
#import "LWShelfPictures.h"
#import "LWShelfPlayerFace.h"
#import "LWShelfPlayerWords.h"
#import "LWShelfSound.h"
#import "LWShelfSoundPage.h"
#import "LWShelfView.h"
#import "LWShelfWindow.h"
#import "LWShelfWords.h"
#import "LWShortcutMap.h"
#import "Macros.h"
#import "NSColor+Shelf.h"
#import "NSUserDefaults+Playable.h"
#import "NSUserDefaults+Playback.h"

static const CGFloat kLargeWidth = 520, kPageWidth = 540;
/// What always stays visible beside the player: three spines, two rails and a stripe for the books.
static const CGFloat kRoomForShelf = 72 + 2 * 58 + 2 * 20 + 60;
/// The player shrinks at once and glides afterwards, so its color has to reach further than itself.
static const CGFloat kOverhang = 1060;
static const CGFloat kCoverEdge = 452, kSmallCoverRadius = 12, kLargeCoverRadius = 22;
/// The initial letter in place of a cover: its size and how much of its color lies in the ground.
static const CGFloat kLetterSize = 0.5, kLetterGround = 0.13;
/// In how many steps the bright color of a cover goes to its ink.
static const NSUInteger kInkSteps = 20;
static const NSTimeInterval kSmallOut = 0.25, kLargeIn = 0.4, kLargeDelay = 0.1, kPageIn = 0.45, kPageDelay = 0.15, kPageOut = 0.25;
static const NSTimeInterval kAppearanceTime = 0.5;

/// A color as `0xRRGGBB` in the appearance it is asked for in, because layers do not follow the appearance.
static uint32_t ValueOf(NSColor *color) {
    let fixed = [[NSColor colorWithCGColor:color.CGColor] colorUsingColorSpace:NSColorSpace.sRGBColorSpace];
    uint32_t value = 0;
    for (NSNumber *part in @[@(fixed.redComponent), @(fixed.greenComponent), @(fixed.blueComponent)]) {
        value = value << 8 | (uint32_t)lround(MIN(MAX(part.doubleValue, 0), 1) * 255);
    }
    return value;
}

@interface LWShelfPlayerView () <NSMenuItemValidation>
@property (nonatomic, weak) LWShelfView *shelf;
@property (nonatomic, strong) LWShelfPlayer *player;
@property (nonatomic, strong) LWShelfSound *sound;
@property (nonatomic, strong) NSUserDefaults *defaults;
/// The form on screen, which follows the state as soon as the shelf gives the view its new width.
@property (nonatomic) LWShelfPlayerForm shownForm;
/// The page on screen, also whilst it fades out.
@property (nonatomic, strong) LWPlayerPage *page;
/// The width asked for last.
@property (nonatomic) CGFloat askedWidth;
@property (nonatomic, copy, nullable) NSString *shownPodcast;
@property (nonatomic) BOOL hasCover;
/// The colors of the cover, also whilst the player wears others.
@property (nonatomic) LWCoverColors coverColors;
@property (nonatomic) LWShelfPlayerSound shownSound;
@property (nonatomic, strong, nullable) id levels;
@property (nonatomic, strong, nullable) NSTimer *clock;
@property (nonatomic) BOOL searches;
@property (nonatomic) NSUInteger motion;
@end

@implementation LWShelfPlayerView {
    CALayer *_ground, *_grain, *_ends, *_leftEdge, *_rightEdge, *_shadow, *_cover;
    CGFloat _paintedHeight, _paintedScale;
    CGFloat _coverEdge;
}

- (instancetype)initWithShelf:(LWShelfView *)shelf player:(LWShelfPlayer *)player sound:(LWShelfSound *)sound
                     defaults:(NSUserDefaults *)defaults {
    if (!(self = [super initWithFrame:NSZeroRect])) return nil;

    _shelf = shelf;
    _player = player;
    _sound = sound;
    _defaults = defaults;
    self.wantsLayer = YES;
    self.accessibilityElement = YES;
    self.accessibilityRole = NSAccessibilityGroupRole;
    self.accessibilityLabel = NSLocalizedString(@"Player", @"VoiceOver label of the player in the shelf");

    _ground = self.addLayer;
    _grain = self.addLayer;
    _grain.backgroundColor = LWShelfPictures.grain.CGColor;
    _ends = self.addLayer;
    _leftEdge = self.addLayer;
    _rightEdge = self.addLayer;
    _shadow = self.addLayer;
    _shadow.shadowOpacity = 0.33F;
    _shadow.shadowRadius = 22;
    _shadow.shadowOffset = CGSizeMake(0, 18);
    _shadow.opacity = 0;
    _cover = self.addLayer;
    _cover.masksToBounds = YES;
    _cover.contentsGravity = kCAGravityResizeAspectFill;
    // The small cover is the large one seen from afar.
    _cover.minificationFilter = kCAFilterTrilinear;

    _small = [[LWSmallPlayer alloc] initWithPlayer:player];
    _large = [[LWLargePlayer alloc] initWithPlayer:player];
    _soundPage = [[LWShelfSoundPage alloc] initWithPlayer:player sound:sound];
    _chaptersPage = [[LWShelfChaptersPage alloc] initWithPlayer:player];
    _page = _soundPage;
    @weakify(self);
    _small.cover.action = _large.cover.action = ^{ @strongify(self); [self togglePlayerSize:nil]; };
    _large.soundButton.action = ^{ @strongify(self); [self togglePlayerSoundPage:nil]; };
    _large.chaptersButton.action = ^{ @strongify(self); [self togglePlayerChaptersPage:nil]; };
    for (NSView *view in @[_small, _large, _soundPage, _chaptersPage]) {
        [self addSubview:view];
        view.hidden = YES;
        view.layer.opacity = 0;
    }

    player.didChange = ^{ @strongify(self); [self playerDidChange]; };
    sound.didChange = ^{ @strongify(self); if (self.searches) [self.soundPage refresh]; };
    // The shelf keeps its player by this block, because it holds the view itself only whilst something plays.
    shelf.didOpen = ^{ [self giveWay]; };
    shelf.postsFrameChangedNotifications = YES;
    let center = NSNotificationCenter.defaultCenter;
    [center addObserver:self selector:@selector(shelfDidResize) name:NSViewFrameDidChangeNotification object:shelf];
    for (NSNotificationName name in @[NSApplicationDidBecomeActiveNotification, NSApplicationDidResignActiveNotification]) {
        [center addObserver:self selector:@selector(watchedDidChange) name:name object:nil];
    }
    [center addObserver:self selector:@selector(watchedDidChange) name:LWDidChangeSpectrumSettingNotification object:nil];
    [center addObserver:self selector:@selector(styleDidChange) name:LWDidChangeSpectrumStyleNotification object:nil];
    for (NSNotificationName name in @[LWDidChangePlayerTintSettingNotification, NSSystemColorsDidChangeNotification]) {
        [center addObserver:self selector:@selector(paint) name:name object:nil];
    }
    // The shelf hears of it first and already knows the answer.
    [NSWorkspace.sharedWorkspace.notificationCenter addObserver:self selector:@selector(watchedDidChange)
                                                           name:NSWorkspaceAccessibilityDisplayOptionsDidChangeNotification object:nil];
    _large.analyzer.action = ^{
        defaults.spectrumStyle = defaults.spectrumStyle == LWSpectrumStyleFromTheMiddle ? LWSpectrumStyleFromTheFloor : LWSpectrumStyleFromTheMiddle;
    };
    [self styleDidChange];
    [self playerDidChange];
    return self;
}

- (void)styleDidChange { self.large.analyzer.style = self.defaults.spectrumStyle; }

- (void)dealloc {
    [_clock invalidate];
    if (_levels) [_player stopWatchingLevels:_levels];
    if (_searches) [_sound close];
}

- (CALayer *)addLayer {
    let layer = CALayer.layer;
    // Everything painted lies below the views.
    layer.zPosition = -1;
    [self.layer addSublayer:layer];
    return layer;
}

- (BOOL)isFlipped { return YES; }
/// Nothing here belongs to the shelf below.
- (void)mouseDown:(NSEvent *)event {}

/// What fades out gets no click any more.
- (NSView *)hitTest:(NSPoint)point {
    let hit = [super hitTest:point];
    let isSmall = self.shownForm == LWShelfPlayerFormSmall;
    let isGone = [hit isDescendantOf:isSmall ? self.large : self.small] || ([hit isDescendantOf:self.soundPage] && !self.showsSound)
        || ([hit isDescendantOf:self.chaptersPage] && !(self.shownForm == LWShelfPlayerFormPage && self.page == self.chaptersPage));
    return isGone ? self : hit;
}

/// The page the state asks for.
- (LWPlayerPage *)wantedPage { return self.player.state.page == LWShelfPlayerPageChapters ? self.chaptersPage : self.soundPage; }

- (BOOL)showsSound { return self.shownForm == LWShelfPlayerFormPage && self.page == self.soundPage; }

// MARK: - Its width

/// Whether the page takes the place of the cover, because both beside each other would leave the shelf no room.
- (BOOL)isNarrow { return NSWidth(self.shelf.bounds) < kLargeWidth + kPageWidth + kRoomForShelf; }

- (CGFloat)widthOfForm:(LWShelfPlayerForm)form {
    switch (form) {
        case LWShelfPlayerFormHidden: return 0;
        case LWShelfPlayerFormSmall: return LWShelfPlayerWidth;
        case LWShelfPlayerFormLarge: return kLargeWidth;
        case LWShelfPlayerFormPage:
            return self.isNarrow ? kPageWidth : kLargeWidth + kPageWidth;
    }
}

- (void)shelfDidResize {
    if (self.superview && [self widthOfForm:self.player.state.form] != self.askedWidth) [self askForWidth];
}

- (void)askForWidth {
    let width = [self widthOfForm:self.player.state.form];
    self.askedWidth = width;
    // It comes in from the right edge.
    if (!self.superview) self.frame = NSMakeRect(NSWidth(self.shelf.bounds), 0, width, NSHeight(self.shelf.bounds));
    [self.shelf setPlayer:width > 0 ? self : nil width:width];
}

// MARK: - The state

- (void)playerDidChange {
    let state = self.player.state;
    if (![state.podcastID isEqualToString:self.shownPodcast ?: @""] && (state.podcastID || self.shownPodcast)) [self takePodcast];
    // Without a network there was no cover either, so it is asked for again as soon as the sound comes.
    else if (!self.hasCover && state.sound == LWShelfPlayerSoundPlaying && self.shownSound != LWShelfPlayerSoundPlaying) [self loadCover];
    if (state.sound != self.shownSound && state.sound >= LWShelfPlayerSoundReconnecting) LWShelfAnnounce([LWShelfPlayerWords messageOfPlayer:self.player], self);
    self.shownSound = state.sound;

    if (state.form == LWShelfPlayerFormHidden) {
        // Before a button hides, or AppKit chooses where its focus goes.
        [self.shelf takeFocusOfPlayer];
        self.shownForm = LWShelfPlayerFormHidden;
    }
    [self.small refresh];
    [self.large refresh];
    if (state.form == LWShelfPlayerFormPage) {
        if (self.shownForm == LWShelfPlayerFormPage && self.page != self.wantedPage) [self changePage];
        else [self.wantedPage refresh];
    }
    if ([self widthOfForm:state.form] != self.askedWidth) [self askForWidth];
    [self watchedDidChange];
}

- (void)giveWay {
    while (self.player.state.form > LWShelfPlayerFormSmall && [self.player closeOneLevel]) {}
}

// MARK: - Cover and colors

- (void)takePodcast {
    self.shownPodcast = self.player.state.podcastID;
    self.hasCover = NO;
    LWShelfAtOnce(^{ self->_cover.contents = nil; });
    if (!self.shownPodcast) {
        [LWPlayerTint.sharedTint takeColor:nil];
        return;
    }

    [self useColors:[LWCoverPalette.sharedPalette colorsForPodcast:self.shownPodcast name:self.player.name ?: @"" cover:NULL]];
    [self loadCover];
}

- (void)loadCover {
    let podcast = self.shownPodcast;
    let name = self.player.name ?: @"";
    @weakify(self);
    [self.player loadCoverDrawnAt:kCoverEdge completion:^(id cover) {
        @strongify(self);
        if (![podcast isEqualToString:self.shownPodcast]) return;

        self.hasCover = YES;
        LWShelfDissolve(self->_cover, LWShelfFadeTime);
        LWShelfAtOnce(^{
            self->_cover.contents = cover;
            self->_cover.backgroundColor = nil;
        });
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
            let colors = [LWCoverPalette.sharedPalette colorsForPodcast:podcast name:name cover:(__bridge CGImageRef)cover];
            dispatch_async(dispatch_get_main_queue(), ^{ if ([podcast isEqualToString:self.shownPodcast]) [self useColors:colors]; });
        });
    }];
}

- (void)useColors:(LWCoverColors)colors {
    self.coverColors = colors;
    [LWPlayerTint.sharedTint takeColor:[NSColor colorWithShelfValue:colors.ground]];
    [self paint];
}

/// Wears the cover, the accent color of the Mac or the colors of the shelf, as the settings say.
- (void)paint {
    if (!self.shownPodcast) return;
    [self.effectiveAppearance performAsCurrentDrawingAppearance:^{ [self paintInAppearance]; }];
}

- (void)paintInAppearance {
    let mode = _defaults.playerTintMode;
    NSColor *ground = [NSColor colorWithShelfValue:self.coverColors.ground];
    NSColor *ink = _defaults.tintsPlayerDecorations ? self.brightInk : [NSColor colorWithShelfValue:self.coverColors.ink == 0xffffff ? 0xffffff : 0];
    if (mode == LWPlayerTintModeSystem) {
        let accent = ValueOf(NSColor.controlAccentColor);
        let readsWhite = LWCoverColorsContrast(accent, 0xffffff) >= LWCoverColorsContrast(accent, 0);
        ground = [NSColor colorWithShelfValue:accent];
        ink = [NSColor colorWithShelfValue:readsWhite ? 0xffffff : 0];
    }
    else if (mode == LWPlayerTintModeNone) {
        ground = [NSColor colorWithShelfValue:ValueOf(NSColor.shelfSpineColor)];
        ink = [NSColor colorWithShelfValue:ValueOf(NSColor.shelfTextColor)];
    }
    LWShelfAtOnce(^{ self->_ground.backgroundColor = ground.CGColor; });
    for (LWShelfPlayerFace *face in @[self.small, self.large]) [face setGround:ground ink:ink];
    for (LWPlayerPage *page in @[self.soundPage, self.chaptersPage]) [page setGround:ground ink:ink];
    if (!self.hasCover) [self paintLetterOn:ground ink:ink];
}

/// The bright color of the cover. Where it does not read, it goes towards the ink of the cover, which always does.
- (NSColor *)brightInk {
    let bright = LWPlayerTint.sharedTint.brightColor, ink = [NSColor colorWithShelfValue:self.coverColors.ink];
    for (NSUInteger step = 0; bright && step < kInkSteps; step++) {
        let value = ValueOf([bright blendedColorWithFraction:(CGFloat)step / kInkSteps ofColor:ink]);
        if (LWCoverColorsContrast(self.coverColors.ground, value) >= LWCoverColorsMinimumContrast) return [NSColor colorWithShelfValue:value];
    }
    return ink;
}

/// Without a cover the podcast has at least its initial letter.
- (void)paintLetterOn:(NSColor *)ground ink:(NSColor *)ink {
    let letter = [LWShelfWords initialOfPodcast:self.player.name ?: @""];
    let scale = self.window.backingScaleFactor ?: 2;
    let image = [NSImage imageWithSize:NSMakeSize(kCoverEdge, kCoverEdge) flipped:YES drawingHandler:^BOOL(NSRect rect) {
        let text = [[NSAttributedString alloc] initWithString:letter attributes:@{
            NSFontAttributeName: [NSFont systemFontOfSize:kCoverEdge * kLetterSize weight:NSFontWeightBold], NSForegroundColorAttributeName: ink
        }];
        let size = text.size;
        [text drawAtPoint:NSMakePoint((kCoverEdge - size.width) / 2, (kCoverEdge - size.height) / 2)];
        return YES;
    }];
    id picture = [image layerContentsForContentsScale:scale];
    LWShelfAtOnce(^{
        self->_cover.contents = picture;
        self->_cover.backgroundColor = [ground blendedColorWithFraction:kLetterGround ofColor:ink].CGColor;
    });
}

// MARK: - Places

- (void)setFrameSize:(NSSize)size {
    let isNew = !NSEqualSizes(size, self.frame.size);
    [super setFrameSize:size];
    if (self.shownForm != self.player.state.form && size.width == self.askedWidth) [self showForm:self.player.state.form];
    else if (isNew) [self arrange];
}

/// Gives every part its final place. Nothing moves here.
- (void)arrange {
    let size = self.bounds.size;
    let form = self.shownForm;
    if (size.height <= 0 || form == LWShelfPlayerFormHidden) return;

    let isBeside = form != LWShelfPlayerFormPage || !self.isNarrow;
    let large = isBeside ? kLargeWidth : kPageWidth;
    if (form != LWShelfPlayerFormSmall) {
        self.large.givesCoverPlaceAway = !isBeside;
        self.large.frame = NSMakeRect(0, 0, large, size.height);
    }
    self.small.frame = NSMakeRect(0, 0, LWShelfPlayerWidth, size.height);
    if (form == LWShelfPlayerFormPage) {
        self.page.frame = isBeside ? NSMakeRect(kLargeWidth, 0, size.width - kLargeWidth, size.height)
                                   : NSMakeRect(0, 0, kPageWidth, self.large.controlsTop);
    }
    LWShelfAtOnce(^{
        self->_ground.frame = self->_grain.frame = self->_ends.frame = CGRectMake(0, 0, size.width + kOverhang, size.height);
        self->_leftEdge.frame = CGRectMake(0, 0, 13, size.height);
        self->_rightEdge.frame = CGRectMake((form == LWShelfPlayerFormSmall ? LWShelfPlayerWidth : large) - 12, 0, 12, size.height);
        [self arrangeCover];
    });
    [self paintIfNeeded];
}

/// One picture for both forms, always as large as in the large player and made smaller for the small one.
- (void)arrangeCover {
    let isSmall = self.shownForm == LWShelfPlayerFormSmall;
    var place = self.large.coverPlace;
    if (CGRectIsEmpty(place)) place = _cover.bounds.size.width > 0 ? CGRectMake((kPageWidth - _coverEdge) / 2, 34, _coverEdge, _coverEdge) : CGRectMake(34, 34, kCoverEdge, kCoverEdge);
    if (isSmall) {
        let edge = [self.large coverEdgeInHeight:NSHeight(self.bounds)];
        place = CGRectMake(self.small.cover.frame.origin.x, 14, edge, edge);
    }
    _coverEdge = place.size.width;
    let scale = isSmall ? LWSmallCoverEdge / _coverEdge : 1;
    _cover.bounds = CGRectMake(0, 0, _coverEdge, _coverEdge);
    _cover.position = isSmall ? CGPointMake(LWShelfPlayerWidth / 2, 14 + LWSmallCoverEdge / 2) : CGPointMake(CGRectGetMidX(place), CGRectGetMidY(place));
    _cover.transform = CATransform3DMakeScale(scale, scale, 1);
    _cover.cornerRadius = isSmall ? kSmallCoverRadius / scale : kLargeCoverRadius;
    if (!isSmall) {
        _shadow.frame = place;
        let path = CGPathCreateWithRoundedRect(CGRectMake(0, 0, _coverEdge, _coverEdge), kLargeCoverRadius, kLargeCoverRadius, NULL);
        _shadow.shadowPath = path;
        CGPathRelease(path);
    }
}

// MARK: - Changing the form

- (void)showForm:(LWShelfPlayerForm)form {
    let old = self.shownForm;
    self.shownForm = form;
    let glides = self.window && old != LWShelfPlayerFormHidden && !self.shelf.prefersNoMotion && !self.shelf.inLiveResize;
    let seen = _cover.presentationLayer ?: _cover;
    let position = seen.position;
    let transform = seen.transform;
    let radius = seen.cornerRadius;
    let edge = _coverEdge;

    let isSmall = form == LWShelfPlayerFormSmall, hasPage = form == LWShelfPlayerFormPage;
    let covers = hasPage && self.isNarrow;
    self.small.hidden = self.large.hidden = NO;
    // The pointer may be somewhere else by the time the small player comes back.
    [self.small.surface pointerIsOver:NO down:NO];
    if (hasPage) {
        // The other one may still be on its way out.
        if (self.page != self.wantedPage) [self leavePage:self.page in:0];
        self.page = self.wantedPage;
        self.page.hidden = NO;
        [self.page refresh];
    }
    [self arrange];
    LWShelfFade(self.small.layer, isSmall, glides ? (isSmall ? kLargeIn : kSmallOut) : 0, isSmall && glides ? kLargeDelay : 0);
    LWShelfFade(self.large.layer, !isSmall, glides ? (isSmall ? kSmallOut : kLargeIn) : 0, !isSmall && glides && old == LWShelfPlayerFormSmall ? kLargeDelay : 0);
    // The shadow lies where the cover arrives, so it waits for it.
    let arrives = glides && !isSmall && !covers && old == LWShelfPlayerFormSmall;
    LWShelfFade(_shadow, !isSmall && !covers, glides ? kSmallOut : 0, arrives ? LWShelfMotionTime - kSmallOut : 0);
    LWShelfFade(self.page.layer, hasPage, glides ? (hasPage ? kPageIn : kPageOut) : 0, hasPage && glides ? kPageDelay : 0);
    if (glides && !covers) {
        // The layer may have got other measures, so what is seen now is told in the new ones.
        let factor = edge > 0 ? edge / _coverEdge : 1;
        [self moveCover:@"position" from:[NSValue valueWithPoint:position]];
        [self moveCover:@"transform" from:[NSValue valueWithCATransform3D:CATransform3DScale(transform, factor, factor, 1)]];
        [self moveCover:@"cornerRadius" from:@(radius / factor)];
        // Whilst the player glides, its right edge lies in the middle of its color.
        LWShelfAtOnce(^{ self->_rightEdge.opacity = 0; });
        LWShelfFade(_rightEdge, 1, LWShelfFadeTime, LWShelfMotionTime);
    }

    let motion = ++self.motion;
    @weakify(self);
    dispatch_block_t end = ^{
        @strongify(self);
        if (!self || motion != self.motion) return;
        self.small.hidden = !isSmall;
        self.large.hidden = isSmall;
        self.page.hidden = !hasPage;
        if (isSmall) [self.small.surface refreshPointer];
    };
    [self handFocusFrom:old to:form];
    if (!glides) end();
    else dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(LWShelfMotionTime * NSEC_PER_SEC)), dispatch_get_main_queue(), end);
    [self watchedDidChange];
}

/// One page takes the place of the other. Nothing else moves.
- (void)changePage {
    let old = self.page;
    let dissolves = self.window && !self.shelf.prefersNoMotion;
    let hadFocus = [self.window.firstResponder isKindOfClass:NSView.class] && [(NSView *)self.window.firstResponder isDescendantOf:self];
    self.page = self.wantedPage;
    self.page.hidden = NO;
    [self.page refresh];
    [self arrange];
    // The new one lies above and covers the old one.
    [self addSubview:self.page positioned:NSWindowAbove relativeTo:old];
    LWShelfFade(self.page.layer, 1, dissolves ? kPageOut : 0, 0);
    [self leavePage:old in:dissolves ? kPageOut : 0];
    if (hadFocus) [self focus:self.page.heading];
}

- (void)leavePage:(LWPlayerPage *)page in:(NSTimeInterval)time {
    LWShelfFade(page.layer, 0, time, 0);
    @weakify(self);
    dispatch_block_t end = ^{ @strongify(self); if (self.page != page) page.hidden = YES; };
    if (time <= 0) dispatch_async(dispatch_get_main_queue(), end);
    else dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(time * NSEC_PER_SEC)), dispatch_get_main_queue(), end);
}

- (void)moveCover:(NSString *)key from:(id)value {
    let move = [CABasicAnimation animationWithKeyPath:key];
    move.fromValue = value;
    move.duration = LWShelfMotionTime;
    move.timingFunction = LWShelfCurve();
    [_cover addAnimation:move forKey:key];
}

/// The focus follows from what goes to what comes, and to the heading of a page that opens.
- (void)handFocusFrom:(LWShelfPlayerForm)old to:(LWShelfPlayerForm)form {
    if (!self.window || old == LWShelfPlayerFormHidden) return;

    let owner = [self.window.firstResponder isKindOfClass:NSView.class] ? (NSView *)self.window.firstResponder : nil;
    NSView *next = nil;
    if (form == LWShelfPlayerFormPage) next = self.page.heading;
    else if ([owner isDescendantOf:self.page]) next = form == LWShelfPlayerFormSmall ? self.small.cover : self.page == self.soundPage || self.large.chaptersButton.isHidden ? self.large.soundButton : self.large.chaptersButton;
    else if (form == LWShelfPlayerFormSmall && [owner isDescendantOf:self.large]) next = self.small.cover;
    else if (form == LWShelfPlayerFormLarge && [owner isDescendantOf:self.small]) next = self.large.cover;
    if (next) [self focus:next];
}

- (void)focus:(NSView *)next {
    [self.window makeFirstResponder:next];
    NSAccessibilityPostNotificationWithUserInfo(next, NSAccessibilityFocusedUIElementChangedNotification, nil);
    NSAccessibilityPostNotificationWithUserInfo(self.window, NSAccessibilityLayoutChangedNotification, @{NSAccessibilityUIElementsKey: @[next]});
}

// MARK: - Painting

- (void)paintIfNeeded {
    let height = NSHeight(self.bounds), scale = self.window.backingScaleFactor;
    if (scale <= 0 || (height == _paintedHeight && scale == _paintedScale)) return;

    _paintedHeight = height;
    _paintedScale = scale;
    [self.effectiveAppearance performAsCurrentDrawingAppearance:^{
        LWShelfAtOnce(^{
            self->_ends.contents = [LWShelfPictures spineEndsWithHeight:height scale:scale];
            self->_leftEdge.contents = [LWShelfPictures spineEdgeWithHeight:height side:NSRectEdgeMinX scale:scale];
            self->_rightEdge.contents = [LWShelfPictures spineEdgeWithHeight:height side:NSRectEdgeMaxX scale:scale];
        });
    }];
}

- (void)viewDidChangeBackingProperties {
    [super viewDidChangeBackingProperties];
    [self paintIfNeeded];
}

- (void)viewDidChangeEffectiveAppearance {
    [super viewDidChangeEffectiveAppearance];
    [self paint];
    if (_paintedHeight <= 0) return;

    LWShelfDissolve(self.layer, kAppearanceTime);
    _paintedHeight = 0;
    [self paintIfNeeded];
}

// MARK: - What moves by itself

- (void)viewDidMoveToWindow {
    [super viewDidMoveToWindow];
    let center = NSNotificationCenter.defaultCenter;
    [center removeObserver:self name:NSWindowDidChangeOcclusionStateNotification object:nil];
    if (self.window) [center addObserver:self selector:@selector(watchedDidChange) name:NSWindowDidChangeOcclusionStateNotification object:self.window];
    [self paintIfNeeded];
    [self watchedDidChange];
}

- (LWShelfWindow *)shelfWindow { return [self.window isKindOfClass:LWShelfWindow.class] ? (LWShelfWindow *)self.window : nil; }
- (BOOL)barsMove { return self.levels != nil; }
- (BOOL)clockRuns { return self.clock != nil; }

/// Bars, time and the search for speakers run only as long as somebody can see them.
- (void)watchedDidChange {
    let window = self.shelfWindow;
    let isPlaying = self.player.state.sound == LWShelfPlayerSoundPlaying;
    let isLarge = self.shownForm > LWShelfPlayerFormSmall;

    self.large.standsStill = self.shelf.prefersNoMotion;
    let hasBars = self.defaults.showsSpectrumAnalyzer;
    if (hasBars != self.large.showsBars) {
        self.large.showsBars = hasBars;
        // The cover takes the room or gives it back.
        if (window && !self.shelf.prefersNoMotion) LWShelfDissolve(self.layer, LWShelfFadeTime);
        [self arrange];
        [self.large layoutSubtreeIfNeeded];
    }
    let moves = hasBars && window.isSeen && isPlaying && isLarge && !self.shelf.prefersNoMotion;
    if (moves && !self.levels) {
        @weakify(self);
        self.levels = [self.player watchLevels:^(NSArray<NSNumber *> *bands) {
            @strongify(self);
            [self.large.analyzer showLevels:bands];
        }];
    }
    else if (!moves && self.levels) {
        [self.player stopWatchingLevels:self.levels];
        self.levels = nil;
        [self.large.analyzer showLevels:nil];
    }

    let counts = window.isSeen && isPlaying;
    if (counts && !self.clock) [self startClock];
    else if (!counts && self.clock) {
        [self.clock invalidate];
        self.clock = nil;
    }

    let searches = window.isSeen && self.showsSound;
    if (searches == self.searches) return;
    self.searches = searches;
    if (!searches) {
        [self.sound close];
        return;
    }
    [self.sound open];
    [self.soundPage refresh];
}

/// Ticks once a second, right after the time reads differently.
- (void)startClock {
    [self showTime];
    let first = 1 - fmod(self.player.heardTime, 1) + 0.02;
    @weakify(self);
    self.clock = [[NSTimer alloc] initWithFireDate:[NSDate dateWithTimeIntervalSinceNow:first] interval:1 repeats:YES block:^(NSTimer *timer) {
        @strongify(self);
        [self showTime];
    }];
    self.clock.tolerance = 0.1;
    [NSRunLoop.mainRunLoop addTimer:self.clock forMode:NSRunLoopCommonModes];
}

- (void)showTime {
    [self.shownForm == LWShelfPlayerFormSmall ? self.small : self.large refreshTime];
    if (self.shownForm == LWShelfPlayerFormPage && self.page == self.chaptersPage) [self.chaptersPage refreshTime];
}

// MARK: - Commands

- (void)togglePlayerSize:(id)sender {
    LWShelfNoteAction(self);
    [self.player toggleLarge];
    let page = self.shelf.state.openPage;
    // These two need the whole width for themselves.
    if (self.player.state.form == LWShelfPlayerFormLarge && (page == LWShelfPageSettings || page == LWShelfPageBrowse)) [self.shelf close];
}

- (void)togglePlayerSoundPage:(id)sender { [self togglePage:LWShelfPlayerPageSound]; }
- (void)togglePlayerChaptersPage:(id)sender { [self togglePage:LWShelfPlayerPageChapters]; }

- (void)togglePage:(LWShelfPlayerPage)page {
    LWShelfNoteAction(self);
    [self.player togglePage:page];
    let shelf = self.shelf;
    if (self.player.state.form == LWShelfPlayerFormPage && (shelf.state.openPage != LWShelfPageNone || shelf.state.openBook)) [shelf close];
}

- (void)togglePlayerSound:(id)sender { [self.player toggleSound]; }
- (void)stopPlayer:(id)sender { [self.player stop]; }
- (void)skipPlayerBack:(id)sender { [self.player skipBack]; }
- (void)skipPlayerAhead:(id)sender { [self.player skipAhead]; }

- (BOOL)isOpen { return self.superview && self.player.state.form > LWShelfPlayerFormSmall; }
- (BOOL)canSkip { return self.superview && self.player.episode; }
- (BOOL)canToggleSound { return self.superview && self.player.state.canPlay; }
- (BOOL)closeOneLevel { return self.superview && [self.player closeOneLevel]; }

- (BOOL)validateMenuItem:(NSMenuItem *)item {
    let state = self.player.state;
    if (item.action == @selector(togglePlayerSound:)) {
        item.title = self.player.offersPause ? NSLocalizedString(@"Pause", @"") : NSLocalizedString(@"Play", @"");
        let isKey = NSApp.currentEvent.type == NSEventTypeKeyDown;
        return state.canPlay && !(isKey && (self.shelf.isWriting || self.shelf.pressesFocus));
    }
    if (item.action == @selector(togglePlayerSize:)) item.state = state.form > LWShelfPlayerFormSmall ? NSControlStateValueOn : NSControlStateValueOff;
    if (item.action == @selector(togglePlayerSoundPage:)) item.state = self.showsSound ? NSControlStateValueOn : NSControlStateValueOff;
    if (item.action == @selector(togglePlayerChaptersPage:)) {
        item.state = self.shownForm == LWShelfPlayerFormPage && !self.showsSound ? NSControlStateValueOn : NSControlStateValueOff;
        return self.player.chapters.count > 0;
    }
    if (item.action == @selector(skipPlayerBack:) || item.action == @selector(skipPlayerAhead:)) {
        return self.canSkip && !(NSApp.currentEvent.type == NSEventTypeKeyDown && self.shelf.isWriting);
    }
    return state.form != LWShelfPlayerFormHidden;
}

+ (NSMenuItem *)newMenuItem {
    let menu = [[NSMenu alloc] initWithTitle:NSLocalizedString(@"Playback", @"Main Menu Item Title")];
    let sound = [LWShortcutMap.shelfMap shortcutForCommand:LWShortcutCommandToggleSound number:0];
    let size = [LWShortcutMap.shelfMap shortcutForCommand:LWShortcutCommandTogglePlayer number:0];
    [menu addItemWithTitle:NSLocalizedString(@"Play", @"") action:@selector(togglePlayerSound:) keyEquivalent:sound.key].keyEquivalentModifierMask = sound.modifiers;
    [menu addItemWithTitle:NSLocalizedString(@"Stop", @"") action:@selector(stopPlayer:) keyEquivalent:@""];
    [menu addItem:NSMenuItem.separatorItem];
    let back = [LWShortcutMap.shelfMap shortcutForCommand:LWShortcutCommandSkipBack number:0];
    let ahead = [LWShortcutMap.shelfMap shortcutForCommand:LWShortcutCommandSkipAhead number:0];
    [menu addItemWithTitle:LWShelfPlayerWords.skipBack action:@selector(skipPlayerBack:) keyEquivalent:back.key].keyEquivalentModifierMask = back.modifiers;
    [menu addItemWithTitle:LWShelfPlayerWords.skipAhead action:@selector(skipPlayerAhead:) keyEquivalent:ahead.key].keyEquivalentModifierMask = ahead.modifiers;
    [menu addItem:NSMenuItem.separatorItem];
    [menu addItemWithTitle:NSLocalizedString(@"Large Player", @"Main Menu Item Title") action:@selector(togglePlayerSize:) keyEquivalent:size.key].keyEquivalentModifierMask = size.modifiers;
    [menu addItemWithTitle:LWShelfPlayerWords.chaptersPage action:@selector(togglePlayerChaptersPage:) keyEquivalent:@""];
    [menu addItemWithTitle:LWShelfPlayerWords.soundPage action:@selector(togglePlayerSoundPage:) keyEquivalent:@""];

    let item = [[NSMenuItem alloc] initWithTitle:menu.title action:NULL keyEquivalent:@""];
    item.submenu = menu;
    return item;
}

@end
