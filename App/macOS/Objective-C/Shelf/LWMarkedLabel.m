//
//  LWMarkedLabel.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <CoreText/CoreText.h>
#import "LWMarkedLabel.h"
#import "Macros.h"
#import "NSColor+Shelf.h"

@implementation LWMarkedLabel

/// Another text has other letters.
- (void)setStringValue:(NSString *)text {
    _markedRange = NSMakeRange(0, 0);
    super.stringValue = text;
}

- (void)setMarkedRange:(NSRange)range {
    if (NSEqualRanges(range, _markedRange)) return;

    let text = self.stringValue;
    self.stringValue = text;
    if (!range.length || NSMaxRange(range) > text.length) return;

    _markedRange = range;
    let line = [[NSMutableAttributedString alloc] initWithAttributedString:self.attributedStringValue];
    [line addAttribute:NSForegroundColorAttributeName value:NSColor.shelfMarkTextColor range:range];
    self.attributedStringValue = line;
}

- (void)drawRect:(NSRect)dirtyRect {
    if (self.markedRange.length) {
        id line = CFBridgingRelease(CTLineCreateWithAttributedString((CFAttributedStringRef)self.attributedStringValue));
        let room = [self.cell titleRectForBounds:self.bounds];
        // The cell keeps this free beside its letters.
        let left = NSMinX(room) + 2, right = NSMaxX(room) - 2;
        let from = left + CTLineGetOffsetForStringIndex((CTLineRef)line, (CFIndex)self.markedRange.location, NULL);
        let to = MIN(right, left + CTLineGetOffsetForStringIndex((CTLineRef)line, (CFIndex)NSMaxRange(self.markedRange), NULL));
        let height = ceil(self.font.ascender - self.font.descender);
        if (from < to) [NSColor fillShelfMarkFrom:from to:to top:NSMinY(room) height:height];
    }
    [super drawRect:dirtyRect];
}

@end
