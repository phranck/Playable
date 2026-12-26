//
//  LWSpeakers.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWSpeakers.h"
#import "LWConstants.h"
#import "LWDevice.h"
#import "Macros.h"

/// The metal around the modules, as wide as around the displays and keys of the device, and the least and the most space between two of them.
static const CGFloat LWEdge = 26, LWLeastGap = 8, LWMostGap = 18;
/// From the lower edge of the plate to the lamps of the keys, with some air over them.
static const CGFloat LWKeysRoom = 120;
/// The metal between the display beside the keys and their slot, as in a module.
static const CGFloat LWPagerGap = 14;
static const CFTimeInterval LWPageTime = 0.35;
/// The least distance of what opens from the edge of the plate.
static const CGFloat LWDrawerWall = 8;

/// The dots of the display beside the keys, its inset, and the place of its scroll bar and its arrows.
enum { LWPagerColumns = 106, LWPagerRows = 23, LWPagerInset = 4, LWPagerTop = 3, LWBarColumn = LWPagerColumns - LWPagerInset - 3, LWBarRows = LWPagerRows - 2 * LWPagerTop, LWArrowColumn = LWBarColumn - 5 - 12 };
/// From the glass of that display to its dots.
static const CGFloat LWPagerPad = 5.25;
/// After an opening the column runs on by half a module, once most of the plate is out, and settles.
static const CFTimeInterval LWHintDelay = 0.35, LWHintTime = 0.55;

/// How the modules stand on a plate.
typedef struct { NSInteger rows, seen; CGFloat gap; } LWColumn;

/// Without room for all rows, the page keys take some more of it.
static LWColumn LWColumnOf(NSInteger count, CGFloat height) {
    LWColumn column = {count, 0, 0};
    for (int keys = 0; keys < 2; keys++) {
        CGFloat room = height - LWEdge - (keys ? LWKeysRoom : LWEdge);
        column.seen = MAX((NSInteger)floor((room + LWLeastGap) / (LWModuleSize.height + LWLeastGap)), 2);
        column.gap = MIN(MAX(floor((room - column.seen * LWModuleSize.height) / (column.seen - 1)), LWLeastGap), LWMostGap);
        if (column.rows <= column.seen) break;
    }
    return column;
}

@implementation LWSpeakers {
    LWShelfPlayer *_player;
    LWShelfSound *_sound;
    LWModuleLook *_look;
    CGFloat _left, _keyTop, _captionLine;
    CGSize _plate;
    LWColumn _column;
    /// Everything but the metal. It opens along with the plate and stays inside of its raised edge.
    CALayer *_drawer;
    /// The modules below the first row move behind this opening. The first row stays.
    CALayer *_opening;
    LWModule *_all, *_notice;
    NSMutableDictionary<NSString *, LWModule *> *_moduleOf;
    NSArray<LWModule *> *_modules;
    LWKey *_before, *_after;
    CALayer *_bank;
    /// The keys with their lamps and the display that says how many speakers are out of sight. Only there when not all fit.
    CALayer *_pager, *_pagerFrame, *_pagerShade, *_pagerPicture;
    LWDotField *_pagerField;
    LWRegion *_pagerText;
    BOOL _open;
    NSInteger _row;
    CGFloat _wheel, _turn;
    /// The fader the wheel turned last. A rest of a turn belongs to no other one.
    LWFader *_turned;
}

+ (CGFloat)width { return LWModuleSize.width + LWEdge; }

