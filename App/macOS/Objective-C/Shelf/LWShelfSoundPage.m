//
//  LWShelfSoundPage.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWShelfSoundPage.h"
#import "LWChoiceControl.h"
#import "LWConstants.h"
#import "LWLevelControl.h"
#import "LWPillButton.h"
#import "LWShelfHeading.h"
#import "LWShelfLettering.h"
#import "LWShelfMotion.h"
#import "LWShelfPlayer.h"
#import "LWShelfPlayerWords.h"
#import "LWShelfSound.h"
#import "Macros.h"
#import "NSColor+Shelf.h"

static const CGFloat kMargin = 34;
static const CGFloat kFirstBar = 18, kGap = 8, kOffGap = 10, kNoteGap = 14;
static const CGFloat kPartTop = 26, kPartBottom = 8;
/// The weights 750 and 700 of San Francisco.
static const NSFontWeight kHeadingWeight = 0.48, kPartWeight = 0.4;
/// How far an edge fades beyond which the page goes on.
static const CGFloat kFade = 48;
static const CGFloat kOutputRadius = 16, kOutputPadding = 18, kOutputLine = 1.5;

/// Counts from the top.
@interface LWShelfSoundSheet : NSView
@end

@implementation LWShelfSoundSheet
- (BOOL)isFlipped { return YES; }
@end

/// A speaker that is off. Pressing it anywhere switches it on.
@interface LWShelfSilentOutput : LWShelfControl
@property (nonatomic, copy) NSString *name;
@property (nonatomic, getter=isBusy) BOOL busy;
@end

@implementation LWShelfSilentOutput

- (void)setFrameSize:(NSSize)size {
    [super setFrameSize:size];
    self.layer.cornerRadius = kOutputRadius;
}

- (void)setBusy:(BOOL)busy {
    if (busy == _busy) return;
    _busy = busy;
    self.accessibilityValueDescription = busy ? self.note : nil;
    [self redraw];
}

- (NSString *)note { return NSLocalizedString(@"Connecting…", @"Player"); }

- (void)drawRect:(NSRect)dirtyRect {
    let shape = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds, kOutputLine / 2, kOutputLine / 2)
                                                xRadius:kOutputRadius - kOutputLine / 2 yRadius:kOutputRadius - kOutputLine / 2];
    let text = NSColor.shelfTextColor;
    [[text colorWithAlphaComponent:self.isPressed ? 0.1 : self.isLit ? 0.05 : 0] setFill];
    [shape fill];
    shape.lineWidth = kOutputLine;
    [[text colorWithAlphaComponent:NSWorkspace.sharedWorkspace.accessibilityDisplayShouldIncreaseContrast ? 0.6 : 0.11] setStroke];
    [shape stroke];

    let middle = NSMidY(self.bounds);
    var room = NSWidth(self.bounds) - 2 * kOutputPadding;
    if (self.isBusy) {
        let note = [[LWShelfLettering alloc] initWithText:self.note font:[NSFont systemFontOfSize:15] limit:room / 2];
        [note drawAtLeft:NSWidth(self.bounds) - kOutputPadding - note.width middle:middle color:text];
        room -= note.width + kOutputPadding;
    }
    let name = [[LWShelfLettering alloc] initWithText:self.name font:[NSFont systemFontOfSize:16 weight:LWShelfStrongWeight] limit:room];
    [name drawAtLeft:kOutputPadding middle:middle color:text];
}

@end

/// An output with whatever stands in its row.
@interface LWShelfOutputRow : NSObject
@property (nonatomic, copy) NSString *identifier;
@property (nonatomic, strong, nullable) LWLevelControl *bar;
@property (nonatomic, strong, nullable) LWPillButton *off;
@property (nonatomic, strong, nullable) LWShelfSilentOutput *silent;
@end

@implementation LWShelfOutputRow
- (NSArray<NSView *> *)views { return self.silent ? @[self.silent] : @[self.bar, self.off]; }
@end

