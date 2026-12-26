//
//  LWDevice.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWDevice.h"
#import "LWEpisode.h"
#import "LWShelfPlayerWords.h"
#import "LWShelfWords.h"
#import "LWSpeakers.h"
#import "Macros.h"
#import "NSUserDefaults+Device.h"
#import "NSUserDefaults+Playback.h"

/// The size of the cover in both forms.
static const CGFloat LWLargeCover = 2 * LWScaled(60), LWSmallCover = 2 * LWScaled(36);
/// The dots of the displays: the large ones reach from margin to margin, and the narrow one is as wide as the cover above it.
enum { LWWideColumns = 197, LWInfoRows = 77, LWNarrowColumns = 27, LWWideBars = LWBandCount, LWNarrowBars = 6 };
/// The dark dots around the lettering and around the bars. On the narrow display these are the ones above, below and between its parts, and those beside its bars.
enum { LWInset = 5, LWTextColumns = LWWideColumns - 2 * LWInset, LWBarInset = 3, LWNarrowInset = 3, LWNarrowSide = 2 };
/// The columns of the longest time, which has six digits.
enum { LWLongTime = 73 };
/// The left end of the texts at the right: the state, the time that is left or the number of listeners.
enum { LWStateColumn = 91, LWRestColumn = 98 };
/// The room around the plate for its shadow, and the plate's corners.
static const CGFloat LWShadowRoom = 56, LWCorner = LWScaled(10);
/// How far a press may wander before it drags the device.
static const CGFloat LWDragThreshold = 3;
/// From the middle of one single key to the next.
static const CGFloat LWKeyStep = LWScaled(72);
/// From one row of keys to the next.
static const CGFloat LWRowStep = LWScaled(90);
/// How long the keys take to change between broadcast and episode.
static const CFTimeInterval LWModeDuration = 0.5;
/// Where the letters under the LIVE lamp stand in their layer.
static const CGFloat LWLiveBaseline = LWScaled(24);
/// The rows of the podcast display's bottom part, which take the pointer for the place in an episode.
static const NSInteger LWSeekRow = 49;

/// The columns a title in the list of chapters may take together with its time.
static const NSUInteger LWListColumns = 28;

void LWMove(CFTimeInterval duration, void (^changes)(void)) {
    if (duration <= 0) { LWWithoutAnimation(changes); return; }
    [CATransaction begin];
    CATransaction.animationDuration = duration;
    CATransaction.animationTimingFunction = [CAMediaTimingFunction functionWithControlPoints:LWMoveCurve[0] :LWMoveCurve[1] :LWMoveCurve[2] :LWMoveCurve[3]];
    // The shelf arranges itself without animations.
    CATransaction.disableActions = NO;
    changes();
    [CATransaction commit];
}

/// The colors of the three keys from the left.
static const LWPhosphor LWKeyPhosphors[] = {LWPhosphorAmber, LWPhosphorBlue, LWPhosphorWhite};

/// Lets a layer appear or go within a part of a move.
static void LWFade(CALayer *layer, BOOL shown, CFTimeInterval duration) {
    float now = layer.presentationLayer ? layer.presentationLayer.opacity : layer.opacity;
    LWWithoutAnimation(^{ layer.opacity = shown; });
    [layer removeAnimationForKey:@"fade"];
    if (duration <= 0 || now == (float)shown) return;
    CABasicAnimation *fade = [CABasicAnimation animationWithKeyPath:@"opacity"];
    fade.fromValue = @(now);
    fade.toValue = @(shown);
    fade.duration = duration * (shown ? 0.4 : 0.12);
    fade.beginTime = shown ? CACurrentMediaTime() + duration * 0.25 : 0;
    fade.fillMode = kCAFillModeBackwards;
    [layer addAnimation:fade forKey:@"fade"];
}

/// Lets a layer vanish at its old place and appear at its new one. It never crosses what lies between.
static void LWHop(CALayer *layer, CGPoint from, CFTimeInterval duration) {
    [layer removeAnimationForKey:@"position"];
    if (duration <= 0) return;
    CAKeyframeAnimation *place = [CAKeyframeAnimation animationWithKeyPath:@"position"], *shown = [CAKeyframeAnimation animationWithKeyPath:@"opacity"];
    place.values = @[@(from), @(layer.position)];
    place.keyTimes = @[@0, @0.15, @1];
    place.calculationMode = kCAAnimationDiscrete;
    shown.values = @[@1, @0, @0, @1, @1];
    shown.keyTimes = @[@0, @0.12, @0.3, @0.65, @1];
    place.duration = shown.duration = duration;
    [layer addAnimation:place forKey:@"hop"];
    [layer addAnimation:shown forKey:@"hop shown"];
}

/// Lets a new layer slide from an old height to its own, so that bars stay at the lower edge of a display that changes its size.
static void LWSlide(CALayer *layer, CGFloat from, CFTimeInterval duration) {
    if (duration <= 0) return;
    CABasicAnimation *slide = [CABasicAnimation animationWithKeyPath:@"position.y"];
    slide.fromValue = @(from);
    slide.toValue = @(layer.position.y);
    slide.duration = duration;
    slide.timingFunction = [CAMediaTimingFunction functionWithControlPoints:LWMoveCurve[0] :LWMoveCurve[1] :LWMoveCurve[2] :LWMoveCurve[3]];
    [layer addAnimation:slide forKey:@"slide"];
}

/// How often the bars are drawn in a second.
static const float LWPicturesPerSecond = 60;
/// How bright the bars are while the player is mute.
static const float LWMutedLight = 0.38f;

/// The rows of the analyzer's display.
enum { LWBoardRows = 30 };
/// How far the middle of the LIVE lamp lies above the feet of its letters on the small plate.
static const CGFloat LWLiveRise = LWScaled(19);

@implementation LWDevice {
    NSUserDefaults *_defaults;
    CALayer *_shadow, *_body, *_base, *_sheen, *_edge, *_wide, *_narrow;
    CALayer *_coverFrame, *_coverPicture, *_coverGlass, *_mainFrame, *_mainClip, *_boardFrame, *_boardClip, *_playSlot, *_liveKeys, *_episodeKeys;
    /// The keys that exist only while there is something to open, each with the layer that holds its surround, caption and lamp.
    NSMapTable<LWKey *, CALayer *> *_optional;
    /// Those of them that are there now.
    NSMutableSet<LWKey *> *_offered;
    CALayer *_live, *_playLabel, *_shelfLabel, *_focusRing, *_coverShade, *_mainShade, *_boardShade;
    LWLamp *_liveLamp, *_shelfLamp;
    /// Slots of the large plate, by the leftmost key that lies in them.
    NSMapTable<LWKey *, CALayer *> *_slotOf;
    CALayer *_liveBank, *_episodeBank, *_colorBank;
    /// The three keys for the color of the displays, of which one is always down, and what VoiceOver sees around them.
    NSArray<LWKey *> *_colorKeys;
    LWRegion *_colors;
    LWPhosphor _shownPhosphor;
    LWDotField *_info, *_board, *_strip;
    CALayer *_boardPicture, *_stripPicture, *_seekPicture;
    /// The number of listeners on the display.
    NSInteger _listeners;
    LWLine *_kind, *_state, *_name, *_episode, *_chapterLine, *_elapsed, *_rest, *_word, *_stripName, *_stripTime, *_stripWord;
    LWKey *_back, *_ahead, *_stop, *_mute, *_chapters, *_chat, *_airPlay;
    LWRegion *_cover, *_seek, *_analyzer, *_text;
    /// The open chapters for VoiceOver, one for each, also those out of sight.
    NSArray<LWRegion *> *_lines;
    /// The chapters those lines were made for.
    NSArray<LWEpisodeChapter *> *_linesOf;
    LWControl *_held, *_focused;
    LWSpeakers *_speakers;
    /// Whether the plate has its extension.
    BOOL _extended;
    /// Whether parts of the other form may still be fading, and the number of the last move, which alone may end that.
    BOOL _fades;
    NSUInteger _move;
    /// Draws the bars, and counts the seconds where there are none.
    CADisplayLink *_clock;
    NSTimer *_secondHand;
    id _watch;
    NSInteger _boardRows, _stripRows, _scrolled, _shownChapter, _chosenLine;
    CGFloat _wheel;
    long _second;
    double _drag;
    BOOL _bars, _resting, _broadcast, _dimmed;
    NSPoint _pressPoint;
    NSEvent *_press;
    BOOL _pressed, _moved;
}

- (instancetype)initWithPlayer:(LWShelfPlayer *)player sound:(LWShelfSound *)sound defaults:(NSUserDefaults *)defaults {
    if (!(self = [super initWithFrame:NSZeroRect])) return nil;
    _player = player;
    _sound = sound;
    _defaults = defaults;
    _phosphor = defaults.displayColor;
    _levels = [LWLevels new];
    _drag = -1;
    _plate = CGRectMake(0, 0, LWLargeWidth, LWLargeHeight);
    _large = YES;
    _opens = ^(NSURL *address) { [NSWorkspace.sharedWorkspace openURL:address]; };
    // The device is graphite in the light appearance of the system as well.
    self.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
    self.layer = [CALayer layer];
    self.wantsLayer = YES;
    self.layer.masksToBounds = NO;
    _stage = [CALayer layer];
    _stage.anchorPoint = CGPointZero;
    _stage.geometryFlipped = YES;
    [self.layer addSublayer:_stage];
    [self refresh:YES];
    [NSWorkspace.sharedWorkspace.notificationCenter addObserver:self selector:@selector(optionsChanged) name:NSWorkspaceAccessibilityDisplayOptionsDidChangeNotification object:nil];
    for (NSNotificationName name in @[LWDidChangeSpectrumSettingNotification, LWDidChangeSpectrumStyleNotification]) {
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(settingsChanged) name:name object:nil];
    }
    return self;
}

- (void)dealloc {
    [_secondHand invalidate];
    if (_watch) [_player stopWatchingLevels:_watch];
}

- (void)optionsChanged { [self refresh:YES]; }
- (void)settingsChanged { [self showAll]; }

- (void)viewDidMoveToWindow {
    [super viewDidMoveToWindow];
    let center = NSNotificationCenter.defaultCenter;
    [center removeObserver:self name:NSWindowDidChangeScreenNotification object:nil];
    if (self.window) [center addObserver:self selector:@selector(screenChanged) name:NSWindowDidChangeScreenNotification object:self.window];
    // A clock keeps its view alive, so there is none without a window.
    else self.awake = NO;
    [self screenChanged];
}