- (instancetype)initWithPlayer:(LWShelfPlayer *)player sound:(LWShelfSound *)sound look:(LWModuleLook *)look left:(CGFloat)left {
    if (!(self = [super init])) return nil;
    _player = player;
    _sound = sound;
    _look = look;
    _left = left;
    _moduleOf = [NSMutableDictionary dictionary];
    _layer = LWLayer(CGRectZero);
    CGRect metal = CGRectMake(left, 0, LWSpeakers.width, 1500);
    CALayer *grains = LWLayer(metal);
    LWDrawLayer(grains, ^(CGContextRef context) { LWDrawGrain(context, LWRounded((CGRect){CGPointZero, metal.size}, 0)); });
    _opening = LWLayer(CGRectZero);
    _opening.masksToBounds = YES;
    [_layer addSublayer:grains];
    _drawer = LWLayer(CGRectMake(left - LWDrawerWall, 0, 0, 1500));
    _drawer.masksToBounds = YES;
    _drawer.bounds = _drawer.frame;
    [_layer addSublayer:_drawer];
    [_drawer addSublayer:_opening];
    _pager = LWLayer(CGRectZero);
    [_drawer addSublayer:_pager];
    _pagerFrame = LWDisplayFrame(LWGlassCorner);
    _pagerShade = LWDisplayShade(LWGlassCorner);
    _pagerField = [LWDotField fieldWithColumns:LWPagerColumns rows:LWPagerRows];
    _pagerField.phosphor = look.phosphor;
    _pagerPicture = [LWDotField pictureLayerAtColumn:0 row:0 columns:LWPagerColumns rows:LWPagerRows];
    [_pagerField.dots addSublayer:_pagerPicture];
    for (CALayer *part in @[_pagerFrame, _pagerField, _pagerShade]) [_pager addSublayer:part];
    _pagerText = [LWRegion new];
    _pagerText.accessibilityRole = NSAccessibilityStaticTextRole;
    __weak typeof(self) weak = self;
    CGSize size = LWKey.deckSize;
    _bank = LWKeyBank(2);
    [_pager addSublayer:_bank];
    LWKey *(^key)(NSString *, NSString *, NSInteger) = ^(NSString *name, NSString *caption, NSInteger direction) {
        LWKey *made = [LWKey keyAt:(CGRect){CGPointZero, size} finish:LWKeyGray name:name];
        made.caption = LWCaption(caption, look.ink);
        made.action = ^{ [weak turnBy:direction * [weak pageRows]]; };
        made.lamp = [LWLamp lampAt:CGPointZero color:LWWhiteLight];
        for (CALayer *part in @[made.layer, made.caption, made.lamp]) [self->_pager addSublayer:part];
        return made;
    };
    _before = key(NSLocalizedString(@"Previous speakers", @"Player, key"), NSLocalizedString(@"BACK", @"Printed on the player, at most 6 letters"), -1);
    _after = key(NSLocalizedString(@"More speakers", @"Player, key"), NSLocalizedString(@"MORE", @"Printed on the player, at most 6 letters"), 1);
    return self;
}

// MARK: - State

- (void)recolor:(LWPhosphor)phosphor {
    _look.phosphor = phosphor;
    for (LWModule *module in _modules) [module recolor];
    LWGlowOver(_pagerField);
    _pagerField.phosphor = phosphor;
    [self showPager];
}

/// The module of an output. Its key and its lamp are yellow like the play key, because the speaker plays as well.
- (LWModule *)moduleFor:(LWShelfOutput *)output {
    LWModule *module = _moduleOf[output.identifier];
    if (module) return module;
    LWShelfSound *sound = _sound;
    NSString *identifier = output.identifier;
    module = [[LWModule alloc] initWithLook:_look name:@""
                                    caption:NSLocalizedString(@"ON", @"Printed on the player, at most 6 letters") keyName:output.name finish:LWKeyYellow fader:YES lamp:LWYellowLight];
    module.key.action = ^{ [sound toggleOutput:identifier]; };
    module.fader.changed = ^(double level) { [sound setLevel:(float)level ofOutput:identifier]; };
    [module.fader goTo:output.on ? output.level : 0 motor:NO];
    _moduleOf[identifier] = module;
    return module;
}