@implementation LWShelfSoundPage {
    LWShelfPlayer *_player;
    LWShelfSound *_sound;
    NSColor *_ground, *_ink;
    NSScrollView *_scroller;
    /// Holds the scroller and carries the soft edges.
    LWShelfSoundSheet *_window;
    CAGradientLayer *_edges;
    LWShelfSoundSheet *_sheet;
    NSTextField *_headline, *_outputsTitle, *_endTitle, *_note;
    LWLevelControl *_level;
    NSArray<LWShelfOutputRow *> *_rows;
    LWPillButton *_settings;
    LWChoiceControl *_end;
}

/// The choices for the end in seconds, in the order of their words.
+ (NSArray<NSNumber *> *)delays { return @[@0, @900, @1800, @3600]; }

+ (NSTextField *)labelWithText:(NSString *)text size:(CGFloat)size weight:(NSFontWeight)weight tracking:(CGFloat)tracking {
    let label = [NSTextField labelWithAttributedString:[[NSAttributedString alloc] initWithString:text attributes:@{
        NSFontAttributeName: [NSFont systemFontOfSize:size weight:weight], NSKernAttributeName: @(tracking),
        NSForegroundColorAttributeName: NSColor.shelfTextColor
    }]];
    [label sizeToFit];
    return label;
}

/// The title of a part, which VoiceOver finds as a heading.
+ (NSTextField *)partWithTitle:(NSString *)title {
    let label = [self labelWithText:title size:17 weight:kPartWeight tracking:0];
    label.accessibilityRole = @"AXHeading";
    return label;
}

- (instancetype)initWithPlayer:(LWShelfPlayer *)player sound:(LWShelfSound *)sound {
    if (!(self = [super initWithFrame:NSZeroRect])) return nil;

    _player = player;
    _sound = sound;
    _ground = NSColor.shelfTextColor;
    _ink = NSColor.shelfPaperColor;
    _rows = @[];
    self.wantsLayer = YES;
    self.accessibilityElement = YES;
    self.accessibilityRole = NSAccessibilityGroupRole;
    self.accessibilityLabel = LWShelfPlayerWords.soundPage;

    _sheet = LWShelfSoundSheet.new;
    _scroller = NSScrollView.new;
    _scroller.drawsBackground = NO;
    _scroller.hasVerticalScroller = YES;
    _scroller.autohidesScrollers = YES;
    _scroller.scrollerStyle = NSScrollerStyleOverlay;
    _scroller.automaticallyAdjustsContentInsets = NO;
    _scroller.documentView = _sheet;
    _scroller.accessibilityLabel = LWShelfPlayerWords.soundPage;
    _window = LWShelfSoundSheet.new;
    _window.wantsLayer = YES;
    [_window addSubview:_scroller];
    [self addSubview:_window];
    _edges = CAGradientLayer.layer;
    _window.layer.mask = _edges;
    _scroller.contentView.postsBoundsChangedNotifications = YES;
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(softenEdges) name:NSViewBoundsDidChangeNotification object:_scroller.contentView];

    _headline = [self.class labelWithText:LWShelfPlayerWords.soundPage size:44 weight:kHeadingWeight tracking:-1.5];
    _headline.accessibilityElement = NO;
    _heading = [[LWShelfHeading alloc] initWithText:_headline.stringValue];

    @weakify(self);
    _level = [[LWLevelControl alloc] initWithName:NSLocalizedString(@"Volume", @"Sound page")];
    _level.change = ^(double level) { @strongify(self); self->_sound.level = (float)level; };
    _outputsTitle = [self.class partWithTitle:NSLocalizedString(@"Where It Plays", @"Sound page")];
    _note = [NSTextField wrappingLabelWithString:@""];
    _note.selectable = NO;
    _note.font = [NSFont systemFontOfSize:15];
    _note.textColor = NSColor.shelfTextColor;
    _settings = [[LWPillButton alloc] initWithTitle:NSLocalizedString(@"Open System Settings", @"") height:LWPillHeight];
    _settings.action = ^{ [NSWorkspace.sharedWorkspace openURL:[NSURL URLWithString:LWLocalNetworkSettingsAddress]]; };

    let end = NSLocalizedString(@"Stop by Itself", @"Sound page");
    _endTitle = [self.class partWithTitle:end];
    _end = [[LWChoiceControl alloc] initWithName:end options:@[
        NSLocalizedString(@"Never", @"Sound page, when the sound stops by itself"), NSLocalizedString(@"In 15 min", @"Sound page, when the sound stops by itself"),
        NSLocalizedString(@"In 30 min", @"Sound page, when the sound stops by itself"), NSLocalizedString(@"In an Hour", @"Sound page, when the sound stops by itself")
    ]];
    _end.choose = ^(NSInteger index) { @strongify(self); [self->_player stopAfter:self.class.delays[(NSUInteger)index].doubleValue]; };
    [self gather];
    [self color];
    return self;
}