/// The clock beats with the screen it was made for.
- (void)screenChanged {
    [_clock invalidate];
    _clock = nil;
    [self runClock];
}

- (void)setFrameSize:(NSSize)size {
    [super setFrameSize:size];
    // The stage hangs from the upper edge, so that a plate keeps its distance from there.
    LWWithoutAnimation(^{ self->_stage.frame = CGRectMake(0, 0, size.width, size.height); });
}

/// In the shelf the device casts a painted shadow. Outside, its window casts the one of the system.
- (void)setReleased:(BOOL)released {
    _released = released;
    LWWithoutAnimation(^{ self->_shadow.hidden = released; });
    [self showPlace];
}

/// The round button rests tipped and the lamp above it is lit as long as the device stands outside the shelf.
- (void)showPlace {
    _shelfLamp.lit = _shelfButton.tipped = _released;
    [self keepFocus];
    _shelfButton.accessibilityLabel = _released ? NSLocalizedString(@"Put the player back into the shelf", @"Player, key") : NSLocalizedString(@"Separate the player from the shelf", @"Player, key");
    [self renewToolTips];
}

+ (BOOL)still { return NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion; }
+ (BOOL)strong { return NSWorkspace.sharedWorkspace.accessibilityDisplayShouldIncreaseContrast; }

// MARK: - Construction

/// The color of the printed captions.
- (NSColor *)ink {
    return self.class.strong ? LWHex(0xF2F0EA, 1) : LWHex(0xB9B5AB, 1);
}

/// Draws every part anew. Their places follow.
- (void)build {
    _stage.sublayers = nil;
    _held = _focused = nil;
    _lines = nil;
    _linesOf = nil;
    _scrolled = _chosenLine = _shownChapter = -1;
    _shownPhosphor = _phosphor;
    _shadow = LWStretched(2 * LWShadowRoom + 40, ^(CGContextRef context, CGRect bounds) {
        CGRect rect = CGRectInset(bounds, LWShadowRoom, LWShadowRoom);
        LWDropShadow(context, LWRounded(rect, LWCorner), LWBlack(0.34), 9, 15, 13);
        LWDropShadow(context, LWRounded(rect, LWCorner), LWBlack(0.42), 3, 4, 3);
    });
    _shadow.hidden = _released;
    _body = LWLayer(CGRectZero);
    _body.cornerRadius = LWCorner;
    _body.masksToBounds = YES;
    _base = LWStretched(256, ^(CGContextRef context, CGRect bounds) {
        CGPathRef all = LWRounded(bounds, 0);
        LWGradientDown(context, all, @[LWHex(0x55585B, 1), LWHex(0x494B4E, 1), LWHex(0x3C3E40, 1)], @[@0, @0.45, @1]);
    });
    _base.contentsCenter = CGRectMake(0, 0, 1, 1);
    _sheen = LWStretched(256, ^(CGContextRef context, CGRect bounds) {
        LWRadial(context, LWRounded(bounds, 0), @[LWWhite(0.10), LWWhite(0.03), LWWhite(0)], @[@0, @0.5, @1], CGPointMake(30, 0), 240);
    });
    _sheen.contentsCenter = CGRectMake(0, 0, 1, 1);
    CALayer *grain = LWLayer(CGRectMake(0, 0, LWLargeWidth, 1500));
    LWDrawLayer(grain, ^(CGContextRef context) { LWDrawGrain(context, LWRounded(CGRectMake(0, 0, LWLargeWidth, 1500), 0)); });
    _edge = LWStretched(48, ^(CGContextRef context, CGRect bounds) {
        LWDrawRaisedEdge(context, bounds, LWCorner, LWPlateWall);
    });
    [_stage addSublayer:_shadow];
    [_stage addSublayer:_body];
    _wide = LWLayer(CGRectZero);
    _narrow = LWLayer(CGRectZero);
    for (CALayer *part in @[_base, _sheen, grain, _wide, _narrow]) [_body addSublayer:part];

    [self buildCover];
    [self buildDisplays];
    [self buildKeys];
    LWModuleLook *look = [[LWModuleLook alloc] initWithInk:[self ink] phosphor:_phosphor];
    _speakers = [[LWSpeakers alloc] initWithPlayer:_player sound:_sound look:look left:LWLargeWidth];
    __weak typeof(self) weak = self;
    _speakers.moved = ^{ [weak speakersMoved]; };
    _speakers.opens = ^(NSURL *address) { if (weak.opens) weak.opens(address); };
    [_body addSublayer:_speakers.layer];
    [_body addSublayer:_edge];
    _focusRing = [CALayer layer];
    _focusRing.borderColor = [self ink].CGColor;
    _focusRing.borderWidth = 2;
    _focusRing.hidden = YES;
    [_body addSublayer:_focusRing];
    [self showPlace];
}

/// The recess with the cover, and the lamp of a broadcast.
- (void)buildCover {
    _coverFrame = LWStretched(48, ^(CGContextRef context, CGRect bounds) {
        CGRect rect = CGRectInset(bounds, LWFrameRoom, LWFrameRoom);
        CGPathRef hole = LWRounded(rect, LWDisplayCorner);
        LWDrawRecess(context, rect, LWDisplayCorner);
        LWDrawDisplayGround(context, hole);
    });
    _coverPicture = LWLayer(CGRectZero);
    _coverPicture.cornerRadius = LWDisplayCorner - 4;
    _coverPicture.masksToBounds = YES;
    // Glass over the picture: the shade of the recess from the upper left, and one slight reflection.
    _coverGlass = LWLayer(CGRectMake(0, 0, 160, 160));
    _coverGlass.cornerRadius = LWDisplayCorner - 3;
    _coverGlass.masksToBounds = YES;
    LWDrawLayer(_coverGlass, ^(CGContextRef context) {
        CGRect bounds = CGRectMake(0, 0, 160, 160);
        CGPathRef pane = LWRounded(bounds, 0);
        CGMutablePathRef band = CGPathCreateMutable();
        CGPathAddLines(band, NULL, (CGPoint[]){{0, 0}, {104, 0}, {30, 160}, {0, 160}}, 4);
        CGPathCloseSubpath(band);
        CGContextSaveGState(context);
        CGContextAddPath(context, pane);
        CGContextClip(context);
        LWGradient(context, band, @[LWWhite(0.17), LWWhite(0.035)], nil, CGPointZero, CGPointMake(90, 130));
        CGContextRestoreGState(context);
        CGPathRelease(band);
        LWInnerShadow(context, pane, LWBlack(0.5), 2, 3, 4);
        LWInnerShadow(context, pane, LWWhite(0.14), -0.75, -0.75, 0);
    });
    _coverShade = LWDisplayShade(LWDisplayCorner);
    for (CALayer *part in @[_coverFrame, _coverPicture, _coverGlass, _coverShade]) [_body addSublayer:part];

    // The lamp stands above its caption. How far depends on the form.
    CALayer *word = LWCaption(@"LIVE", [self ink]);
    _live = LWLayer(CGRectMake(0, 0, word.bounds.size.width, LWLiveBaseline - LWCaptionBase + word.bounds.size.height));
    word.frame = CGRectOffset(word.bounds, 0, LWLiveBaseline - LWCaptionBase);
    _liveLamp = [LWLamp lampAt:CGPointMake(word.bounds.size.width / 2, LWLiveBaseline - LWLiveRise) color:LWRedLight];
    _liveLamp.brightCore = _liveLamp.calm = YES;
    [_live addSublayer:_liveLamp];
    [_live addSublayer:word];
    [_body addSublayer:_live];
}

/// The two displays of the large plate with their lines. Those that depend on its height follow in `fitRows:strip:duration:`.
- (void)buildDisplays {
    _mainFrame = LWDisplayFrame(LWDisplayCorner);
    _boardFrame = LWDisplayFrame(LWDisplayCorner);
    _mainClip = LWLayer(CGRectZero);
    _boardClip = LWLayer(CGRectZero);
    _mainClip.masksToBounds = _boardClip.masksToBounds = YES;
    // While a display changes its size, the part without dots yet has their mean color.
    _mainClip.backgroundColor = _boardClip.backgroundColor = [LWDotField restColor:_phosphor].CGColor;
    [_wide addSublayer:_boardFrame];
    [_wide addSublayer:_boardClip];
    _boardShade = LWDisplayShade(LWDisplayCorner);
    [_wide addSublayer:_boardShade];
    [_body addSublayer:_mainFrame];
    [_body addSublayer:_mainClip];
    _mainShade = LWDisplayShade(LWDisplayCorner);
    [_body addSublayer:_mainShade];
    _info = [LWDotField fieldWithColumns:LWWideColumns rows:LWInfoRows];
    _info.phosphor = _phosphor;
    [_mainClip addSublayer:_info];
    LWLine *(^line)(NSInteger, NSInteger, NSInteger, LWFace) = ^(NSInteger column, NSInteger row, NSInteger length, LWFace face) {
        LWLine *made = [LWLine lineAtColumn:column row:row length:length face:face down:NO];
        [self->_info.dots addSublayer:made];
        return made;
    };
    _kind = line(LWInset, 4, LWStateColumn - 2 - LWInset, LWFaceSmall);
    _state = line(LWStateColumn, 4, LWWideColumns - LWInset - LWStateColumn, LWFaceSmall);
    _name = line(LWInset, 11, LWTextColumns, LWFaceName);
    _episode = line(LWInset, 31, LWTextColumns, LWFaceSmall);
    _chapterLine = line(LWInset, 41, LWTextColumns, LWFaceSmall);
    _elapsed = line(LWInset, 51, LWRestColumn - 1 - LWInset, LWFaceNumber);
    _rest = line(LWRestColumn, 51, LWWideColumns - LWInset - LWRestColumn, LWFaceNumber);
    _word = line(LWRestColumn, 58, LWWideColumns - LWInset - LWRestColumn, LWFaceSmall);
    _seekPicture = [LWDotField pictureLayerAtColumn:LWInset row:67 columns:LWTextColumns rows:6];
    [_info.dots addSublayer:_seekPicture];
    _boardRows = _stripRows = 0;
    _board = _strip = nil;
}