- (void)show {
    // A closed extension keeps what it showed, because it may still be on its way.
    if (!_player.state.showsSpeakers) return;
    LWShelfSound *sound = _sound;
    NSArray<LWShelfOutput *> *outputs = sound.outputs;
    if (!_all) {
        _all = [[LWModule alloc] initWithLook:_look name:NSLocalizedString(@"Overall volume", @"Player, VoiceOver label of a fader") caption:@"MAC"
                                      keyName:NSLocalizedString(@"Only This Mac", @"Player, takes the sound back from all speakers") finish:LWKeyGray fader:YES lamp:LWGreenLight];
        _all.key.action = ^{ [sound playOnlyHere]; };
        _all.fader.changed = ^(double level) { sound.level = (float)level; };
        [_all.fader goTo:sound.level motor:NO];
    }
    NSMutableArray<LWModule *> *modules = [NSMutableArray array];
    BOOL onlyHere = outputs.firstObject.on && !sound.reachesSpeakers;
    [_all showName:NSLocalizedString(@"Volume", @"") detail:NSLocalizedString(@"All together", @"Player, below the overall volume") reason:nil lit:YES];
    [_all showOn:onlyHere busy:NO];
    _all.key.enabled = onlyHere || sound.canPlayOnlyHere;
    _all.fader.enabled = sound.knowsLevel;
    _all.fader.unknown = !sound.knowsLevel;
    [_all.fader goTo:sound.level motor:YES];
    for (LWShelfOutput *output in outputs) {
        LWModule *module = [self moduleFor:output];
        BOOL unknown = output.on && !output.knowsLevel;
        module.fader.unknown = unknown;
        NSString *detail = output.briefFailure ?: (unknown ? module.fader.accessibilityValueDescription : output.product) ?: @"AirPlay";
        if (output.busy) detail = output.on ? NSLocalizedString(@"Disconnecting…", @"Player, below the name of a speaker") : NSLocalizedString(@"Connecting…", @"Player");
        [module showName:output.name detail:detail reason:output.failure lit:output.on || output.busy || output.failure != nil];
        // Its owner may have renamed it.
        module.key.accessibilityLabel = output.name;
        module.fader.accessibilityLabel = [NSString stringWithFormat:NSLocalizedString(@"Volume %@", @"Player, VoiceOver label of a fader, with the name of a speaker"), output.name];
        [module showOn:output.on busy:output.busy];
        module.key.enabled = !output.on || sound.canSwitchOff;
        // The fader of a silent output rests at its lower end. Its motor brings it up again.
        module.fader.enabled = output.knowsLevel;
        [module.fader goTo:output.on ? output.level : 0 motor:YES];
        [modules addObject:module];
    }
    // The volume of all stays in the first place, and this Mac leads the outputs.
    [modules insertObject:_all atIndex:0];
    if (sound.note) {
        BOOL denied = sound.settingsHelp;
        // Another reason needs another module, because only one of them has a key.
        if (!_notice || (_notice.key != nil) != denied) {
            [_notice.layer removeFromSuperlayer];
            __weak typeof(self) weak = self;
            _notice = [[LWModule alloc] initWithLook:_look name:@"" caption:NSLocalizedString(@"ALLOW", @"Printed on the player, at most 8 letters") keyName:denied ? NSLocalizedString(@"Open System Settings", @"") : nil finish:LWKeyGray fader:NO lamp:LWWhiteLight];
            _notice.key.action = ^{ if (weak.opens) weak.opens([NSURL URLWithString:LWLocalNetworkSettingsAddress]); };
        }
        [_notice showName:@"AirPlay" detail:sound.briefNote ?: @"" reason:sound.note lit:YES];
        [modules addObject:_notice];
    }
    if ([modules isEqualToArray:_modules]) { [self showPager]; return; }
    for (LWModule *module in _modules) if (![modules containsObject:module]) [module.layer removeFromSuperlayer];
    [_moduleOf removeObjectsForKeys:[_moduleOf keysOfEntriesPassingTest:^BOOL(NSString *identifier, LWModule *module, BOOL *stop) {
        (void)identifier; (void)stop;
        return ![modules containsObject:module];
    }].allObjects];
    // Whoever has turned to a page stays there when a speaker comes or goes.
    _modules = modules;
    [self place:0];
}

// MARK: - Places

- (void)layOut:(CGSize)plate keyTop:(CGFloat)keyTop captionLine:(CGFloat)captionLine duration:(CFTimeInterval)duration {
    // On the way to a closed plate the modules stay where they are, and the plate slides over them.
    if (plate.width > _left) _plate = plate;
    _plate.height = plate.height;
    _keyTop = keyTop;
    _captionLine = captionLine;
    [self place:duration];
}

- (void)openTo:(CGFloat)width duration:(CFTimeInterval)duration {
    CGRect area = CGRectMake(_left - LWDrawerWall, 0, MAX(width - _left, 0), 1500);
    LWMove(duration, ^{
        self->_drawer.frame = area;
        self->_drawer.bounds = area;
    });
    BOOL open = width > _left;
    if (open && !_open && duration > 0) [self hint];
    _open = open;
}

/// Shows once that the column goes on: it runs half a module too far and settles back.
- (void)hint {
    if (self.lastRow == 0 || NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion) return;
    CAKeyframeAnimation *run = [CAKeyframeAnimation animationWithKeyPath:@"bounds.origin.y"];
    CGFloat reach = (LWModuleSize.height + _column.gap) / 2 * (_row < self.lastRow ? 1 : -1);
    run.values = @[@0, @(reach), @0];
    run.keyTimes = @[@0, @0.42, @1];
    CAMediaTimingFunction *course = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
    run.timingFunctions = @[course, course];
    run.additive = YES;
    run.duration = LWHintTime;
    run.beginTime = CACurrentMediaTime() + LWHintDelay;
    [_opening addAnimation:run forKey:@"hint"];
}

