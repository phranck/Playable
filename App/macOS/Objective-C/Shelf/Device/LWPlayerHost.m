//
//  LWPlayerHost.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWPlayerHost.h"
#import "LWCoverPalette.h"
#import "LWEpisode.h"
#import "LWPlayerTint.h"
#import "LWShelfPlayerWords.h"
#import "LWShelfWindow.h"
#import "LWShortcutMap.h"
#import "Macros.h"
#import "NSColor+Shelf.h"
#import "NSUserDefaults+Device.h"

/// The edge the cover is drawn at, in points.
static const CGFloat kCoverEdge = 452;
/// The plate's place in the free window.
static const CGPoint kFreeCorner = {LWFreeRim, LWFreeRim};
/// How far the player glides out of the shelf, and how far it stays away from the edges of the screen.
static const CGFloat kBeside = 28, kBelow = 40, kOutOfSlot = 48;
/// How much of the player has to be seen, or it could not be moved by hand any more.
static const CGFloat kLeastSeen = 60;

/// The course of a move at a share of its time, for the window, which Core Animation does not move.
static CGFloat CourseAt(CGFloat share) {
    if (share <= 0) return 0;
    if (share >= 1) return 1;
    var t = share;
    for (NSUInteger step = 0; step < 8; step++) {
        let u = 1 - t;
        let x = 3 * u * u * t * LWMoveCurve[0] + 3 * u * t * t * LWMoveCurve[2] + t * t * t;
        let slope = 3 * u * u * LWMoveCurve[0] + 6 * u * t * (LWMoveCurve[2] - LWMoveCurve[0]) + 3 * t * t * (1 - LWMoveCurve[2]);
        t = MIN(MAX(t - (x - share) / MAX(slope, 0.001), 0), 1);
    }
    let u = 1 - t;
    return 3 * u * u * t * LWMoveCurve[1] + 3 * u * t * t * LWMoveCurve[3] + t * t * t;
}

@implementation LWPlayerHost {
    LWShelfPlayer *_player;
    LWShelfSound *_sound;
    /// What VoiceOver said last about the speakers.
    NSString *_saidNote;
    NSUserDefaults *_defaults;
    __weak LWShelfView *_shelf;
    /// The width asked of the shelf last.
    CGFloat _asked;
    /// What was open at the last change.
    BOOL _wasLarge, _hadSpeakers;
    LWShelfPlayerSound _shownSound;
    NSString *_podcast;
    BOOL _hasCover, _searches;
    /// The move of the free window: its pictures and its end.
    CADisplayLink *_glide;
    NSTimer *_arrival;
    CFTimeInterval _start;
    NSPoint _from, _to;
    BOOL _returns, _hasPlace;
    /// How far the open speakers pushed the window from the right edge of the screen, and where it stood then.
    CGFloat _pushed, _pushedTo;
}

- (instancetype)initWithPlayer:(LWShelfPlayer *)player sound:(LWShelfSound *)sound defaults:(NSUserDefaults *)defaults {
    if (!(self = [super init])) return nil;

    _player = player;
    _sound = sound;
    _defaults = defaults;
    _makesWindow = ^{ return [LWPlayerWindow new]; };
    _screens = ^{
        let areas = [NSMutableArray<NSValue *> new];
        for (NSScreen *screen in NSScreen.screens) [areas addObject:@(screen.visibleFrame)];
        return areas;
    };
    _isReleased = player.state.staysLarge = defaults.playerIsReleased;
    _device = [[LWDevice alloc] initWithPlayer:player sound:sound defaults:defaults];
    _device.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    _device.released = _isReleased;
    _device.hidden = YES;
    @weakify(self);
    _device.sizeAction = ^{ @strongify(self); [self changeSize]; };
    _device.shelfAction = ^{ @strongify(self); [self togglePlayerPlace:nil]; };
    _device.escapeAction = ^BOOL{ @strongify(self); return [self closeOneLevel]; };
    _device.opens = ^(NSURL *address) { [NSWorkspace.sharedWorkspace openURL:address]; };
    player.didChange = ^{ @strongify(self); [self playerDidChange]; };
    sound.didChange = ^{ @strongify(self); [self soundDidChange]; };

    let center = NSNotificationCenter.defaultCenter;
    [center addObserver:self selector:@selector(look) name:NSWindowDidChangeOcclusionStateNotification object:nil];
    [center addObserver:self selector:@selector(windowDidMove:) name:NSWindowDidMoveNotification object:nil];
    return self;
}

