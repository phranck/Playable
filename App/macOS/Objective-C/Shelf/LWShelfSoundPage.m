//
//  LWShelfSoundPage.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWShelfSoundPage.h"
#import "LWChoiceControl.h"
#import "LWConstants.h"
#import "LWLevelControl.h"
#import "LWPillButton.h"
#import "LWShelfDevice.h"
#import "LWShelfPlayer.h"
#import "LWShelfPlayerWords.h"
#import "LWShelfSound.h"
#import "Macros.h"
#import "NSColor+Shelf.h"

static const CGFloat kFirstBar = 18, kGap = 8, kOffGap = 10, kNoteGap = 14;
static const CGFloat kPartTop = 26, kPartBottom = 8;
/// The weight 700 of San Francisco.
static const NSFontWeight kPartWeight = 0.4;
static const CGFloat kOutputRadius = 16, kOutputPadding = 18, kOutputLine = 1.5, kSpinnerSide = 16;

/// A speaker that is off. Pressing it anywhere switches it on.
@interface LWShelfSilentOutput : LWShelfControl
@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy, nullable) NSString *product;
@property (nonatomic, strong, nullable) NSImage *image;
@property (nonatomic, getter=isBusy) BOOL busy;
@end

@implementation LWShelfSilentOutput {
    NSProgressIndicator *_spinner;
}

- (void)setFrameSize:(NSSize)size {
    [super setFrameSize:size];
    self.layer.cornerRadius = kOutputRadius;
    [self placeSpinner];
}

- (void)setProduct:(NSString *)product {
    _product = [product copy];
    let device = product ? [NSString stringWithFormat:@"%@, %@", self.name, product] : self.name;
    self.accessibilityLabel = [NSString stringWithFormat:NSLocalizedString(@"Turn on %@", @"VoiceOver label of an output"), device];
    self.needsDisplay = YES;
}

- (void)setBusy:(BOOL)busy {
    if (busy == _busy) return;
    _busy = busy;
    self.accessibilityValueDescription = busy ? NSLocalizedString(@"Connecting…", @"Player") : nil;
    [_spinner removeFromSuperview];
    _spinner = busy ? self.newSpinner : nil;
    if (_spinner) [self addSubview:_spinner];
    [self placeSpinner];
    [self redraw];
}

- (NSProgressIndicator *)newSpinner {
    let spinner = NSProgressIndicator.new;
    spinner.style = NSProgressIndicatorStyleSpinning;
    spinner.controlSize = NSControlSizeSmall;
    spinner.indeterminate = YES;
    spinner.accessibilityElement = NO;
    [spinner startAnimation:nil];
    return spinner;
}

- (void)placeSpinner {
    _spinner.frame = NSMakeRect(NSWidth(self.bounds) - kOutputPadding - kSpinnerSide, (NSHeight(self.bounds) - kSpinnerSide) / 2, kSpinnerSide, kSpinnerSide);
}

- (void)drawRect:(NSRect)dirtyRect {
    let shape = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds, kOutputLine / 2, kOutputLine / 2)
                                                xRadius:kOutputRadius - kOutputLine / 2 yRadius:kOutputRadius - kOutputLine / 2];
    let text = NSColor.shelfTextColor;
    [[text colorWithAlphaComponent:self.isPressed ? 0.1 : self.isLit ? 0.05 : 0] setFill];
    [shape fill];
    shape.lineWidth = kOutputLine;
    [[text colorWithAlphaComponent:NSWorkspace.sharedWorkspace.accessibilityDisplayShouldIncreaseContrast ? 0.6 : 0.11] setStroke];
    [shape stroke];

    var room = NSInsetRect(self.bounds, kOutputPadding, 0);
    if (self.isBusy) room.size.width -= kSpinnerSide + kOutputPadding;
    LWShelfDrawDevice(self.name, self.product, self.image, room, text);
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
    NSTextField *_outputsTitle, *_endTitle, *_note;
    LWLevelControl *_level;
    NSArray<LWShelfOutputRow *> *_rows;
    LWPillButton *_onlyHere, *_settings;
    LWChoiceControl *_end;
}

/// The choices for the end in seconds, in the order of their words.
+ (NSArray<NSNumber *> *)delays { return @[@0, @900, @1800, @3600]; }

/// The title of a part, which VoiceOver finds as a heading.
+ (NSTextField *)partWithTitle:(NSString *)title {
    let label = [self labelWithText:title size:17 weight:kPartWeight tracking:0];
    label.accessibilityRole = @"AXHeading";
    return label;
}

- (instancetype)initWithPlayer:(LWShelfPlayer *)player sound:(LWShelfSound *)sound {
    if (!(self = [super initWithTitle:LWShelfPlayerWords.soundPage])) return nil;

    _player = player;
    _sound = sound;
    _rows = @[];
    @weakify(self);
    _level = [[LWLevelControl alloc] initWithName:NSLocalizedString(@"Volume", @"Sound page")];
    _level.change = ^(double level) { @strongify(self); self->_sound.level = (float)level; };
    _outputsTitle = [self.class partWithTitle:NSLocalizedString(@"Where It Plays", @"Sound page")];
    _onlyHere = [[LWPillButton alloc] initWithTitle:NSLocalizedString(@"Only This Mac", @"Sound page, takes the sound back from all speakers") height:LWPillHeight];
    _onlyHere.action = ^{ @strongify(self); [self->_sound playOnlyHere]; };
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
    return self;
}