/// How many rows a page turns, and the last row a page may begin with.
- (NSInteger)pageRows { return _column.seen - 1; }
- (NSInteger)lastRow { return MAX(_column.rows - _column.seen, 0); }
/// Whether a module is in sight.
- (BOOL)isSeen:(NSUInteger)index {
    NSInteger row = (NSInteger)index;
    return row == 0 || (row > _row && row - _row < _column.seen);
}

/// Gives every module, the page keys and their display their places.
- (void)place:(CFTimeInterval)duration {
    if (!_modules || _plate.width <= _left) return;
    _column = LWColumnOf((NSInteger)_modules.count, _plate.height);
    _row = MIN(MAX(_row, 0), self.lastRow);
    CGFloat pitch = LWModuleSize.height + _column.gap, right = _left + LWModuleSize.width;
    // The opening reaches to the middle of the gaps around its modules.
    CGFloat top = LWEdge + LWModuleSize.height + _column.gap / 2;
    CGRect opening = CGRectMake(_left - LWEdge / 2, top, right - _left + LWEdge, (_column.seen - 1) * pitch);
    BOOL pages = self.lastRow > 0;
    LWWithoutAnimation(^{
        self->_opening.frame = opening;
        self->_opening.bounds = opening;
        for (NSUInteger index = 0; index < self->_modules.count; index++) {
            CALayer *layer = self->_modules[index].layer, *home = index == 0 ? self->_drawer : self->_opening;
            if (layer.superlayer != home) [home addSublayer:layer];
        }
        // The slot of both keys ends with the modules.
        CGRect bank = {{right - self->_bank.bounds.size.width, self->_keyTop - LWSlotWall}, self->_bank.bounds.size};
        self->_bank.frame = bank;
        [@[self->_before, self->_after] enumerateObjectsUsingBlock:^(LWKey *key, NSUInteger place, BOOL *stop) {
            (void)stop;
            key.area = (CGRect){{bank.origin.x + LWSlotWall + place * LWBankStep, self->_keyTop}, LWKey.deckSize};
            LWPlaceCaption(key.caption, CGRectGetMidX(key.area), self->_captionLine);
            key.lamp.position = CGPointMake(CGRectGetMidX(key.area), self->_keyTop - 14);
        }];
        // Its recess begins with the modules and ends on the line where the slot of the keys ends.
        CGSize dots = [LWDotField sizeWithColumns:LWPagerColumns rows:LWPagerRows];
        CGFloat start = self->_left + LWRecessWall, high = dots.height + 2 * LWPagerPad;
        CGRect display = {{start, CGRectGetMaxY(self->_before.area) + LWSlotWall - LWRecessWall - high}, {bank.origin.x - LWPagerGap - LWRecessWall - start, high}};
        self->_pagerFrame.frame = CGRectInset(display, -LWFrameRoom, -LWFrameRoom);
        self->_pagerField.position = CGPointMake(display.origin.x + LWPagerPad, display.origin.y + LWPagerPad);
        self->_pagerShade.frame = display;
        self->_pagerText.area = display;
        self->_pager.hidden = !pages;
    });
    _before.enabled = _row > 0;
    _after.enabled = _row < self.lastRow;
    _before.lamp.lit = _before.enabled;
    _after.lamp.lit = _after.enabled;
    [self showPager];
    LWMove(duration, ^{
        for (NSUInteger index = 0; index < self->_modules.count; index++) {
            LWModule *module = self->_modules[index];
            NSInteger row = (NSInteger)index;
            module.place = CGPointMake(self->_left, LWEdge + (row ? row - self->_row : 0) * pitch);
        }
    });
    if (self.moved) self.moved();
}