/// Keys, captions, lamps and slots, and the areas that take the pointer without a look of their own.
- (void)buildKeys {
    CGSize size = LWKey.deckSize;
    CGRect area = {CGPointZero, size};
    __weak typeof(self) weak = self;
    LWKey *(^key)(LWKeyFinish, NSString *, void (^)(void)) = ^(LWKeyFinish finish, NSString *name, void (^action)(void)) {
        LWKey *made = [LWKey keyAt:area finish:finish name:name];
        made.action = action;
        return made;
    };
    _back = key(LWKeyGray, LWShelfPlayerWords.skipBack, ^{ [weak.player skipBack]; });
    _playKey = key(LWKeyYellow, @"", ^{ [weak.player toggleSound]; });
    _ahead = key(LWKeyGray, LWShelfPlayerWords.skipAhead, ^{ [weak.player skipAhead]; });
    _stop = key(LWKeyGray, NSLocalizedString(@"Stop", @""), ^{ [weak.player stop]; });
    _mute = key(LWKeyGray, NSLocalizedString(@"Mute", @"Player, key"), ^{ [weak.player toggleMute]; });
    _chapters = key(LWKeyGray, LWShelfPlayerWords.chaptersPage, ^{ [weak.player toggleChapters]; });
    _chat = key(LWKeyGray, NSLocalizedString(@"Open the chat of the broadcast", @"Player, key"), ^{ [weak openChat]; });
    _airPlay = key(LWKeyGray, @"AirPlay", ^{ [weak.player toggleSpeakers]; });
    _shelfButton = [LWRockerButton buttonAt:CGPointZero name:@""];
    _shelfButton.action = ^{ if (weak.shelfAction) weak.shelfAction(); };

    // What only a broadcast or only an episode needs lies in a layer of its own, below the keys both have.
    _liveKeys = [CALayer layer];
    _episodeKeys = [CALayer layer];
    [_wide addSublayer:_liveKeys];
    [_wide addSublayer:_episodeKeys];
    _liveBank = LWKeyBank(3);
    _episodeBank = LWKeyBank(5);
    [_liveKeys addSublayer:_liveBank];
    [_episodeKeys addSublayer:_episodeBank];
    _playSlot = LWKeyBank(1);
    [_narrow addSublayer:_playSlot];
    _slotOf = [NSMapTable strongToStrongObjectsMapTable];
    // Gives a key its caption, and where they are asked for a lamp and a slot of its own.
    void (^place)(LWKey *, CALayer *, NSString *, BOOL, BOOL) = ^(LWKey *made, CALayer *layer, NSString *text, BOOL lamp, BOOL alone) {
        if (alone) {
            CALayer *own = LWKeyBank(1);
            [layer addSublayer:own];
            [self->_slotOf setObject:own forKey:made];
        }
        [layer addSublayer:made.layer];
        made.caption = LWCaption(text, [self ink]);
        [layer addSublayer:made.caption];
        if (!lamp) return;
        made.lamp = [LWLamp lampAt:CGPointZero color:LWWhiteLight];
        [layer addSublayer:made.lamp];
    };
    place(_back, _episodeKeys, @"−15", NO, NO);
    place(_ahead, _episodeKeys, @"+30", NO, NO);
    // These two exist only while there is something to open. The plate below them is plain.
    _optional = [NSMapTable strongToStrongObjectsMapTable];
    _offered = [NSMutableSet set];
    for (LWKey *made in @[_chat, _chapters]) {
        CALayer *own = [CALayer layer];
        own.opacity = 0;
        [_wide addSublayer:own];
        [_optional setObject:own forKey:made];
    }
    place(_chat, [_optional objectForKey:_chat], @"CHAT", NO, YES);
    place(_chapters, [_optional objectForKey:_chapters], NSLocalizedString(@"CHAPTERS", @"Printed on the player, at most 8 letters"), YES, YES);
    place(_stop, _wide, NSLocalizedString(@"STOP", @"Printed on the player, at most 5 letters"), NO, NO);
    place(_mute, _wide, NSLocalizedString(@"MUTE", @"Printed on the player, at most 5 letters"), YES, NO);
    _mute.lamp.blinks = YES;
    place(_airPlay, _wide, @"AIRPLAY", YES, YES);
    [_body addSublayer:_playKey.layer];
    [_body addSublayer:_shelfButton.layer];
    _playLabel = LWCaption(@"PLAY", [self ink]);
    _playKey.caption = _playLabel;
    _shelfLabel = LWCaption(NSLocalizedString(@"SEPARATE", @"Printed on the player, at most 8 letters"), [self ink]);
    [_body addSublayer:_playLabel];
    [_body addSublayer:_shelfLabel];
    _shelfLamp = [LWLamp lampAt:CGPointZero color:LWWhiteLight];
    [_body addSublayer:_shelfLamp];

    // Each key takes up its color as soon as it goes down, and the one that was down springs up.
    _colorBank = LWKeyBank(3);
    [_wide addSublayer:_colorBank];
    NSArray<NSString *> *colors = @[@"AMBER", NSLocalizedString(@"BLUE", @"Printed on the player, at most 5 letters"), NSLocalizedString(@"WHITE", @"Printed on the player, at most 5 letters")];
    NSMutableArray<LWKey *> *colorKeys = [NSMutableArray array];
    for (NSUInteger index = 0; index < colors.count; index++) {
        LWPhosphor phosphor = LWKeyPhosphors[index];
        LWKey *made = key(LWKeyGray, @[@"Amber", NSLocalizedString(@"Blue", @"Player, color of the displays"), NSLocalizedString(@"White", @"Player, color of the displays")][index], ^{ [weak choosePhosphor:phosphor]; });
        made.actsAtOnce = YES;
        made.accessibilityRole = NSAccessibilityRadioButtonRole;
        place(made, _wide, colors[index], YES, NO);
        [colorKeys addObject:made];
    }
    _colorKeys = colorKeys;
    _colors = [LWRegion new];
    _colors.accessibilityRole = NSAccessibilityRadioGroupRole;
    _colors.accessibilityLabel = NSLocalizedString(@"Display color", @"Player, the three keys for it");
    _colors.accessibilityChildren = colorKeys;

    _cover = [LWRegion new];
    _cover.accessibilityRole = NSAccessibilityButtonRole;
    _cover.chosen = ^{ if (weak.sizeAction) weak.sizeAction(); };
    _cover.released = ^(CGPoint point) { if (point.x >= 0 && point.y >= 0 && weak.sizeAction) weak.sizeAction(); };
    _text = [LWRegion new];
    _text.accessibilityRole = NSAccessibilityStaticTextRole;
    _text.accessibilityLabel = NSLocalizedString(@"Now playing", @"Player, VoiceOver label of its display");
    _text.told = ^{ return [weak spokenText]; };
    _seek = [LWRegion new];
    _seek.accessibilityRole = NSAccessibilitySliderRole;
    _seek.accessibilityLabel = NSLocalizedString(@"Place in the episode", @"Player, VoiceOver label");
    _seek.told = ^{ return weak.player.length > 0 ? [LWShelfPlayerWords progressOfPlayer:weak.player] : @""; };
    _seek.pressed = _seek.dragged = ^(CGPoint point) { [weak seekTo:point ends:NO]; };
    _seek.released = ^(CGPoint point) { [weak seekTo:point ends:YES]; };
    _seek.stepped = ^(NSInteger direction) { if (direction > 0) [weak.player skipAhead]; else [weak.player skipBack]; };
    _analyzer = [LWRegion new];
    _analyzer.accessibilityRole = NSAccessibilityButtonRole;
    _analyzer.released = ^(CGPoint point) { [weak boardChosenAt:point]; };
    _analyzer.chosen = ^{ [weak boardChosenAt:CGPointMake(-1, -1)]; };
    for (LWControl *control in @[_back, _playKey, _ahead, _stop, _mute, _chapters, _chat, _airPlay, _shelfButton, _cover, _text, _seek, _analyzer, _colors]) [self adopt:control];
    for (LWKey *made in _colorKeys) {
        [self adopt:made];
        made.parent = _colors;
    }
}

/// Gives a control its place in what VoiceOver sees.
- (void)adopt:(LWControl *)control {
    __weak typeof(self) weak = self;
    control.parent = self;
    control.screenFrame = ^(CGRect part) { return [weak screenRect:part]; };
}

/// The modules stand elsewhere, or there are others: their controls belong to the device, and the ring follows.
- (void)speakersMoved {
    for (LWControl *control in _speakers.controls) [self adopt:control];
    [self keepFocus];
    [self renewToolTips];
}

- (NSRect)screenRect:(CGRect)part {
    CGRect place = CGRectOffset(part, _plate.origin.x, _plate.origin.y);
    NSRect inView = NSMakeRect(place.origin.x, self.bounds.size.height - CGRectGetMaxY(place), place.size.width, place.size.height);
    return self.window ? [self.window convertRectToScreen:[self convertRect:inView toView:nil]] : NSZeroRect;
}

// MARK: - Layout

- (CGFloat)widthForLarge:(BOOL)large {
    if (!large) return LWSmallWidth;
    return LWLargeWidth + (_player.state.showsSpeakers ? LWSpeakers.width : 0);
}

- (void)setPlate:(CGRect)plate large:(BOOL)large duration:(CFTimeInterval)duration {
    BOOL turns = large != _large;
    _plate = plate;
    _large = large;
    if (self.class.still && duration > 0) duration = 0.12;
    [self layOut:duration turning:turns mode:NO];
    [self showAll];
    // The other form has other controls, and the cover is in both.
    if (turns && _focused && ![self.controls containsObject:_focused]) [self focus:_released ? _shelfButton : _cover];
    [self keepFocus];
}