- (void)dealloc {
    [self stopClocks];
    [_window orderOut:nil];
    if (_searches) [_sound close];
}

- (void)enterShelf:(LWShelfView *)shelf {
    [self endGlide];
    let isNew = _shelf != nil;
    [_shelf setPlayer:nil width:0];
    _shelf = shelf;
    _slot = [LWPlayerSlot new];
    _slot.levels = self;
    _asked = 0;
    @weakify(self);
    _slot.roomDidChange = ^(CGRect room, BOOL isAnimated) { @strongify(self); [self takeRoom:room animated:isAnimated]; };
    _slot.windowDidChange = ^{ @strongify(self); [self look]; };
    shelf.didOpen = ^{ @strongify(self); [self giveWay]; };
    if (!_isReleased) {
        _device.frame = _slot.bounds;
        [_slot addSubview:_device];
    }
    // The other language.
    if (isNew) [_device refresh:YES];
    _window.title = self.title;
    [self playerDidChange];
}

- (NSString *)title { return NSLocalizedString(@"Player", @"VoiceOver label of the player in the shelf"); }

// MARK: - The state

- (BOOL)isShown { return _player.state.form != LWShelfPlayerFormHidden; }
- (BOOL)isLarge { return _player.state.form > LWShelfPlayerFormSmall; }

/// The display has room for a few words only. VoiceOver says the whole of it, once.
- (void)soundDidChange {
    [_device showSound];
    let note = _sound.note;
    if (note && ![note isEqualToString:_saidNote ?: @""]) LWShelfAnnounce(note, _device);
    _saidNote = note;
}

- (void)playerDidChange {
    let state = _player.state;
    if (state.podcastID != _podcast && ![state.podcastID isEqualToString:_podcast ?: @""]) [self takePodcast];
    // Without a network there was no cover either, so it is asked for again as soon as the sound comes.
    else if (!_hasCover && state.sound == LWShelfPlayerSoundPlaying && _shownSound != LWShelfPlayerSoundPlaying) [self loadCover];
    if (state.sound != _shownSound && state.sound >= LWShelfPlayerSoundReconnecting) LWShelfAnnounce([LWShelfPlayerWords messageOfPlayer:_player], _device);
    _shownSound = state.sound;
    // Before the device hides, or AppKit chooses where its focus goes.
    if (!self.isShown) [_shelf takeFocusOfPlayer];
    [_device refresh:NO];
    [self settle];
    [self look];

    let opensSpeakers = self.isLarge && state.showsSpeakers && !(_wasLarge && _hadSpeakers), opens = self.isLarge && !_wasLarge;
    _wasLarge = self.isLarge;
    _hadSpeakers = state.showsSpeakers;
    if (opensSpeakers || opens) [self makeRoomInShelf];
}

/// The settings and the podcasts to browse need the whole width for themselves, and beside open speakers there is no room for anything.
- (void)makeRoomInShelf {
    if (_isReleased || !self.isLarge) return;
    let page = _shelf.state.openPage;
    let isWide = page == LWShelfPageSettings || page == LWShelfPageBrowse;
    if (isWide || (_player.state.showsSpeakers && (page != LWShelfPageNone || _shelf.state.openBook))) [_shelf close];
}

/// Something opened in the shelf and needs the room.
- (void)giveWay {
    if (!_isReleased && self.isLarge) [_player toggleLarge];
}

- (void)takePodcast {
    _podcast = _player.state.podcastID;
    _hasCover = NO;
    _device.picture = nil;
    if (!_podcast) {
        [LWPlayerTint.sharedTint takeColor:nil];
        return;
    }
    [self useColors:[LWCoverPalette.sharedPalette colorsForPodcast:_podcast name:_player.name ?: @"" cover:NULL]];
    [self loadCover];
}