/// Writes how many outputs are out of sight and where: a count with arrows, which ones are in sight or how many of the others play, and a scroll bar.
- (void)showPager {
    if (self.lastRow == 0) return;
    NSArray<LWShelfOutput *> *outputs = _sound.outputs;
    NSInteger count = (NSInteger)outputs.count, first = _row + 1, last = MIN(_row + _column.seen - 1, count), more = count - (last - first + 1), playing = 0;
    for (NSInteger place = 1; place <= count; place++) playing += (place < first || place > last) && outputs[(NSUInteger)place - 1].on;
    LWDotPicture *picture = [[LWDotPicture alloc] initWithColumns:LWPagerColumns rows:LWPagerRows phosphor:_look.phosphor];
    NSString *full = [NSString stringWithFormat:NSLocalizedString(@"%ld more speakers", @"Player, how many are out of sight, at most 21 letters"), (long)more], *brief = [NSString stringWithFormat:NSLocalizedString(@"%ld more", @"Player, how many speakers are out of sight, shorter"), (long)more];
    BOOL fits = [LWDotPicture columnsOfText:full face:LWFaceSmall] <= LWBarColumn - LWPagerInset - 4;
    [picture write:fits ? full : brief column:LWPagerInset row:LWPagerTop face:LWFaceSmall tone:LWToneBright];
    NSString *range = [NSString stringWithFormat:NSLocalizedString(@"%ld-%ld of %ld", @"Player, which speakers are in sight"), (long)first, (long)last, (long)count];
    NSString *others = [NSString stringWithFormat:playing == 1 ? NSLocalizedString(@"%ld plays", @"Player, one speaker out of sight") : NSLocalizedString(@"%ld play", @"Player, several speakers out of sight"), (long)playing];
    [picture write:playing ? others : range column:LWPagerInset row:LWPagerTop + 10 face:LWFaceSmall tone:playing ? LWToneBright : LWToneNormal];
    static const uint8_t up[] = {0x04, 0x0E, 0x1F, 0x04, 0x04, 0x04, 0x04}, down[] = {0x04, 0x04, 0x04, 0x04, 0x1F, 0x0E, 0x04};
    // Each arrow has its own place, so that none jumps when the other comes.
    if (first > 1) [picture writeRows:up column:LWArrowColumn row:LWPagerTop + 10 size:1 tone:LWToneBright];
    if (last < count) [picture writeRows:down column:LWArrowColumn + 7 row:LWPagerTop + 10 size:1 tone:LWToneBright];
    NSInteger length = MAX(lround((double)LWBarRows * (last - first + 1) / count), 2), start = lround((double)(LWBarRows - length) * _row / self.lastRow);
    [picture lightColumn:LWBarColumn row:LWPagerTop width:3 height:LWBarRows tone:LWToneDim strength:0.4];
    [picture lightColumn:LWBarColumn row:LWPagerTop + start width:3 height:length tone:LWToneBright strength:1];
    LWWithoutAnimation(^{ self->_pagerPicture.contents = picture.image; });
    NSString *spoken = [NSString stringWithFormat:NSLocalizedString(@"%ld more speakers, showing %ld to %ld of %ld", @"Player, VoiceOver"), (long)more, (long)first, (long)last, (long)count];
    _pagerText.accessibilityLabel = playing ? [NSString stringWithFormat:@"%@, %@", spoken, others] : spoken;
}

- (NSArray<LWModule *> *)shown {
    return [_modules filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(LWModule *module, id unused) {
        (void)unused;
        return [self isSeen:[self->_modules indexOfObjectIdenticalTo:module]];
    }]];
}

- (NSArray<LWControl *> *)controls {
    NSMutableArray<LWControl *> *controls = [NSMutableArray array];
    for (LWModule *module in self.shown) [controls addObjectsFromArray:module.controls];
    if (self.lastRow > 0) [controls addObjectsFromArray:@[_pagerText, _before, _after]];
    return controls;
}

// MARK: - Scrolling

/// Goes on by rows, as far as there are any.
- (void)turnBy:(NSInteger)rows {
    NSInteger row = MIN(MAX(_row + rows, 0), self.lastRow);
    if (row == _row) return;
    _row = row;
    [self place:NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion ? 0 : LWPageTime];
}

- (void)scroll:(NSEvent *)event at:(CGPoint)place {
    if (event.phase == NSEventPhaseBegan) _wheel = _turn = 0;
    CGFloat dy = event.scrollingDeltaY, dx = event.scrollingDeltaX;
    BOOL precise = event.hasPreciseScrollingDeltas;
    for (LWModule *module in self.shown) {
        if (!module.fader || !CGRectContainsPoint(module.fader.area, place)) continue;
        // A roll on after the fingers have left would carry the volume too far.
        if (event.momentumPhase != NSEventPhaseNone) return;
        if (_turned != module.fader) _turn = 0;
        _turned = module.fader;
        _turn += (fabs(dx) > fabs(dy) ? -dx : dy) * (precise ? 0.5 : 2);
        NSInteger steps = (NSInteger)trunc(_turn);
        _turn -= steps;
        if (steps) [module.fader turnBy:steps];
        return;
    }
    _wheel -= dy / (precise ? LWModuleSize.height / 2 : 1);
    NSInteger rows = (NSInteger)trunc(_wheel);
    _wheel -= rows;
    if (rows) [self turnBy:rows];
}

@end
