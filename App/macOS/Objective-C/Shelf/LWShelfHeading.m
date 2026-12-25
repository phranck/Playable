//
//  LWShelfHeading.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWShelfHeading.h"

@implementation LWShelfHeading

- (instancetype)initWithText:(NSString *)text {
    if (!(self = [super initWithFrame:NSZeroRect])) return nil;

    self.accessibilityElement = YES;
    self.accessibilityRole = @"AXHeading";
    self.accessibilityLabel = text;
    self.focusRingType = NSFocusRingTypeNone;
    return self;
}

- (BOOL)acceptsFirstResponder { return YES; }

/// The tabulator key passes by, because there is nothing to press.
- (BOOL)canBecomeKeyView { return NO; }

@end