- (void)loadCover {
    let podcast = _podcast;
    let name = _player.name ?: @"";
    @weakify(self);
    [_player loadCoverDrawnAt:kCoverEdge completion:^(id cover) {
        @strongify(self);
        if (!self || ![podcast isEqualToString:self->_podcast]) return;

        self->_hasCover = YES;
        self.device.picture = cover;
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
            let colors = [LWCoverPalette.sharedPalette colorsForPodcast:podcast name:name cover:(__bridge CGImageRef)cover];
            dispatch_async(dispatch_get_main_queue(), ^{ if ([podcast isEqualToString:self->_podcast]) [self useColors:colors]; });
        });
    }];
}

/// The device is always graphite. The menu bar wears the color of the cover.
- (void)useColors:(LWCoverColors)colors { [LWPlayerTint.sharedTint takeColor:[NSColor colorWithShelfValue:colors.ground]]; }

/// Whether somebody can see the player.
- (BOOL)isSeen {
    NSWindow *window = _device.window;
    return self.isShown && [window conformsToProtocol:@protocol(LWSeenWindow)] && ((NSWindow<LWSeenWindow> *)window).isSeen;
}

/// Displays and the search for speakers run only as long as somebody can see them.
- (void)look {
    let isSeen = self.isSeen;
    _device.awake = isSeen;
    let searches = isSeen && self.isLarge && _player.state.showsSpeakers;
    if (searches == _searches) return;
    _searches = searches;
    if (!searches) {
        [_sound close];
        return;
    }
    [_sound open];
    [_device showSound];
}

// MARK: - Its place

/// Gives the device the size its state asks for. During a move of the window this waits for the end.
- (void)settle {
    if (_isGliding || !_shelf) return;

    if (!_isReleased) [self askForWidth];
    else if (!self.isShown) [_window orderOut:nil];
    else if (!_window.isVisible) [self showReleased];
    else if (self.isLarge != _device.large || !CGSizeEqualToSize([self freeSizeForLarge:self.isLarge], _device.plate.size)) [self changeFree];
}

- (void)askForWidth {
    let width = self.isShown && !_isReleased ? [_device widthForLarge:self.isLarge] + 2 * LWSlotGap : 0;
    if (_slot.superview && width == _asked) return;
    // A shelf without a player knows nothing of it.
    if (!_slot.superview && width == 0) return;
    _asked = width;
    [_shelf setPlayer:_slot width:width];
}

/// Follows the room in the shelf, at the same time as the rail beside it.
- (void)takeRoom:(CGRect)room animated:(BOOL)isAnimated {
    if (_device.superview != _slot) return;

    let isGone = room.size.width <= 0;
    let large = !isGone && room.size.width == _asked ? self.isLarge : _device.large;
    var place = [_slot placeForWidth:isGone ? [_device widthForLarge:large] : room.size.width - 2 * LWSlotGap];
    // Its shadow is outside as well.
    if (isGone) place.origin.x = NSWidth(_slot.bounds) + place.size.width;
    let glides = isAnimated && !_device.isHidden;
    if (!CGRectEqualToRect(place, _device.plate) || large != _device.large) {
        [_device setPlate:place large:large duration:isGone && !glides ? 0 : isAnimated ? LWMoveDuration : 0];
    }
    if (!isGone) _device.hidden = NO;
    else if (!glides) _device.hidden = YES;
    else {
        @weakify(self);
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(LWMoveDuration * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            @strongify(self);
            if (self && !self.isShown) self.device.hidden = YES;
        });
    }
}

- (CGSize)freeSizeForLarge:(BOOL)large { return CGSizeMake([_device widthForLarge:large], large ? LWLargeHeight : LWSmallHeight); }

/// The free area of the screen that shows the most of an area, or of the main screen where none shows it.
- (NSRect)screenOf:(NSRect)area {
    let screens = self.screens();
    var best = screens.firstObject.rectValue;
    CGFloat most = 0;
    for (NSValue *screen in screens) {
        let seen = NSIntersectionRect(screen.rectValue, area);
        if (seen.size.width * seen.size.height <= most) continue;
        most = seen.size.width * seen.size.height;
        best = screen.rectValue;
    }
    return best;
}