/// Places everything for the present plate. All measures come from the margin, the key and the rows of the displays.
/// `turning` says that the form changes, `mode` that the keys change between broadcast and episode.
- (void)layOut:(CFTimeInterval)duration turning:(BOOL)turning mode:(BOOL)mode {
    // The parts of the player keep to the width it has without its extension.
    CGFloat width = MIN(_plate.size.width, LWLargeWidth), height = _plate.size.height;
    CGSize key = LWKey.deckSize;
    BOOL large = _large;
    // Cover and displays have one size in the shelf and outside. A taller plate only has more free metal above the keys.
    CGFloat cover = large ? LWLargeCover : LWSmallCover;
    CGPoint corner = large ? CGPointMake(LWMargin, LWMargin) : CGPointMake((width - cover) / 2, (width - cover) / 2);
    CGRect coverRect = {corner, {cover, cover}}, main;
    CGFloat middle = width / 2, keyTop, keyLabel;
    CGPoint shelf, play, shelfLabel, live;
    CGFloat boardTop = 0;
    CGSize display;
    NSInteger boardRows = _boardRows, stripRows = _stripRows;
    if (large) {
        display = [LWDotField displaySizeWithColumns:LWWideColumns rows:LWInfoRows];
        main = (CGRect){{LWMargin, CGRectGetMaxY(coverRect) + LWMargin}, display};
        boardTop = CGRectGetMaxY(main) + LWMargin;
        keyLabel = height - LWMargin;
        keyTop = keyLabel - LWScaled(8) - LWScaled(10) - LWSlotWall - key.height;
        boardRows = LWBoardRows;
        play = CGPointMake(LWMetalEdge + LWSlotWall + (_broadcast ? 0 : LWBankStep), keyTop);
        // The lamp's upper edge lies on the line where the recess of the cover begins, and the lamp as far above the button as those of the keys.
        shelf = CGPointMake(width - LWMetalEdge - LWSlotWall - key.width / 2 - LWPushSize / 2, LWMetalEdge + LWLampRadius + LWLampRise);
        shelfLabel = CGPointMake(shelf.x + LWPushSize / 2, shelf.y + LWPushSize + LWScaled(10) + LWScaled(8));
        // LIVE stands left of the button at the right, above the chapters key: its lamp level with that lamp, its caption level with that caption.
        live = CGPointMake(shelfLabel.x - LWKeyStep, shelfLabel.y);
    } else {
        CGFloat bottom = height - LWScaled(12);
        shelfLabel = CGPointMake(middle, bottom);
        shelf = CGPointMake(middle - LWPushSize / 2, bottom - 2 * LWScaled(8) - LWPushSize);
        keyLabel = shelf.y - LWLampRise - LWLampRadius - LWScaled(11);
        keyTop = keyLabel - LWScaled(8) - LWScaled(9) - LWSlotWall - key.height;
        play = CGPointMake(middle - key.width / 2, keyTop);
        live = CGPointMake(middle, CGRectGetMaxY(coverRect) + LWScaled(31));
        CGFloat top = live.y + LWScaled(10);
        stripRows = (NSInteger)floor((keyTop - LWSlotWall - LWScaled(10) - top - 2 * LWDotPad) / LWDotPitch);
        display = [LWDotField displaySizeWithColumns:LWNarrowColumns rows:stripRows];
        main = (CGRect){{corner.x, top}, display};
    }
    [self fitRows:boardRows strip:stripRows duration:turning ? 0 : duration];
    CGPoint buttonWas = _shelfButton.layer.position, labelWas = _shelfLabel.position, lampWas = _shelfLamp.position;
    CGPoint playWas = _playKey.layer.position, playLabelWas = _playLabel.position, stopWas = _stop.layer.position, stopLabelWas = _stop.caption.position;
    CGPoint muteWas = _mute.layer.position, muteLabelWas = _mute.caption.position, muteLampWas = _mute.lamp.position;
    LWMove(duration, ^{
        self->_body.frame = self->_plate;
        self->_shadow.frame = CGRectInset(self->_plate, -LWShadowRoom, -LWShadowRoom);
        for (CALayer *all in @[self->_base, self->_edge]) all.frame = (CGRect){CGPointZero, self->_plate.size};
        // The light at the upper left has gone out before the extension begins.
        self->_sheen.frame = CGRectMake(0, 0, width, height);
        self->_coverFrame.frame = CGRectInset(coverRect, -LWFrameRoom, -LWFrameRoom);
        self->_coverPicture.frame = CGRectInset(coverRect, 4, 4);
        self->_coverGlass.frame = CGRectInset(coverRect, 3, 3);
        self->_mainFrame.frame = CGRectInset(main, -LWFrameRoom, -LWFrameRoom);
        self->_mainClip.frame = [LWDotField areaInDisplay:main];
        self->_live.frame = (CGRect){{live.x - self->_live.bounds.size.width / 2, live.y - LWLiveBaseline}, self->_live.bounds.size};
        self->_liveLamp.position = CGPointMake(self->_live.bounds.size.width / 2, LWLiveBaseline - (large ? shelfLabel.y - (shelf.y - LWLampRise) : LWLiveRise));
        self->_coverShade.frame = coverRect;
        self->_mainShade.frame = main;
        self->_playKey.area = (CGRect){play, key};
        self->_shelfButton.area = (CGRect){shelf, self->_shelfButton.area.size};
        LWPlaceCaption(self->_playLabel, play.x + key.width / 2, keyLabel);
        LWPlaceCaption(self->_shelfLabel, shelfLabel.x, shelfLabel.y);
        self->_shelfLamp.position = CGPointMake(shelf.x + LWPushSize / 2, shelf.y - LWLampRise);
    });
    if (turning) {
        LWHop(_shelfButton.layer, buttonWas, duration);
        LWHop(_shelfLabel, labelWas, duration);
        LWHop(_shelfLamp, lampWas, duration);
    }
    // The parts of one form keep their places when the other form takes over, and only fade.
    LWMove(turning ? 0 : duration, ^{
        if (large) {
            CGRect board = {{LWMargin, boardTop}, [LWDotField displaySizeWithColumns:LWWideColumns rows:boardRows]};
            self->_boardFrame.frame = CGRectInset(board, -LWFrameRoom, -LWFrameRoom);
            self->_boardClip.frame = [LWDotField areaInDisplay:board];
            self->_boardShade.frame = board;
            CGFloat right = width - LWMetalEdge - LWSlotWall - key.width, left = LWMetalEdge + LWSlotWall, step = LWBankStep, upper = keyTop - LWRowStep;
            self->_liveBank.frame = (CGRect){{LWMetalEdge, keyTop - LWSlotWall}, self->_liveBank.bounds.size};
            self->_episodeBank.frame = (CGRect){{LWMetalEdge, keyTop - LWSlotWall}, self->_episodeBank.bounds.size};
            void (^stand)(LWKey *, CGFloat, CGFloat) = ^(LWKey *made, CGFloat x, CGFloat top) {
                CALayer *slot = [self->_slotOf objectForKey:made];
                made.area = (CGRect){{x, top}, key};
                slot.frame = (CGRect){{x - LWSlotWall, top - LWSlotWall}, slot.bounds.size};
                made.lamp.position = CGPointMake(x + key.width / 2, top - LWSlotWall - LWLampRise);
                LWPlaceCaption(made.caption, x + key.width / 2, top + keyLabel - keyTop);
            };
            stand(self->_back, left, keyTop);
            stand(self->_ahead, play.x + step, keyTop);
            stand(self->_stop, play.x + (self->_broadcast ? 1 : 2) * step, keyTop);
            stand(self->_mute, play.x + (self->_broadcast ? 2 : 3) * step, keyTop);
            stand(self->_chapters, right - LWKeyStep, keyTop);
            stand(self->_chat, right - LWKeyStep, keyTop);
            stand(self->_airPlay, right, keyTop);
            for (NSUInteger index = 0; index < self->_colorKeys.count; index++) stand(self->_colorKeys[index], left + index * step, upper);
            self->_colorBank.frame = (CGRect){{LWMetalEdge, upper - LWSlotWall}, self->_colorBank.bounds.size};
            self->_colors.area = CGRectUnion(self->_colorKeys.firstObject.area, self->_colorKeys.lastObject.area);
            self->_cover.area = coverRect;
            self->_text.area = main;
            self->_seek.area = CGRectMake(main.origin.x + LWDotPad + 2 * LWInset, main.origin.y + LWDotPad + 2 * LWSeekRow, 2 * LWTextColumns, 2 * (LWInfoRows - LWSeekRow));
            self->_analyzer.area = board;
        } else {
            self->_playSlot.frame = (CGRect){{play.x - LWSlotWall, keyTop - LWSlotWall}, self->_playSlot.bounds.size};
            self->_text.area = main;
            self->_cover.area = coverRect;
        }
    });
    if (mode && large) {
        LWHop(_playKey.layer, playWas, duration);
        LWHop(_playLabel, playLabelWas, duration);
        LWHop(_stop.layer, stopWas, duration);
        LWHop(_stop.caption, stopLabelWas, duration);
        LWHop(_mute.layer, muteWas, duration);
        LWHop(_mute.caption, muteLabelWas, duration);
        LWHop(_mute.lamp, muteLampWas, duration);
    }
    LWFade(_liveKeys, _broadcast, mode ? duration : 0);
    LWFade(_episodeKeys, !_broadcast, mode ? duration : 0);
    LWFade(_wide, large, duration);
    BOOL extended = _plate.size.width > LWLargeWidth;
    if (large) [_speakers layOut:_plate.size keyTop:keyTop captionLine:keyLabel duration:extended && _extended ? duration : 0];
    _extended = extended;
    [_speakers openTo:_plate.size.width duration:duration];
    [self renewToolTips];
    LWFade(_info, large, duration);
    LWFade(_narrow, !large, duration);
    if (_strip) LWFade(_strip, !large, duration);
    [self restAfter:duration];
}

/// Lets what the present form does not show rest as soon as it has faded.
- (void)restAfter:(CFTimeInterval)duration {
    NSUInteger move = ++_move;
    _fades = duration > 0;
    [self hideUnseen];
    if (!_fades) return;
    __weak typeof(self) weak = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(duration * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [weak endMove:move]; });
}

- (void)endMove:(NSUInteger)move {
    if (move != _move) return;
    _fades = NO;
    [self hideUnseen];
}

/// Hides whatever moves without an end and is not seen: long texts and the blinking lamp. Without opacity alone they would go on.
- (void)hideUnseen {
    BOOL large = _awake && (_large || _fades), small = _awake && (!_large || _fades);
    LWWithoutAnimation(^{
        self->_info.hidden = self->_mute.lamp.hidden = !large;
        self->_strip.hidden = !small;
        self->_speakers.layer.hidden = !(large && (self->_extended || self->_fades));
    });
}