- (BOOL)isFlipped { return YES; }

/// Nothing here belongs to the shelf below.
- (void)mouseDown:(NSEvent *)event {}

- (NSArray<NSView *> *)contents { return _sheet.subviews; }

/// Puts everything on the sheet in the order VoiceOver and the tabulator key follow.
- (void)gather {
    let views = [NSMutableArray<NSView *> arrayWithArray:@[_headline, _heading, _level, _outputsTitle]];
    for (LWShelfOutputRow *row in _rows) [views addObjectsFromArray:row.views];
    [views addObjectsFromArray:@[_note, _settings, _endTitle, _end]];
    if (![_sheet.subviews isEqualToArray:views]) _sheet.subviews = views;
}

// MARK: - Colors

- (void)setGround:(NSColor *)ground ink:(NSColor *)ink {
    _ground = ground;
    _ink = ink;
    [self colorBar:_level];
    for (LWShelfOutputRow *row in _rows) if (row.bar) [self colorBar:row.bar];
}

- (void)colorBar:(LWLevelControl *)bar {
    bar.fillColor = _ground;
    bar.letteringColor = _ink;
    bar.needsDisplay = YES;
}

- (void)color {
    [self.effectiveAppearance performAsCurrentDrawingAppearance:^{ self.layer.backgroundColor = NSColor.shelfSheetColor.CGColor; }];
}

- (void)viewDidChangeEffectiveAppearance {
    [super viewDidChangeEffectiveAppearance];
    [self color];
}

// MARK: - What it shows

- (void)refresh {
    let old = [NSMutableDictionary<NSString *, LWShelfOutputRow *> new];
    for (LWShelfOutputRow *row in _rows) old[row.identifier] = row;

    let rows = [NSMutableArray<LWShelfOutputRow *> new];
    for (LWShelfOutput *output in _sound.outputs) {
        var row = old[output.identifier];
        if (!row || (row.bar != nil) != output.isOn) row = [self rowFor:output];
        row.bar.level = output.level;
        row.bar.enabled = !output.isBusy;
        row.off.enabled = _sound.canSwitchOff && !output.isBusy;
        row.silent.busy = output.isBusy;
        [rows addObject:row];
    }
    _rows = rows;
    _level.level = _sound.level;
    _note.stringValue = _sound.note ?: @"";
    _note.hidden = !_sound.note;
    _settings.hidden = !_sound.settingsHelp;
    let choice = [self.class.delays indexOfObject:@(_player.state.stopDelay)];
    _end.chosenIndex = choice == NSNotFound ? NSNotFound : (NSInteger)choice;
    [self gather];
    self.needsLayout = YES;
}

- (LWShelfOutputRow *)rowFor:(LWShelfOutput *)output {
    let row = LWShelfOutputRow.new;
    let identifier = output.identifier;
    row.identifier = identifier;
    @weakify(self);
    dispatch_block_t toggle = ^{ @strongify(self); [self->_sound toggleOutput:identifier]; };
    if (!output.isOn) {
        row.silent = LWShelfSilentOutput.new;
        row.silent.name = output.name;
        row.silent.accessibilityLabel = [NSString stringWithFormat:NSLocalizedString(@"Turn on %@", @"VoiceOver label of an output"), output.name];
        row.silent.action = toggle;
        return row;
    }
    row.bar = [[LWLevelControl alloc] initWithName:output.name];
    row.bar.change = ^(double level) { @strongify(self); [self->_sound setLevel:(float)level ofOutput:identifier]; };
    [self colorBar:row.bar];
    row.off = [[LWPillButton alloc] initWithTitle:NSLocalizedString(@"Off", @"Sound page, turns an output off") height:LWPillHeight];
    row.off.accessibilityLabel = [NSString stringWithFormat:NSLocalizedString(@"Turn off %@", @"VoiceOver label of an output"), output.name];
    row.off.action = toggle;
    return row;
}