/// Puts everything on the sheet in the order VoiceOver and the tabulator key follow.
- (void)gather {
    let views = [NSMutableArray<NSView *> arrayWithArray:@[_level, _outputsTitle, _onlyHere]];
    for (LWShelfOutputRow *row in _rows) [views addObjectsFromArray:row.views];
    [views addObjectsFromArray:@[_note, _settings, _endTitle, _end]];
    [self takeViews:views];
}

// MARK: - Colors

- (void)setGround:(NSColor *)ground ink:(NSColor *)ink {
    [super setGround:ground ink:ink];
    [self colorBar:_level];
    for (LWShelfOutputRow *row in _rows) if (row.bar) [self colorBar:row.bar];
}

- (void)colorBar:(LWLevelControl *)bar {
    bar.fillColor = self.ground;
    bar.letteringColor = self.ink;
    bar.needsDisplay = YES;
}

// MARK: - What it shows

- (void)refresh {
    let old = [NSMutableDictionary<NSString *, LWShelfOutputRow *> new];
    for (LWShelfOutputRow *row in _rows) old[row.identifier] = row;

    let rows = [NSMutableArray<LWShelfOutputRow *> new];
    for (LWShelfOutput *output in _sound.outputs) {
        var row = old[output.identifier];
        if (!row || (row.bar != nil) != output.isOn) row = [self rowFor:output];
        [row.bar setLevel:output.level animated:_sound.takesKeptLevel];
        row.bar.enabled = !output.isBusy;
        row.off.enabled = _sound.canSwitchOff && !output.isBusy;
        row.silent.busy = output.isBusy;
        // The network tells the full name later than the speaker itself.
        row.bar.product = row.silent.product = output.product;
        [rows addObject:row];
    }
    _rows = rows;
    [_level setLevel:_sound.level animated:_sound.takesKeptLevel];
    _onlyHere.hidden = !_sound.canPlayOnlyHere;
    _note.stringValue = _sound.note ?: @"";
    _note.hidden = !_sound.note;
    _settings.hidden = !_sound.settingsHelp;
    let choice = [self.class.delays indexOfObject:@(_player.state.stopDelay)];
    _end.chosenIndex = choice == NSNotFound ? NSNotFound : (NSInteger)choice;
    [self gather];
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
        row.silent.image = output.image;
        row.silent.action = toggle;
        return row;
    }
    row.bar = [[LWLevelControl alloc] initWithName:output.name];
    row.bar.image = output.image;
    row.bar.change = ^(double level) { @strongify(self); [self->_sound setLevel:(float)level ofOutput:identifier]; };
    [self colorBar:row.bar];
    row.off = [[LWPillButton alloc] initWithTitle:NSLocalizedString(@"Off", @"Sound page, turns an output off") height:LWPillHeight];
    row.off.accessibilityLabel = [NSString stringWithFormat:NSLocalizedString(@"Turn off %@", @"VoiceOver label of an output"), output.name];
    row.off.action = toggle;
    return row;
}

// MARK: - Places

- (CGFloat)layoutSheetFrom:(CGFloat)top width:(CGFloat)width {
    var y = top + kFirstBar;
    _level.frame = NSMakeRect(LWPlayerPageMargin, y, width, LWLevelHeight);
    y = NSMaxY(_level.frame) + kPartTop;
    [_outputsTitle setFrameOrigin:NSMakePoint(LWPlayerPageMargin - 2, y)];
    let onlyHere = _onlyHere.intrinsicContentSize.width;
    _onlyHere.frame = NSMakeRect(LWPlayerPageMargin + width - onlyHere, NSMidY(_outputsTitle.frame) - LWPillHeight / 2, onlyHere, LWPillHeight);
    // The room for the button is always there, so nothing moves when it comes.
    y = NSMaxY(_onlyHere.frame) + kPartBottom;

    for (LWShelfOutputRow *row in _rows) {
        let off = row.off ? row.off.intrinsicContentSize.width : 0;
        row.silent.frame = NSMakeRect(LWPlayerPageMargin, y, width, LWLevelHeight);
        row.bar.frame = NSMakeRect(LWPlayerPageMargin, y, width - off - kOffGap, LWLevelHeight);
        row.off.frame = NSMakeRect(LWPlayerPageMargin + width - off, y + (LWLevelHeight - LWPillHeight) / 2, off, LWPillHeight);
        y += LWLevelHeight + kGap;
    }
    y -= kGap;
    if (!_note.isHidden) {
        _note.frame = NSMakeRect(LWPlayerPageMargin - 2, y + kNoteGap, width + 4, ceil([_note sizeThatFits:NSMakeSize(width + 4, CGFLOAT_MAX)].height));
        y = NSMaxY(_note.frame);
    }
    if (!_settings.isHidden) {
        [_settings setFrameOrigin:NSMakePoint(LWPlayerPageMargin, y + kNoteGap)];
        y = NSMaxY(_settings.frame);
    }
    [_endTitle setFrameOrigin:NSMakePoint(LWPlayerPageMargin - 2, y + kPartTop)];
    y = NSMaxY(_endTitle.frame) + kPartBottom;
    _end.frame = NSMakeRect(LWPlayerPageMargin, y, width, [_end heightForWidth:width]);
    return NSMaxY(_end.frame);
}

@end