/// Makes the two fields anew whose rows depend on the height of the plate.
- (void)fitRows:(NSInteger)boardRows strip:(NSInteger)stripRows duration:(CFTimeInterval)duration {
    if (boardRows != _boardRows) {
        LWWithoutAnimation(^{ [self->_board removeFromSuperlayer]; });
        _board = [LWDotField fieldWithColumns:LWWideColumns rows:boardRows];
        _board.phosphor = _phosphor;
        _boardPicture = [LWDotField pictureLayerAtColumn:0 row:0 columns:LWWideColumns rows:boardRows];
        [_board.dots addSublayer:_boardPicture];
        LWWithoutAnimation(^{ [self->_boardClip addSublayer:self->_board]; });
        LWSlide(_board, _board.position.y + 2 * (_boardRows - boardRows), _boardRows ? duration : 0);
        _boardRows = boardRows;
    }
    if (stripRows != _stripRows) {
        float shown = _strip ? _strip.opacity : 0;
        LWWithoutAnimation(^{ [self->_strip removeFromSuperlayer]; });
        _stripRows = stripRows;
        _strip = [LWDotField fieldWithColumns:LWNarrowColumns rows:stripRows];
        _strip.phosphor = _phosphor;
        _strip.opacity = shown;
        NSInteger length = stripRows - self.stripBars - 3 * LWNarrowInset;
        // Turned lettering has its feet to the left, so the name stands at the right and the time at the left.
        _stripName = [LWLine lineAtColumn:LWNarrowColumns - LWNarrowSide - LWLineRows row:LWNarrowInset length:length face:LWFaceSmall down:YES];
        _stripTime = [LWLine lineAtColumn:LWNarrowSide - 1 row:LWNarrowInset length:length face:LWFaceNumber down:YES];
        // A state has the whole length, because the bars rest then.
        _stripWord = [LWLine lineAtColumn:LWNarrowSide + 1 row:LWNarrowInset length:stripRows - 2 * LWNarrowInset face:LWFaceSmall down:YES];
        _stripPicture = [LWDotField pictureLayerAtColumn:LWNarrowSide row:stripRows - LWNarrowInset - self.stripBars columns:4 * LWNarrowBars - 1 rows:self.stripBars];
        for (CALayer *part in @[_stripTime, _stripWord, _stripName, _stripPicture]) [_strip.dots addSublayer:part];
        LWWithoutAnimation(^{ [self->_mainClip addSublayer:self->_strip]; });
    }
}

/// The rows of the narrow display's analyzer: a quarter of the display, or less where the longest time needs the room.
- (NSInteger)stripBars { return MIN(_stripRows / 4, _stripRows - 3 * LWNarrowInset - LWLongTime); }

// MARK: - State

- (void)refresh:(BOOL)rebuilds {
    BOOL turns = _broadcast == (_player.episode != nil);
    _broadcast = !_player.episode;
    if (rebuilds) {
        LWWithoutAnimation(^{
            [self build];
            [self layOut:0 turning:NO mode:NO];
        });
    } else if (turns) {
        [self layOut:self.class.still ? 0.12 : LWModeDuration turning:NO mode:YES];
    }
    [self offerKeys:rebuilds ? 0 : self.class.still ? 0 : LWModeDuration];
    [self showAll];
    [self keepFocus];
}

/// Whether there is something to open with a key that exists only then: a chat that can be opened, or chapters.
- (BOOL)isUseful:(LWKey *)key { return key == _chat ? _player.chatAddress != nil : _player.chapters.count > 0; }

/// Lets the keys for chat and chapters appear or go. Where one is missing, nothing is left of it, and no other key moves.
- (void)offerKeys:(CFTimeInterval)duration {
    BOOL changes = NO;
    for (LWKey *key in _optional.keyEnumerator.allObjects) {
        BOOL useful = [self isUseful:key];
        if (useful == [_offered containsObject:key]) continue;
        changes = YES;
        if (useful) [_offered addObject:key]; else [_offered removeObject:key];
        if (!useful && _held == key) {
            // It goes away under a finger that holds it, which presses nothing.
            [key releaseAt:CGPointMake(-1, -1)];
            _held = nil;
        }
        LWFade([_optional objectForKey:key], useful, duration);
    }
    if (!changes) return;
    [self renewToolTips];
    NSAccessibilityPostNotification(self, NSAccessibilityLayoutChangedNotification);
}

/// Opens the chat of the broadcast in the browser.
- (void)openChat {
    NSURL *address = _player.chatAddress;
    if (address && self.opens) self.opens(address);
}

/// Gives all displays another color and remembers it.
- (void)choosePhosphor:(LWPhosphor)phosphor {
    _phosphor = _defaults.displayColor = phosphor;
    if (_shownPhosphor != phosphor) [self recolor];
    [self showAll];
}

/// Gives all displays the chosen color at once. What they show is written in it right after.
- (void)recolor {
    _shownPhosphor = _phosphor;
    for (CALayer *display in @[_mainClip, _boardClip]) LWGlowOver(display);
    if (!_picture) LWGlowOver(_coverPicture);
    // The fields of a form exist only once it has been shown.
    _info.phosphor = _board.phosphor = _strip.phosphor = _shownPhosphor;
    LWWithoutAnimation(^{ self->_mainClip.backgroundColor = self->_boardClip.backgroundColor = [LWDotField restColor:self->_shownPhosphor].CGColor; });
    [_speakers recolor:_phosphor];
}

/// The bars go on without sound, but dim. Lists and messages keep their light.
- (void)showDimmed {
    BOOL soft = _dimmed != _player.isMuted && !self.class.still;
    _dimmed = _player.isMuted;
    LWMove(soft ? LWGlowDuration : 0, ^{
        self->_boardPicture.opacity = self->_dimmed && self->_bars ? LWMutedLight : 1;
        self->_stripPicture.opacity = self->_dimmed ? LWMutedLight : 1;
    });
}

/// The state in a few words.
- (NSString *)stateText {
    switch (_player.state.sound) {
        case LWShelfPlayerSoundNone: return @"";
        case LWShelfPlayerSoundPlaying: return _player.isMuted ? NSLocalizedString(@"Muted", @"Player, on its display") : NSLocalizedString(@"Playing", @"Player, on its display");
        case LWShelfPlayerSoundPaused: return NSLocalizedString(@"Paused", @"Player, on its display");
        case LWShelfPlayerSoundConnecting: return NSLocalizedString(@"Connecting…", @"Player");
        case LWShelfPlayerSoundReconnecting: return NSLocalizedString(@"Reconnecting", @"Player");
        case LWShelfPlayerSoundMissing: return NSLocalizedString(@"No connection", @"Player, on its display");
        case LWShelfPlayerSoundEnded: return NSLocalizedString(@"Ended", @"Player, on its display");
    }
}

/// What the second display says instead of its bars, or nil.
- (NSString *)message {
    return [LWShelfPlayerWords messageOfPlayer:_player] ?: _defaults.showsSpectrumAnalyzer || self.showsList ? nil : NSLocalizedString(@"The analyzer is off", @"Player, on its display");
}

/// Whether nothing comes in and a press tries again.
- (BOOL)offersRetry { return _player.state.sound == LWShelfPlayerSoundMissing; }

/// Whether the chapters stand in place of the bars.
- (BOOL)showsList { return _player.state.showsChapters && _player.chapters.count > 0; }

- (BOOL)isPlaying { return _player.state.sound == LWShelfPlayerSoundPlaying; }
- (BOOL)isPaused { return _player.state.sound == LWShelfPlayerSoundPaused; }

/// Whether long texts end in an ellipsis. A paused player is quiet to the eye as well.
- (BOOL)keepsStill { return self.class.still || self.isPaused; }

/// What VoiceOver reads of the first display.
- (NSString *)spokenText {
    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    for (NSString *part in @[_player.name ?: @"", self.titleText, [LWShelfPlayerWords textOfListeners:_player.listenerCount], self.stateText, [LWShelfPlayerWords textOfTime:_player.heardTime]]) {
        if (part.length) [parts addObject:part];
    }
    return [parts componentsJoinedByString:@", "];
}

/// The line below the name: the episode, or who makes the broadcast.
- (NSString *)titleText { return (_player.episode ? _player.episode.title : _player.creator) ?: @""; }

/// The cover, or nil for the initial letter of the podcast.
- (void)setPicture:(id)picture {
    if (_picture == picture) return;
    _picture = picture;
    if (!self.class.still && _awake) LWGlowOver(_coverPicture);
    LWWithoutAnimation(^{ self->_coverPicture.contents = picture ?: [self emptyCover]; });
}

/// Shows everything that changes only with the player's state.
- (void)showAll {
    BOOL still = self.keepsStill, live = _broadcast, playing = self.isPlaying, paused = self.isPaused;
    LWPhosphor phosphor = _phosphor;
    LWTone quiet = self.class.strong ? LWToneNormal : LWToneDim;
    NSString *name = _player.name ?: @"";
    [_kind show:live ? NSLocalizedString(@"Live broadcast", @"Player, on its display") : NSLocalizedString(@"Episode", @"Player, on its display") tone:quiet phosphor:phosphor alignment:LWTextLeft still:YES];
    [_state show:self.stateText tone:LWToneNormal phosphor:phosphor alignment:LWTextRight still:YES];
    [_name show:name tone:LWToneBright phosphor:phosphor alignment:LWTextLeft still:still];
    [_episode show:self.titleText tone:LWToneNormal phosphor:phosphor alignment:LWTextLeft still:still];
    NSInteger listeners = live ? _player.listenerCount : 0;
    if (listeners != _listeners && _awake) for (LWLine *line in @[_rest, _word]) LWGlowOver(line);
    _listeners = listeners;
    LWWithoutAnimation(^{
        self->_word.hidden = listeners <= 0;
        self->_seekPicture.hidden = live;
        // A broadcast has neither chapters nor a line for its place, so its lines stand further apart.
        CGFloat row = live ? 59 : 51;
        self->_name.position = CGPointMake(LWInset, live ? 17 : 11);
        self->_episode.position = CGPointMake(LWInset, live ? 41 : 31);
        self->_elapsed.position = CGPointMake(LWInset, row);
        self->_rest.position = CGPointMake(live ? LWRestColumn - 60 : LWRestColumn, row);
        self->_word.position = CGPointMake(LWRestColumn, row + 7);
        self->_coverPicture.contents = self->_picture ?: [self emptyCover];
    });
    if (live) {
        NSString *word = listeners == 1 ? NSLocalizedString(@"listener", @"Player, behind a count of 1") : NSLocalizedString(@"listeners", @"Player, behind a count");
        [_word show:word tone:quiet phosphor:phosphor alignment:LWTextRight still:YES];
        [_rest show:listeners > 0 ? @(listeners).stringValue : @"" tone:LWToneNormal phosphor:phosphor alignment:LWTextRight still:YES];
    }
    // On air it blinks calmly. A paused player is quiet to the eye.
    _liveLamp.blinks = playing;
    _liveLamp.lit = live && (playing || paused);
    _playKey.latched = _player.offersPause;
    _playKey.accessibilityLabel = [LWShelfPlayerWords labelOfButton:_player];
    _playKey.enabled = _player.state.canPlay;
    _chapters.latched = self.showsList;
    // Its lamp blinks as long as it stays down.
    _mute.latched = _player.isMuted;
    for (NSUInteger index = 0; index < _colorKeys.count; index++) {
        _colorKeys[index].latched = LWKeyPhosphors[index] == phosphor;
        _colorKeys[index].accessibilityValue = @(_colorKeys[index].latched);
    }
    _mute.accessibilityValue = _player.isMuted ? NSLocalizedString(@"On", @"Player, VoiceOver value of a key") : NSLocalizedString(@"Off", @"Player, VoiceOver value of a key");
    _chapters.accessibilityValue = [self wordForOpen:self.showsList];
    _cover.accessibilityLabel = _large ? NSLocalizedString(@"Make the player smaller", @"Player, VoiceOver label of the cover") : NSLocalizedString(@"Make the player larger", @"Player, VoiceOver label of the cover");
    [self showSound];
    [_stripName show:name tone:quiet phosphor:phosphor alignment:LWTextLeft still:still];
    _seek.enabled = !live && _player.length > 0;
    _second = -1;
    _resting = NO;
    [self showTime];
    [self showBoard];
    [self renewLines];
    [self showDimmed];
    [self runClock];
}