// MARK: - Places

- (void)setFrameSize:(NSSize)size {
    [super setFrameSize:size];
    self.needsLayout = YES;
}

- (void)layout {
    [super layout];
    _window.frame = _scroller.frame = self.bounds;
    let width = NSWidth(self.bounds) - 2 * kMargin;

    // A label keeps 2 points beside its text, and its line is taller than the 45 of the design.
    [_headline setFrameOrigin:NSMakePoint(kMargin - 2, kMargin - (NSHeight(_headline.frame) - 45) / 2)];
    _heading.frame = _headline.frame;
    var y = kMargin + 45 + kFirstBar;
    _level.frame = NSMakeRect(kMargin, y, width, LWLevelHeight);
    y = NSMaxY(_level.frame) + kPartTop;
    [_outputsTitle setFrameOrigin:NSMakePoint(kMargin - 2, y)];
    y = NSMaxY(_outputsTitle.frame) + kPartBottom;

    for (LWShelfOutputRow *row in _rows) {
        let off = row.off ? row.off.intrinsicContentSize.width : 0;
        row.silent.frame = NSMakeRect(kMargin, y, width, LWLevelHeight);
        row.bar.frame = NSMakeRect(kMargin, y, width - off - kOffGap, LWLevelHeight);
        row.off.frame = NSMakeRect(kMargin + width - off, y + (LWLevelHeight - LWPillHeight) / 2, off, LWPillHeight);
        y += LWLevelHeight + kGap;
    }
    y -= kGap;
    if (!_note.isHidden) {
        _note.frame = NSMakeRect(kMargin - 2, y + kNoteGap, width + 4, ceil([_note sizeThatFits:NSMakeSize(width + 4, CGFLOAT_MAX)].height));
        y = NSMaxY(_note.frame);
    }
    if (!_settings.isHidden) {
        [_settings setFrameOrigin:NSMakePoint(kMargin, y + kNoteGap)];
        y = NSMaxY(_settings.frame);
    }
    [_endTitle setFrameOrigin:NSMakePoint(kMargin - 2, y + kPartTop)];
    y = NSMaxY(_endTitle.frame) + kPartBottom;
    _end.frame = NSMakeRect(kMargin, y, width, [_end heightForWidth:width]);
    _sheet.frame = NSMakeRect(0, 0, NSWidth(self.bounds), MAX(NSHeight(self.bounds), NSMaxY(_end.frame) + kMargin));
    [self softenEdges];
}

- (CGFloat)roomAbove { return MAX(0, NSMinY(_scroller.contentView.bounds)); }
- (CGFloat)roomBelow { return MAX(0, NSHeight(_sheet.frame) - NSMaxY(_scroller.contentView.bounds)); }
- (BOOL)goesOnAbove { return self.roomAbove >= 1; }
- (BOOL)goesOnBelow { return self.roomBelow >= 1; }

/// An edge gets the softer the more lies beyond it, up to a limit.
- (void)softenEdges {
    let height = NSHeight(self.bounds);
    if (height <= 2 * kFade) return;

    id (^alpha)(CGFloat) = ^(CGFloat room) { return (id)[NSColor colorWithWhite:0 alpha:1 - MIN(1, room / kFade)].CGColor; };
    LWShelfAtOnce(^{
        self->_edges.frame = self->_window.bounds;
        self->_edges.locations = @[@0, @(kFade / height), @(1 - kFade / height), @1];
        self->_edges.colors = @[alpha(self.roomAbove), alpha(0), alpha(0), alpha(self.roomBelow)];
    });
}

@end
