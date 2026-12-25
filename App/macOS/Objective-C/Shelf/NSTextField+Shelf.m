//
//  NSTextField+Shelf.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "NSTextField+Shelf.h"
#import "LWSpineView.h"
#import "Macros.h"
#import "NSColor+Shelf.h"

/// What a label keeps free beside its letters.
static const CGFloat kSide = 2;
/// The weight 750 of San Francisco.
static const NSFontWeight kHeadlineWeight = 0.48;

@implementation NSTextField (Shelf)

+ (instancetype)shelfLabelWithSize:(CGFloat)size weight:(NSFontWeight)weight color:(NSColor *)color {
    let label = [self labelWithString:@""];
    label.font = [NSFont systemFontOfSize:size weight:weight];
    label.textColor = color;
    label.lineBreakMode = NSLineBreakByTruncatingTail;
    label.maximumNumberOfLines = 1;
    return label;
}

+ (instancetype)shelfTextWithSize:(CGFloat)size color:(NSColor *)color {
    let label = [self wrappingLabelWithString:@""];
    label.selectable = NO;
    label.font = [NSFont systemFontOfSize:size];
    label.textColor = color;
    return label;
}

+ (instancetype)shelfHeadlineWithText:(NSString *)text {
    let label = [self labelWithAttributedString:[[NSAttributedString alloc] initWithString:text attributes:@{
        NSFontAttributeName: [NSFont systemFontOfSize:44 weight:kHeadlineWeight],
        NSKernAttributeName: @(-1.5),
        NSForegroundColorAttributeName: NSColor.shelfTextColor
    }]];
    label.accessibilityElement = NO;
    [label sizeToFit];
    // The line is taller than the 45 of the design.
    [label setFrameOrigin:NSMakePoint(LWSpineSheetMargin - kSide, LWSpineSheetMargin - (NSHeight(label.frame) - 45) / 2)];
    return label;
}

- (CGFloat)placeAtLeft:(CGFloat)left top:(CGFloat)top width:(CGFloat)width {
    let isLine = self.maximumNumberOfLines == 1;
    let height = isLine ? ceil(self.font.ascender - self.font.descender + self.font.leading) + 1
                        : ceil([self.cell cellSizeForBounds:NSMakeRect(0, 0, width + 2 * kSide, CGFLOAT_MAX)].height);
    self.frame = NSMakeRect(left - kSide, top, width + 2 * kSide, height);
    return top + height;
}

@end