/// Whether something is open, for VoiceOver.
- (NSString *)wordForOpen:(BOOL)open { return open ? NSLocalizedString(@"Open", @"Player, VoiceOver value of a key") : NSLocalizedString(@"Closed", @"Player, VoiceOver value of a key"); }

- (void)showSound {
    // The key stays down while the extension is open, and its lamp with it. With the extension closed the lamp still says that speakers play.
    BOOL speakers = _sound.reachesSpeakers, shown = _player.state.showsSpeakers;
    _airPlay.latched = shown;
    _airPlay.lamp.lit = shown || speakers;
    NSString *open = [self wordForOpen:shown];
    _airPlay.accessibilityValue = speakers ? [NSString stringWithFormat:@"%@, %@", open, NSLocalizedString(@"speakers playing", @"Player, VoiceOver value of the AirPlay key")] : open;
    [_speakers show];
}

/// Tells what the second display is right now, and gives VoiceOver the open chapters one by one.
- (void)renewLines {
    BOOL list = self.showsList && !self.message;
    _analyzer.accessibilityRole = list ? NSAccessibilityListRole : NSAccessibilityButtonRole;
    if (self.offersRetry) _analyzer.accessibilityLabel = [NSString stringWithFormat:@"%@ %@", self.message, LWShelfPlayerWords.tryAgain];
    else _analyzer.accessibilityLabel = self.message ?: list ? LWShelfPlayerWords.chaptersPage : NSLocalizedString(@"Change Sound Bar Style", @"VoiceOver label of the analyzer");
    _analyzer.accessibilityValue = !_bars ? nil : _defaults.spectrumStyle == LWSpectrumStyleFromTheMiddle ? NSLocalizedString(@"From the Middle", @"") : NSLocalizedString(@"From the Bottom", @"");
    NSArray<LWEpisodeChapter *> *chapters = list ? _player.chapters : nil;
    if (chapters == _linesOf || [chapters isEqualToArray:_linesOf ?: @[]]) return;
    _linesOf = chapters;
    if (!list) {
        _lines = nil;
        _chosenLine = -1;
        _analyzer.accessibilityChildren = nil;
        return;
    }
    __weak typeof(self) weak = self;
    NSMutableArray<LWRegion *> *lines = [NSMutableArray array];
    for (LWEpisodeChapter *chapter in chapters) {
        LWRegion *line = [LWRegion new];
        line.accessibilityRole = NSAccessibilityButtonRole;
        line.accessibilityLabel = chapter.title;
        line.accessibilityValue = [LWShelfPlayerWords textOfTime:chapter.start];
        NSTimeInterval start = chapter.start;
        line.chosen = ^{ [weak.player jumpTo:start]; };
        [self adopt:line];
        line.parent = _analyzer;
        [lines addObject:line];
    }
    _lines = lines;
    _analyzer.accessibilityChildren = lines;
    [self placeLines];
}

/// The lines in sight share the whole display, the first and the last one reach to its edges. A chapter out of sight has the
/// nearest line, so that VoiceOver never points beside the display.
- (void)placeLines {
    NSInteger first = self.firstLine, rows = self.lineRows, pitch = self.linePitch;
    CGRect board = _analyzer.area;
    [_lines enumerateObjectsUsingBlock:^(LWRegion *line, NSUInteger index, BOOL *stop) {
        (void)stop;
        NSInteger row = MIN(MAX((NSInteger)index - first, 0), rows - 1);
        CGFloat top = row == 0 ? 0 : LWDotPad + 2 * (LWInset - 1 + row * pitch);
        CGFloat bottom = row == rows - 1 ? board.size.height : LWDotPad + 2 * (LWInset - 1 + (row + 1) * pitch);
        line.area = CGRectMake(board.origin.x, board.origin.y + top, board.size.width, bottom - top);
    }];
}

/// Shows what moves on each second.
- (void)showTime {
    NSTimeInterval length = _player.length, position = _drag >= 0 ? _drag * length : _player.heardTime;
    long second = lround(floor(position));
    if (second == _second) return;
    _second = second;
    LWPhosphor phosphor = _phosphor;
    LWTone quiet = self.class.strong ? LWToneNormal : LWToneDim;
    NSString *time = [LWShelfPlayerWords textOfTime:position];
    [_elapsed show:time tone:LWToneBright phosphor:phosphor alignment:LWTextLeft still:YES];
    BOOL counts = self.isPlaying || self.isPaused;
    [_stripTime show:counts ? time : @"" tone:LWToneBright phosphor:phosphor alignment:LWTextLeft still:YES];
    [_stripWord show:counts ? @"" : self.stateText tone:LWToneBright phosphor:phosphor alignment:LWTextLeft still:self.class.still];
    if (_broadcast) {
        [_chapterLine show:@"" tone:LWToneNormal phosphor:phosphor alignment:LWTextLeft still:YES];
        return;
    }
    NSArray<LWEpisodeChapter *> *chapters = _player.chapters;
    NSUInteger number = 0;
    // A jump to the start of a chapter may land just before it.
    for (LWEpisodeChapter *chapter in chapters) number += chapter.start <= position + 0.5;
    NSString *line = number ? [NSString stringWithFormat:@"%lu/%lu %@", number, chapters.count, chapters[number - 1].title] : @"";
    [_chapterLine show:line tone:quiet phosphor:phosphor alignment:LWTextLeft still:self.keepsStill];
    // Nobody may know how long the episode is.
    NSString *rest = length > 0 ? [@"-" stringByAppendingString:[LWShelfPlayerWords textOfTime:length - position]] : @"";
    [_rest show:rest tone:LWToneNormal phosphor:phosphor alignment:LWTextRight still:YES];
    LWDotPicture *bar = [[LWDotPicture alloc] initWithColumns:LWTextColumns rows:6 phosphor:phosphor];
    [bar lightColumn:0 row:2 width:LWTextColumns height:2 tone:LWToneDim strength:0.55];
    if (length > 0) {
        for (LWEpisodeChapter *chapter in chapters) {
            if (chapter.start > 0 && chapter.start < length) [bar lightColumn:lround(chapter.start / length * (LWTextColumns - 3)) + 1 row:0 width:1 height:1 tone:LWToneNormal strength:1];
        }
        NSInteger place = lround(MIN(position / length, 1) * (LWTextColumns - 3));
        [bar lightColumn:0 row:2 width:place height:2 tone:LWToneNormal strength:1];
        [bar lightColumn:place - 1 row:0 width:5 height:6 tone:LWToneGhost strength:1];
        [bar lightColumn:place row:0 width:3 height:6 tone:LWTonePeak strength:1];
    }
    LWWithoutAnimation(^{ self->_seekPicture.contents = bar.image; });
    if (self.showsList && self.presentLine != _shownChapter) [self showBoard];
}

/// Shows the second display: a message, the chapters, or the bars.
- (void)showBoard {
    LWPhosphor phosphor = _phosphor;
    NSString *message = self.message;
    BOOL list = self.showsList && !message, off = !_defaults.showsSpectrumAnalyzer, middle = _defaults.spectrumStyle == LWSpectrumStyleFromTheMiddle;
    _bars = !message && !list;
    if (_large) {
        LWDotPicture *board = [[LWDotPicture alloc] initWithColumns:LWWideColumns rows:_boardRows phosphor:phosphor];
        if (list) [self drawListInto:board];
        else if (message) [self draw:message into:board];
        else LWDrawBars(board, _levels, LWWideBars, LWBarInset, LWBarInset, _boardRows - 2 * LWBarInset, middle);
        LWWithoutAnimation(^{ self->_boardPicture.contents = board.image; });
        return;
    }
    LWDotPicture *strip = [[LWDotPicture alloc] initWithColumns:4 * LWNarrowBars - 1 rows:self.stripBars phosphor:phosphor];
    if (!off && !message) LWDrawBars(strip, _levels, LWNarrowBars, 0, 0, self.stripBars, middle);
    LWWithoutAnimation(^{ self->_stripPicture.contents = strip.image; });
}

/// Writes the chapters in sight. The one that is heard is the brightest, and the one the arrows chose lies on a lit ground.
- (void)drawListInto:(LWDotPicture *)board {
    NSInteger pitch = self.linePitch, now = self.presentLine;
    if (now != _shownChapter && _chosenLine < 0) _scrolled = -1;
    _shownChapter = now;
    NSInteger first = self.firstLine;
    for (NSInteger index = first; index < first + self.lineRows; index++) {
        LWEpisodeChapter *chapter = _player.chapters[(NSUInteger)index];
        LWTone tone = index == now ? LWTonePeak : LWToneNormal;
        NSString *time = [LWShelfPlayerWords textOfTime:chapter.start], *title = chapter.title;
        NSUInteger room = LWListColumns - time.length;
        if (title.length > room) title = [[title substringToIndex:[title rangeOfComposedCharacterSequenceAtIndex:room - 1].location] stringByAppendingString:@"…"];
        NSInteger row = LWInset + (index - first) * pitch;
        if (index == _chosenLine) [board lightColumn:LWInset - 2 row:row - 1 width:LWTextColumns + 4 height:LWGlyphRows + 2 tone:LWToneDim strength:0.45];
        [board write:@(index + 1).stringValue column:LWInset row:row size:1 tone:index == now ? LWTonePeak : LWToneDim];
        [board write:title column:LWInset + 14 row:row size:1 tone:tone];
        [board write:time column:LWWideColumns - LWInset - [LWDotPicture columnsOfText:time size:1] row:row size:1 tone:tone];
    }
    [self placeLines];
}