+ (NSPoint)seenCorner:(NSPoint)corner size:(CGSize)size onScreens:(NSArray<NSValue *> *)screens {
    let area = NSMakeRect(corner.x, corner.y - size.height, size.width, size.height);
    for (NSValue *screen in screens) {
        let seen = NSIntersectionRect(screen.rectValue, area);
        if (seen.size.width >= kLeastSeen && seen.size.height >= kLeastSeen) return corner;
    }
    let main = screens.firstObject.rectValue;
    // On a screen that is too small the upper left corner counts.
    return NSMakePoint(MAX(MIN(corner.x, NSMaxX(main) - size.width), NSMinX(main)), MIN(MAX(corner.y, NSMinY(main) + size.height), NSMaxY(main)));
}

/// The upper left corner on the screen of the device in its slot.
- (NSPoint)slotCorner {
    let place = [_slot placeForWidth:[_device widthForLarge:_device.large]];
    let shelf = [_shelf.window convertRectToScreen:[_shelf convertRect:_shelf.bounds toView:nil]];
    return NSMakePoint(NSMinX(shelf) + NSWidth(shelf) - place.size.width - LWSlotGap, NSMaxY(shelf) - place.origin.y);
}

/// Where the player goes outside of the shelf: to its last place, or beside the shelf where the screen has room for it, or a little out of the slot.
- (NSPoint)freeCornerForSize:(CGSize)size {
    let last = _defaults.playerPlace;
    if (last) return [self.class seenCorner:last.pointValue size:size onScreens:self.screens()];

    let slot = self.slotCorner;
    let screen = [self screenOf:_shelf.window ? _shelf.window.frame : NSZeroRect];
    var x = NSMaxX(_shelf.window.frame) + kBeside;
    if (x + size.width > NSMaxX(screen)) x = MIN(slot.x - kOutOfSlot, NSMaxX(screen) - size.width - kBeside);
    let y = MAX(MIN(slot.y - kBelow, NSMaxY(screen) - kBeside), NSMinY(screen) + size.height + kBeside);
    return NSMakePoint(MAX(x, NSMinX(screen)), y);
}

// MARK: - The free window

- (void)makeWindow {
    if (!_window) {
        _window = self.makesWindow();
        _window.title = self.title;
    }
    [self showLevel];
}

- (void)showLevel { _window.level = _defaults.playerStaysInFront ? NSFloatingWindowLevel : NSNormalWindowLevel; }

/// The origin of the free window for a corner of the device.
- (NSPoint)originFor:(NSPoint)corner { return NSMakePoint(corner.x - LWFreeRim, corner.y + LWFreeRim - NSHeight(_window.frame)); }

/// Gives the free window the size of a plate. The device's upper left corner stays where it is.
- (void)fitWindowTo:(CGSize)plate {
    var frame = _window.frame;
    let size = NSMakeSize(plate.width + 2 * LWFreeRim, plate.height + 2 * LWFreeRim);
    if (NSEqualSizes(size, frame.size)) return;
    frame.origin.y += frame.size.height - size.height;
    frame.size = size;
    [_window setFrame:frame display:YES];
}

/// Makes the free window large enough for the present plate and the next one, for as long as the device changes.
- (void)makeRoomFor:(CGSize)plate {
    let now = _device.plate.size;
    [self fitWindowTo:CGSizeMake(MAX(now.width, plate.width), MAX(now.height, plate.height))];
}

/// Shows the released player without a motion, at the start of the app or with the next podcast. It takes the keyboard from nobody.
- (void)showReleased {
    [self makeWindow];
    let size = [self freeSizeForLarge:self.isLarge];
    [self fitWindowTo:size];
    if (!_hasPlace) [_window setFrameOrigin:[self originFor:[self freeCornerForSize:size]]];
    _hasPlace = YES;
    [self moveDeviceTo:_window.contentView plate:(CGRect){kFreeCorner, size} large:self.isLarge];
    [_window orderFront:nil];
    [_window makeFirstResponder:_device];
    [_window invalidateShadow];
    [self look];
}

