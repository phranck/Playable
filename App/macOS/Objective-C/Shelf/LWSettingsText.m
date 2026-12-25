//
//  LWSettingsText.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWSettingsText.h"
#import "Macros.h"

/// What a label keeps free on either side of its letters, in points.
static const CGFloat kLabelInset = 2;

NSString *LWSettingsText(NSString *key) {
    return [NSBundle.mainBundle localizedStringForKey:key value:nil table:@"Settings"];
}

NSTextField *LWSettingsLabel(NSString *text, CGFloat size, NSFontWeight weight, NSColor *color) {
    let label = [NSTextField wrappingLabelWithString:text];
    label.font = [NSFont systemFontOfSize:size weight:weight];
    label.textColor = color;
    label.selectable = NO;
    return label;
}

CGFloat LWSettingsPlace(NSTextField *label, CGFloat left, CGFloat top, CGFloat width) {
    let room = width + 2 * kLabelInset;
    let height = ceil([label.cell cellSizeForBounds:NSMakeRect(0, 0, room, CGFLOAT_MAX)].height);
    label.frame = NSMakeRect(left - kLabelInset, top, room, height);
    return top + height;
}