/// Writes a message in the middle, with a lit key below it where a press tries again.
- (void)draw:(NSString *)message into:(LWDotPicture *)board {
    BOOL retry = self.offersRetry, quiet = [LWShelfPlayerWords messageOfPlayer:_player] == nil;
    NSInteger row = _boardRows / 2 - (retry ? 13 : 4), columns = [LWDotPicture columnsOfText:message size:1];
    [board write:message column:(LWWideColumns - columns) / 2 row:row size:1 tone:quiet ? LWToneDim : LWToneBright];
    if (!retry) return;
    NSString *word = LWShelfPlayerWords.tryAgain;
    NSInteger wide = [LWDotPicture columnsOfText:word size:1], left = (LWWideColumns - wide) / 2;
    [board lightColumn:left - 6 row:row + 13 width:wide + 12 height:13 tone:LWToneBright strength:1];
    [board write:word column:left row:row + 16 size:1 tone:LWToneGhost];
}

/// How many lines the open list has.
- (NSInteger)lineCount { return (NSInteger)_player.chapters.count; }

/// The chapter that is heard, or -1 before the first one begins.
- (NSInteger)presentLine { return _player.chapterIndex == NSNotFound ? -1 : (NSInteger)_player.chapterIndex; }

/// How many lines the second display shows at once.
- (NSInteger)lineRows { return MIN((_boardRows - 2 * LWInset + 2) / 9, self.lineCount); }

/// The first line in sight. The chapters follow the present one until they are scrolled.
- (NSInteger)firstLine {
    NSInteger present = self.presentLine - self.lineRows / 2;
    return MAX(MIN(_scrolled >= 0 ? _scrolled : present, self.lineCount - self.lineRows), 0);
}

/// The rows from one line to the next: more air where the display is tall.
- (NSInteger)linePitch { return MIN(MAX((_boardRows - 2 * LWInset + 2) / MAX(self.lineRows, 1), 9), 16); }

// MARK: - Clock

- (void)setAwake:(BOOL)awake {
    if (_awake == awake) return;
    _awake = awake;
    [self hideUnseen];
    [self runClock];
}

/// Whether bars move in the present form at all.
- (BOOL)wantsBars { return _defaults.showsSpectrumAnalyzer && !self.class.still && !(_large && self.showsList); }

/// Bars and levels run while the device is seen and either plays or its bars still fall. Without bars one beat a second is enough for the time.
- (void)runClock {
    BOOL playing = _awake && self.isPlaying, wants = self.wantsBars, listens = playing && wants;
    if (listens && !_watch) {
        LWLevels *levels = _levels;
        _watch = [_player watchLevels:^(NSArray<NSNumber *> *bands) { [levels take:bands]; }];
    } else if (!listens && _watch) {
        [_player stopWatchingLevels:_watch];
        _watch = nil;
    }
    BOOL quick = _awake && wants && (playing || !_levels.silent);
    if (!quick) {
        [_clock invalidate];
        _clock = nil;
        // Bars nobody sees falling are gone when they are seen again.
        if (!_levels.silent) {
            for (NSUInteger band = 0; band < LWBandCount; band++) _levels->bands[band] = _levels->peaks[band] = 0;
            [_levels advanceTo:CACurrentMediaTime() sounding:NO];
            if (_bars) [self showBoard];
        }
    } else if (!_clock) {
        NSScreen *screen = self.window.screen ?: NSScreen.mainScreen;
        _clock = [screen displayLinkWithTarget:self selector:@selector(beat:)];
        _clock.preferredFrameRateRange = CAFrameRateRangeMake(LWPicturesPerSecond, LWPicturesPerSecond, LWPicturesPerSecond);
        [_clock addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
    }
    [self runSecondHand:playing && !quick];
}

/// Shows the time once a second, right after it reads differently.
- (void)runSecondHand:(BOOL)runs {
    if (runs == (_secondHand != nil)) return;
    if (!runs) {
        [_secondHand invalidate];
        _secondHand = nil;
        return;
    }
    NSTimeInterval first = 1 - fmod(_player.heardTime, 1) + 0.02;
    __weak typeof(self) weak = self;
    _secondHand = [[NSTimer alloc] initWithFireDate:[NSDate dateWithTimeIntervalSinceNow:first] interval:1 repeats:YES block:^(NSTimer *timer) {
        (void)timer;
        [weak showTime];
    }];
    _secondHand.tolerance = 0.1;
    [NSRunLoop.mainRunLoop addTimer:_secondHand forMode:NSRunLoopCommonModes];
}

- (void)beat:(CADisplayLink *)clock { [self tickAt:clock.targetTimestamp]; }

- (void)tickAt:(CFTimeInterval)time {
    _frames++;
    BOOL sounding = self.isPlaying && self.wantsBars;
    [_levels advanceTo:time sounding:sounding];
    [self showTime];
    // Fallen bars are drawn once more and then left alone.
    BOOL resting = _levels.silent && !sounding;
    if (_bars && !(resting && _resting)) [self showBoard];
    _resting = resting;
    if (!sounding) [self runClock];
}

// MARK: - Input

/// Shows the time below the pointer, and goes there as soon as it lets go.
- (void)seekTo:(CGPoint)point ends:(BOOL)ends {
    if (!_seek.enabled) return;
    _drag = MIN(MAX((point.x - 3) / (2 * (LWTextColumns - 3)), 0), 1);
    _second = -1;
    if (!ends) { [self showTime]; return; }
    double share = _drag;
    _drag = -1;
    [_player jumpTo:share * _player.length];
    [self showTime];
}

/// A click into the second display: try again, a chapter, or the other style of the bars.
- (void)boardChosenAt:(CGPoint)point {
    if (point.x > _analyzer.area.size.width || point.y > _analyzer.area.size.height) return;
    if (self.offersRetry) { [_player toggleSound]; return; }
    if (self.message) return;
    if (_bars) {
        // The notice about it shows the other style.
        _defaults.spectrumStyle = _defaults.spectrumStyle == LWSpectrumStyleFromTheMiddle ? LWSpectrumStyleFromTheFloor : LWSpectrumStyleFromTheMiddle;
        return;
    }
    if (point.x < 0) { [self playLine:_chosenLine]; return; }
    NSInteger row = (NSInteger)floor(((point.y - LWDotPad) / 2 - LWInset + 1) / self.linePitch);
    // Beside the lines the nearest one in sight is meant, as in `placeLines`.
    [self playLine:self.firstLine + MIN(MAX(row, 0), self.lineRows - 1)];
}

/// Goes to the start of a chapter. Nothing happens for one that is not there.
- (void)playLine:(NSInteger)index {
    if (index < 0 || index >= self.lineCount) return;
    _scrolled = _chosenLine = -1;
    [_player jumpTo:_player.chapters[(NSUInteger)index].start];
    [self showBoard];
}

/// Moves the choice in the open list by one line and keeps it in sight. Returns whether the key was one of the two arrows.
- (BOOL)moveLine:(unichar)key {
    if (_focused != _analyzer || !_lines || (key != NSUpArrowFunctionKey && key != NSDownArrowFunctionKey)) return NO;
    NSInteger from = _chosenLine >= 0 ? _chosenLine : self.presentLine;
    _chosenLine = MIN(MAX(from + (key == NSDownArrowFunctionKey ? 1 : -1), 0), self.lineCount - 1);
    NSInteger first = self.firstLine;
    _scrolled = MIN(MAX(first, _chosenLine - self.lineRows + 1), _chosenLine);
    [self showBoard];
    NSAccessibilityPostNotification(_lines[(NSUInteger)_chosenLine], NSAccessibilityFocusedUIElementChangedNotification);
    return YES;
}

/// Scrolls the open list by whole lines.
- (void)scrollWheel:(NSEvent *)event {
    CGPoint place = [self placeOf:event];
    if (_large && place.x > LWLargeWidth) { [_speakers scroll:event at:place]; return; }
    if (!_large || _bars || self.message || !CGRectContainsPoint(_analyzer.area, place)) { [super scrollWheel:event]; return; }
    if (event.phase == NSEventPhaseBegan) _wheel = 0;
    _wheel -= event.scrollingDeltaY * (event.hasPreciseScrollingDeltas ? 1.0 / (2 * self.linePitch) : 1);
    NSInteger lines = (NSInteger)trunc(_wheel);
    if (lines == 0) return;
    _wheel -= lines;
    _scrolled = MIN(MAX(self.firstLine + lines, 0), self.lineCount - self.lineRows);
    [self showBoard];
}

- (NSArray<LWControl *> *)controls {
    if (!_large) return @[_cover, _text, _playKey, _shelfButton];
    // Outside of the shelf there is no other form the cover could change to.
    NSMutableArray<LWControl *> *own = [NSMutableArray arrayWithArray:_released ? @[] : @[_cover]];
    [own addObjectsFromArray:_broadcast ? @[_shelfButton, _text, _analyzer] : @[_shelfButton, _text, _seek, _analyzer]];
    [own addObjectsFromArray:_colorKeys];
    [own addObjectsFromArray:_broadcast ? @[_playKey, _stop, _mute] : @[_back, _playKey, _ahead, _stop, _mute]];
    for (LWKey *key in @[_chat, _chapters]) if ([_offered containsObject:key]) [own addObject:key];
    [own addObject:_airPlay];
    return _player.state.showsSpeakers ? [own arrayByAddingObjectsFromArray:_speakers.controls] : own;
}

- (NSArray<LWModule *> *)modules { return _large && _player.state.showsSpeakers ? _speakers.shown : @[]; }

/// Where on the plate an event lies.
- (CGPoint)placeOf:(NSEvent *)event {
    NSPoint point = [self convertPoint:event.locationInWindow fromView:nil];
    return CGPointMake(point.x - _plate.origin.x, self.bounds.size.height - point.y - _plate.origin.y);
}

- (NSView *)hitTest:(NSPoint)point {
    NSPoint inside = [self convertPoint:point fromView:self.superview];
    return CGRectContainsPoint(_plate, CGPointMake(inside.x, self.bounds.size.height - inside.y)) ? self : nil;
}

- (BOOL)acceptsFirstMouse:(NSEvent *)event { (void)event; return YES; }
- (BOOL)mouseDownCanMoveWindow { return NO; }

/// The control below a point of the plate that takes the pointer itself, or nil.
- (LWControl *)controlAt:(CGPoint)place {
    for (LWControl *control in self.controls) {
        // On the small device only the keys act for themselves. Everything else opens it.
        if (control == _text || (control == _cover && !_large) || !CGRectContainsPoint(control.area, place)) continue;
        if (control == _shelfButton && hypot(place.x - CGRectGetMidX(control.area), place.y - CGRectGetMidY(control.area)) > LWPushSize / 2) continue;
        return control;
    }
    return nil;
}

- (BOOL)keepsDragOfPress:(NSEvent *)press {
    CGPoint place = [self placeOf:press];
    return [self controlAt:place] != nil || (_large && CGRectContainsPoint(_text.area, place));
}

/// The shelf moves its window with this press, so it opens nothing any more, wherever it ends.
- (void)pressBecameWindowDrag { _moved = YES; }

- (void)mouseDown:(NSEvent *)event {
    CGPoint place = [self placeOf:event];
    [self focus:nil];
    _pressPoint = NSEvent.mouseLocation;
    _press = event;
    _pressed = YES;
    _moved = NO;
    _held = [self controlAt:place];
    if (_held.enabled) [_held pressAt:place];
}

- (void)mouseDragged:(NSEvent *)event {
    if (_held) { if (_held.enabled) [_held dragTo:[self placeOf:event]]; return; }
    if (!_pressed || !_released || _moved) return;
    // The displays of the large device are no handle.
    CGPoint place = [self placeOf:event];
    if (_large && CGRectContainsPoint(_text.area, place)) return;
    NSPoint now = NSEvent.mouseLocation;
    if (hypot(now.x - _pressPoint.x, now.y - _pressPoint.y) <= LWDragThreshold) return;
    _moved = YES;
    // The system moves the window from here on, so the pointer keeps its place on the device at every edge of the screen.
    [self.window performWindowDragWithEvent:_press];
}

- (void)mouseUp:(NSEvent *)event {
    LWControl *held = _held;
    BOOL opens = _pressed && !held && !_moved && !_large;
    if (opens && hypot(NSEvent.mouseLocation.x - _pressPoint.x, NSEvent.mouseLocation.y - _pressPoint.y) > LWDragThreshold) opens = NO;
    _held = nil;
    _pressed = NO;
    _press = nil;
    if (held.enabled) [held releaseAt:[self placeOf:event]];
    if (opens && self.sizeAction) self.sizeAction();
}

// MARK: - Keyboard

- (BOOL)acceptsFirstResponder { return YES; }
- (BOOL)canBecomeKeyView { return YES; }

- (BOOL)becomeFirstResponder {
    NSEvent *event = NSApp.currentEvent;
    BOOL tabs = event.type == NSEventTypeKeyDown && [@[@"\t", @"\x19"] containsObject:event.characters ?: @""];
    NSArray<LWControl *> *stops = self.stops;
    if (tabs && !_focused) [self focus:event.modifierFlags & NSEventModifierFlagShift ? stops.lastObject : stops.firstObject];
    return YES;
}

- (BOOL)resignFirstResponder {
    [self focus:nil];
    return YES;
}

- (BOOL)pressesFocus { return _focused != nil && self.window.firstResponder == self; }

- (CGRect)areaOfPart:(LWDevicePart)part {
    LWControl *control = part == LWDevicePartCover ? _cover : part == LWDevicePartPlay ? _playKey : part == LWDevicePartBack ? _back : part == LWDevicePartAhead ? _ahead : _airPlay;
    return [self.controls containsObject:control] ? CGRectOffset(control.area, _plate.origin.x, _plate.origin.y) : CGRectNull;
}

/// Where the tabulator stops.
- (NSArray<LWControl *> *)stops {
    return [self.controls filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(LWControl *control, id unused) {
        (void)unused;
        // The three color keys are one stop, and the arrows move among them.
        if ([self->_colorKeys containsObject:(LWKey *)control] && !((LWKey *)control).latched) return NO;
        return control.enabled && ![control.accessibilityRole isEqualToString:NSAccessibilityStaticTextRole];
    }]];
}