/// The upper left corner stays where it is, so the pointer is still on the same part of the device. Only the right edge of
/// the screen pushes the window back, for as long as the speakers are open.
- (void)changeFree {
    let size = [self freeSizeForLarge:self.isLarge];
    [self makeRoomFor:size];
    [_device setPlate:(CGRect){kFreeCorner, size} large:self.isLarge duration:self.duration];
    var goal = _window.frame.origin;
    if (goal.x == _pushedTo) goal.x += _pushed;
    _pushed = 0;
    if (size.width > LWLargeWidth) {
        let screen = [self screenOf:_window.frame];
        _pushed = MAX(MIN(goal.x + size.width + 2 * LWFreeRim - NSMaxX(screen), goal.x - NSMinX(screen)), 0);
        _pushedTo = goal.x -= _pushed;
    }
    [self glideTo:goal];
}

/// Remembers where the listener put the window. A display that goes moves it as well, and then it shall come back later.
- (void)windowDidMove:(NSNotification *)note {
    if (note.object != _window || _isGliding || !_isReleased || !_window.isMovedByHand) return;
    let frame = _window.frame;
    _defaults.playerPlace = @(NSMakePoint(NSMinX(frame) + LWFreeRim, NSMaxY(frame) - LWFreeRim));
}

// MARK: - Out of the shelf and back

- (void)takeOut {
    let now = _device.plate.size;
    let slot = self.slotCorner;
    // Before anything else, so that whatever follows already knows the form it has outside.
    _player.state.staysLarge = _wasLarge = YES;
    _hadSpeakers = NO;
    let size = [self freeSizeForLarge:YES];
    let target = [self freeCornerForSize:size];
    [self makeWindow];
    _pushed = 0;
    [self fitWindowTo:CGSizeMake(MAX(now.width, size.width), MAX(now.height, size.height))];
    [_window setFrameOrigin:[self originFor:slot]];
    _isReleased = _device.released = _defaults.playerIsReleased = YES;
    _hasPlace = YES;
    [self moveDeviceTo:_window.contentView plate:(CGRect){kFreeCorner, now} large:_device.large];
    [_window makeKeyAndOrderFront:nil];
    [_window makeFirstResponder:_device];
    [self look];
    [self askForWidth];
    [_device refresh:NO];
    [_device setPlate:(CGRect){kFreeCorner, size} large:YES duration:self.duration];
    [self glideTo:[self originFor:target]];
}

- (void)putBack {
    if (self.showsShelf) self.showsShelf();
    [_window orderFront:nil];
    let place = [_slot placeForWidth:[_device widthForLarge:_device.large]];
    _returns = YES;
    _asked = place.size.width + 2 * LWSlotGap;
    [_shelf setPlayer:_slot width:_asked];
    // Before its first arrangement the slot has no size, but the shelf has.
    let size = CGSizeMake(place.size.width, NSHeight(_shelf.bounds) - 2 * LWSlotGap);
    [self makeRoomFor:size];
    [_device setPlate:(CGRect){kFreeCorner, size} large:_device.large duration:self.duration];
    [self glideTo:[self originFor:self.slotCorner]];
}

/// The end of the way back: the shelf takes the device, and the free window goes.
- (void)arrive {
    _returns = NO;
    _isReleased = _device.released = _defaults.playerIsReleased = _player.state.staysLarge = NO;
    [self moveDeviceTo:_slot plate:[_slot placeForWidth:[_device widthForLarge:_device.large]] large:_device.large];
    [_window orderOut:nil];
    [_device.window makeFirstResponder:_device];
    [self makeRoomInShelf];
}

/// Hands the device to another view without a change to be seen.
- (void)moveDeviceTo:(NSView *)view plate:(CGRect)plate large:(BOOL)large {
    LWWithoutAnimation(^{
        [self->_device removeFromSuperview];
        self->_device.frame = view.bounds;
        self->_device.hidden = NO;
        [view addSubview:self->_device];
        [self->_device setPlate:plate large:large duration:0];
    });
    // A move begins where Core Animation last saw the device. Without this it would begin at its place in the other view.
    [CATransaction flush];
}

