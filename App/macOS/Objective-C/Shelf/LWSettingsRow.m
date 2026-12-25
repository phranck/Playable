//
//  LWSettingsRow.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWSettingsRow.h"
#import "LWChoiceControl.h"
#import "LWSettingsFlow.h"
#import "LWSettingsText.h"
#import "LWShelfLettering.h"
#import "Macros.h"
#import "NSColor+Shelf.h"

static const CGFloat kPadding = 17, kNoteGap = 3, kControlGap = 11;
/// The distance between the text and what stands at its right.
static const CGFloat kAccessoryGap = 16;
static const CGFloat kAccessoryTop = 19;
static const CGFloat kLine = 0.08;

@implementation LWSettingsRow {
    NSTextField *_title, *_note;
    NSView *_accessory, *_control;
}

- (instancetype)initWithTitle:(NSString *)title note:(NSString *)note control:(NSView *)control {
    return [self initWithTitle:title note:note accessory:nil control:control];
}

- (instancetype)initWithTitle:(NSString *)title note:(NSString *)note accessory:(NSView *)accessory control:(NSView *)control {
    if (!(self = [super initWithFrame:NSZeroRect])) return nil;

    _title = LWSettingsLabel(title, 16, LWShelfStrongWeight, NSColor.shelfTextColor);
    [self addSubview:_title];
    if (note) {
        _note = LWSettingsLabel(note, 13.5, NSFontWeightRegular, NSColor.shelfSecondaryTextColor);
        [self addSubview:_note];
    }
    _accessory = accessory;
    if (accessory) [self addSubview:accessory];
    _control = control;
    if (control) [self addSubview:control];
    if (note) self.note = note;
    return self;
}

- (NSString *)note { return _note.stringValue; }

- (void)setNote:(NSString *)note {
    _note.stringValue = note ?: @"";
    // Whoever reaches the control hears the explanation without looking for it.
    (_accessory ?: _control).accessibilityHelp = note;
}

- (BOOL)isFlipped { return YES; }

- (void)setHasLine:(BOOL)hasLine {
    _hasLine = hasLine;
    self.needsDisplay = YES;
}

- (void)setFrameSize:(NSSize)size {
    [super setFrameSize:size];
    [self arrangeInWidth:size.width];
    self.needsDisplay = YES;
}

- (CGFloat)heightForWidth:(CGFloat)width { return [self arrangeInWidth:width]; }

- (CGFloat)arrangeInWidth:(CGFloat)width {
    let room = width - (_accessory ? NSWidth(_accessory.frame) + kAccessoryGap : 0);
    var bottom = LWSettingsPlace(_title, 0, kPadding, room);
    if (_note) bottom = LWSettingsPlace(_note, 0, bottom + kNoteGap, room);
    if (_accessory) {
        var top = kAccessoryTop;
        if (!_note) {
            // Two things in one line share their middle.
            let height = NSHeight(_accessory.frame);
            let middle = MAX(NSMidY(_title.frame), kPadding + height / 2);
            bottom = LWSettingsPlace(_title, 0, round(middle - NSHeight(_title.frame) / 2), room);
            top = round(middle - height / 2);
        }
        [_accessory setFrameOrigin:NSMakePoint(width - NSWidth(_accessory.frame), top)];
        bottom = MAX(bottom, NSMaxY(_accessory.frame));
    }
    if (_control) {
        let wraps = [_control isKindOfClass:LWChoiceControl.class] || [_control isKindOfClass:LWSettingsFlow.class];
        let size = wraps ? NSMakeSize(width, [(LWSettingsFlow *)_control heightForWidth:width]) : _control.frame.size;
        _control.frame = NSMakeRect(0, bottom + kControlGap, size.width, size.height);
        bottom = NSMaxY(_control.frame);
    }
    return ceil(bottom + kPadding);
}

- (void)drawRect:(NSRect)dirtyRect {
    if (!self.hasLine) return;

    [[NSColor.shelfTextColor colorWithAlphaComponent:kLine] setFill];
    NSRectFillUsingOperation(NSMakeRect(0, NSHeight(self.bounds) - 1, NSWidth(self.bounds), 1), NSCompositingOperationSourceOver);
}

@end