/// The ring follows a control that moved. One that is gone hands the focus to a key that is always there: the cover, which is no
/// control outside the shelf, to the one that puts the player back, any other to its neighbor, the AirPlay key.
- (void)keepFocus {
    if (!_focused) return;
    BOOL gone = ![self.controls containsObject:_focused];
    if (gone) [self focus:_focused == _cover ? _shelfButton : _large ? _airPlay : _playKey]; else [self placeRing];
}

/// Puts the focus and the ring on a control, or takes both away.
- (void)focus:(LWControl *)control {
    if (_focused == control) return;
    if (_focused == _analyzer && _chosenLine >= 0) {
        _scrolled = _chosenLine = -1;
        [self showBoard];
    }
    _focused = control;
    [self placeRing];
    if (control) NSAccessibilityPostNotification(control, NSAccessibilityFocusedUIElementChangedNotification);
}

- (void)placeRing {
    LWControl *control = _focused;
    LWWithoutAnimation(^{
        self->_focusRing.hidden = control == nil;
        if (!control) return;
        BOOL round = control == self->_shelfButton;
        self->_focusRing.frame = CGRectInset(control.area, round ? -3 : -6, round ? -3 : -6);
        self->_focusRing.cornerRadius = round ? LWPushSize / 2 + 3 : 11;
    });
}

- (void)keyDown:(NSEvent *)event {
    unichar key = event.charactersIgnoringModifiers.length ? [event.charactersIgnoringModifiers characterAtIndex:0] : 0;
    if ([_focused takeKey:key] || [self moveColor:key] || [self moveLine:key]) return;
    switch (key) {
        case NSTabCharacter: [self tabBy:1]; return;
        case NSBackTabCharacter: [self tabBy:-1]; return;
        case ' ': if (_focused) [_focused accessibilityPerformPress]; else [_player toggleSound]; return;
        case NSLeftArrowFunctionKey: if (_player.episode) [_player skipBack]; else if (!_released) [super keyDown:event]; return;
        case NSRightArrowFunctionKey: if (_player.episode) [_player skipAhead]; else if (!_released) [super keyDown:event]; return;
        case 0x1B: if (!self.escapeAction || !self.escapeAction()) [self focus:nil]; return;
        default: [super keyDown:event];
    }
}

/// Goes to the next or the last stop. At the end the window takes over, and where it has nothing else the round begins anew.
- (void)tabBy:(NSInteger)step {
    NSArray<LWControl *> *stops = self.stops;
    NSInteger count = (NSInteger)stops.count, place = _focused ? (NSInteger)[stops indexOfObject:_focused] : step > 0 ? -1 : count;
    if (_focused && [stops indexOfObject:_focused] == NSNotFound) place = step > 0 ? -1 : count;
    NSInteger next = place + step;
    if (next < 0 || next >= count) {
        if (step > 0) [self.window selectKeyViewFollowingView:self]; else [self.window selectKeyViewPrecedingView:self];
        if (self.window.firstResponder != self) return;
        next = (next + count) % count;
    }
    [self focus:stops[(NSUInteger)next]];
}

/// Goes to the next color key and presses it, as in every group of radio buttons.
- (BOOL)moveColor:(unichar)key {
    NSUInteger place = _focused ? [_colorKeys indexOfObject:(LWKey *)_focused] : NSNotFound, count = _colorKeys.count;
    BOOL ahead = key == NSRightArrowFunctionKey || key == NSDownArrowFunctionKey, back = key == NSLeftArrowFunctionKey || key == NSUpArrowFunctionKey;
    if (place == NSNotFound || (!ahead && !back)) return NO;
    LWKey *next = _colorKeys[(place + (ahead ? 1 : count - 1)) % count];
    next.action();
    [self focus:next];
    return YES;
}

// MARK: - Accessibility

- (BOOL)isAccessibilityElement { return YES; }
- (NSAccessibilityRole)accessibilityRole { return NSAccessibilityGroupRole; }
- (NSString *)accessibilityLabel { return NSLocalizedString(@"Player", @"VoiceOver label of the player in the shelf"); }
- (NSArray *)accessibilityChildren {
    NSMutableArray *children = [self.controls mutableCopy];
    NSUInteger place = [children indexOfObject:_colorKeys.firstObject];
    if (place == NSNotFound) return children;
    [children removeObjectsInArray:_colorKeys];
    [children insertObject:_colors atIndex:place];
    return children;
}

/// Every key says its name to a resting pointer, and a display of a speaker the whole of what it shortens.
- (void)renewToolTips {
    [self removeAllToolTips];
    for (LWControl *control in self.controls) {
        BOOL isKey = [control isKindOfClass:LWKey.class] || [control isKindOfClass:LWRockerButton.class];
        if (!isKey && ![[_speakers.shown valueForKey:@"text"] containsObject:control]) continue;
        CGRect place = CGRectOffset(control.area, _plate.origin.x, _plate.origin.y);
        place.origin.y = self.bounds.size.height - CGRectGetMaxY(place);
        [self addToolTipRect:place owner:self userData:NULL];
    }
}

- (NSString *)view:(NSView *)view stringForToolTip:(NSToolTipTag)tag point:(NSPoint)point userData:(void *)data {
    (void)view; (void)tag; (void)data;
    LWControl *control = [self controlAt:CGPointMake(point.x - _plate.origin.x, self.bounds.size.height - point.y - _plate.origin.y)];
    return control.hint ?: [control isKindOfClass:LWRegion.class] ? @"" : control.accessibilityLabel ?: @"";
}

- (id)accessibilityFocusedUIElement { return _focused ?: self; }

// MARK: - Empty cover

/// What the small display shows without a cover: the first letter of the podcast in dots.
- (id)emptyCover {
    // The dots have the size of all others, so the small cover has fewer of them.
    NSInteger side = (NSInteger)(((_large ? LWLargeCover : LWSmallCover) - 8) / LWDotPitch), size = lround(side * 5 / 56.0);
    CGFloat length = side * LWDotPitch, gap = LWDotPitch - LWDotSize;
    LWDotPicture *picture = [[LWDotPicture alloc] initWithColumns:side rows:side phosphor:_phosphor];
    [picture lightColumn:0 row:0 width:side height:side tone:LWToneGhost strength:1];
    NSString *initial = [LWShelfWords initialOfPodcast:_player.name ?: @""];
    [picture write:initial column:(side - [LWDotPicture columnsOfText:initial size:size]) / 2 row:(side - 7 * size) / 2 size:size tone:LWToneNormal];
    id dots = picture.image;
    return LWImage(CGSizeMake(length, length), ^(CGContextRef context) {
        CGContextSetInterpolationQuality(context, kCGInterpolationNone);
        LWDrawImage(context, (__bridge CGImageRef)dots, CGRectMake(0, 0, length, length));
        CGContextSetFillColorWithColor(context, LWHex(0x06090B, 1).CGColor);
        for (NSInteger line = 0; line < side; line++) {
            CGContextFillRect(context, CGRectMake(line * LWDotPitch + LWDotSize, 0, gap, length));
            CGContextFillRect(context, CGRectMake(0, line * LWDotPitch + LWDotSize, length, gap));
        }
    });
}

@end