- (CFTimeInterval)duration { return NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion || _shelf.prefersNoMotion ? 0 : LWMoveDuration; }

- (void)glideTo:(NSPoint)origin {
    [self stopClocks];
    _from = _window.frame.origin;
    _to = origin;
    _isGliding = YES;
    let length = self.duration;
    if (length <= 0) {
        [self endGlide];
        return;
    }
    _start = CACurrentMediaTime();
    _glide = [(_window.screen ?: NSScreen.mainScreen) displayLinkWithTarget:self selector:@selector(glide:)];
    [_glide addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
    // The display only draws the way. It may be asleep or gone, and the player has to arrive all the same.
    @weakify(self);
    _arrival = [NSTimer timerWithTimeInterval:length repeats:NO block:^(NSTimer *timer) { @strongify(self); [self endGlide]; }];
    [NSRunLoop.mainRunLoop addTimer:_arrival forMode:NSRunLoopCommonModes];
}

- (void)stopClocks {
    [_glide invalidate];
    [_arrival invalidate];
    _glide = nil;
    _arrival = nil;
}

- (void)glide:(CADisplayLink *)clock {
    let way = CourseAt((clock.targetTimestamp - _start) / LWMoveDuration);
    [_window setFrameOrigin:NSMakePoint(_from.x + (_to.x - _from.x) * way, _from.y + (_to.y - _from.y) * way)];
    [_window invalidateShadow];
}

/// Puts the window where it was going, at once where it is still on its way.
- (void)endGlide {
    if (!_isGliding) return;
    [_window setFrameOrigin:_to];
    [self stopClocks];
    _isGliding = NO;
    if (_returns) [self arrive];
    else [self fitWindowTo:_device.plate.size];
    [_window invalidateShadow];
    // Whatever changed on the way.
    [self settle];
    [self look];
}

// MARK: - Commands

- (void)changeSize {
    if (_isGliding) return;
    LWShelfNoteAction(_device);
    [_player toggleLarge];
}

- (void)togglePlayerSize:(id)sender {
    if (_isReleased && self.isShown && !_window.isKeyWindow) [_window makeKeyAndOrderFront:nil];
    else [self changeSize];
}

- (void)togglePlayerSpeakers:(id)sender {
    if (!self.isShown) return;
    LWShelfNoteAction(_device);
    let isOpen = self.isLarge && _player.state.showsSpeakers;
    // The next key has to reach the speakers, wherever this one was pressed. A released player may be seen and still lie behind other windows.
    let isInFront = _isReleased ? _window.isKeyWindow : self.isSeen;
    if (!isInFront) {
        if (_isReleased) [_window makeKeyAndOrderFront:nil];
        else if (self.showsShelf) self.showsShelf();
    }
    // Nobody closes what they were not looking at.
    if (isInFront || !isOpen) [_player toggleSpeakers];
}

- (void)togglePlayerChapters:(id)sender {
    LWShelfNoteAction(_device);
    [_player toggleChapters];
}

- (void)togglePlayerPlace:(id)sender {
    if (_isGliding || !self.isShown) return;
    LWShelfNoteAction(_device);
    if (_isReleased) [self putBack];
    else [self takeOut];
}

- (void)togglePlayerInFront:(id)sender {
    _defaults.playerStaysInFront = !_defaults.playerStaysInFront;
    [self showLevel];
}

- (void)togglePlayerSound:(id)sender { [_player toggleSound]; }
- (void)stopPlayer:(id)sender { [_player stop]; }
- (void)skipPlayerBack:(id)sender { [_player skipBack]; }
- (void)skipPlayerAhead:(id)sender { [_player skipAhead]; }

- (BOOL)canSkip { return self.isShown && _player.episode; }
- (BOOL)canToggleSound { return self.isShown && _player.state.canPlay; }

/// What stands outside of the shelf is no level of the shelf.
- (BOOL)isOpen { return !_isReleased && self.isLarge; }
- (BOOL)pressesFocus { return _device.pressesFocus; }
- (BOOL)closeOneLevel { return !_isGliding && [_player closeOneLevel]; }

- (BOOL)validateMenuItem:(NSMenuItem *)item {
    let state = _player.state;
    let isKey = NSApp.currentEvent.type == NSEventTypeKeyDown;
    let isFree = _window.isKeyWindow;
    if (item.action == @selector(togglePlayerSound:)) {
        item.title = _player.offersPause ? NSLocalizedString(@"Pause", @"") : NSLocalizedString(@"Play", @"");
        return state.canPlay && !(isKey && (isFree ? _device.pressesFocus : _shelf.isWriting || _shelf.pressesFocus));
    }
    if (item.action == @selector(togglePlayerInFront:)) {
        item.state = _defaults.playerStaysInFront ? NSControlStateValueOn : NSControlStateValueOff;
        return YES;
    }
    if (item.action == @selector(skipPlayerBack:) || item.action == @selector(skipPlayerAhead:)) return self.canSkip && !(isKey && !isFree && _shelf.isWriting);

    let isLarge = self.isLarge;
    let isOn = item.action == @selector(togglePlayerSize:) ? isLarge
             : item.action == @selector(togglePlayerSpeakers:) ? isLarge && state.showsSpeakers
             : item.action == @selector(togglePlayerChapters:) ? isLarge && state.showsChapters
             : item.action == @selector(togglePlayerPlace:) && _isReleased;
    item.state = isOn ? NSControlStateValueOn : NSControlStateValueOff;
    if (item.action == @selector(togglePlayerChapters:)) return self.isShown && _player.chapters.count > 0;
    if (item.action == @selector(togglePlayerSize:) && _isReleased && isFree) return NO;
    return self.isShown;
}

- (NSMenuItem *)newMenuItem {
    let menu = [[NSMenu alloc] initWithTitle:NSLocalizedString(@"Playback", @"Main Menu Item Title")];
    void (^add)(NSString *, SEL, LWShortcut *) = ^(NSString *title, SEL action, LWShortcut *shortcut) {
        let item = [menu addItemWithTitle:title action:action keyEquivalent:shortcut.key ?: @""];
        if (shortcut) item.keyEquivalentModifierMask = shortcut.modifiers;
        item.target = self;
    };
    LWShortcut *(^shortcut)(LWShortcutCommand) = ^(LWShortcutCommand command) { return [LWShortcutMap.shelfMap shortcutForCommand:command number:0]; };
    add(NSLocalizedString(@"Play", @""), @selector(togglePlayerSound:), shortcut(LWShortcutCommandToggleSound));
    add(NSLocalizedString(@"Stop", @""), @selector(stopPlayer:), nil);
    [menu addItem:NSMenuItem.separatorItem];
    add(LWShelfPlayerWords.skipBack, @selector(skipPlayerBack:), shortcut(LWShortcutCommandSkipBack));
    add(LWShelfPlayerWords.skipAhead, @selector(skipPlayerAhead:), shortcut(LWShortcutCommandSkipAhead));
    [menu addItem:NSMenuItem.separatorItem];
    add(NSLocalizedString(@"Large Player", @"Main Menu Item Title"), @selector(togglePlayerSize:), shortcut(LWShortcutCommandTogglePlayer));
    add(LWShelfPlayerWords.chaptersPage, @selector(togglePlayerChapters:), nil);
    add(LWShelfPlayerWords.soundPage, @selector(togglePlayerSpeakers:), shortcut(LWShortcutCommandToggleSpeakers));
    [menu addItem:NSMenuItem.separatorItem];
    add(NSLocalizedString(@"Player Outside of the Shelf", @"Main Menu Item Title"), @selector(togglePlayerPlace:), nil);
    add(NSLocalizedString(@"Player Always in Front", @"Main Menu Item Title"), @selector(togglePlayerInFront:), nil);

    let item = [[NSMenuItem alloc] initWithTitle:menu.title action:NULL keyEquivalent:@""];
    item.submenu = menu;
    return item;
}

@end
