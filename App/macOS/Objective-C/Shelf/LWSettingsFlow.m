//
//  LWSettingsFlow.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWSettingsFlow.h"
#import "LWInputField.h"
#import "LWSettingsText.h"
#import "Macros.h"

static const CGFloat kGap = 8, kRowGap = 10;
/// The greatest width of an input field.
static const CGFloat kFieldWidth = 360;

@implementation LWSettingsFlow {
    NSArray<NSView *> *_items;
}

- (instancetype)initWithItems:(NSArray<NSView *> *)items {
    if (!(self = [super initWithFrame:NSZeroRect])) return nil;

    _items = [items copy];
    for (NSView *item in items) [self addSubview:item];
    return self;
}

- (BOOL)isFlipped { return YES; }

- (void)setFrameSize:(NSSize)size {
    [super setFrameSize:size];
    [self arrangeInWidth:size.width];
}

- (CGFloat)heightForWidth:(CGFloat)width { return [self arrangeInWidth:width]; }

/// Gives every view its place and answers with the height of all rows.
- (CGFloat)arrangeInWidth:(CGFloat)width {
    var x = 0.0, top = 0.0, bottom = 0.0;
    for (NSView *item in _items) {
        if (item.isHidden) continue;

        let isLabel = [item isKindOfClass:NSTextField.class];
        let isWide = isLabel || [item isKindOfClass:LWInputField.class];
        let size = isWide ? NSMakeSize(width, NSHeight(item.frame)) : NSMakeSize(MIN(NSWidth(item.frame), width), NSHeight(item.frame));
        if (bottom > 0 && (isWide || x + size.width > width)) {
            x = 0;
            top = bottom + kRowGap;
        }
        if (isLabel) bottom = LWSettingsPlace((NSTextField *)item, 0, top, width);
        else {
            item.frame = NSMakeRect(x, top, isWide ? MIN(width, kFieldWidth) : size.width, size.height);
            bottom = MAX(bottom, top + size.height);
        }
        // After a row of its own nothing else fits.
        x = isWide ? width : x + size.width + kGap;
    }
    return bottom;
}

@end
