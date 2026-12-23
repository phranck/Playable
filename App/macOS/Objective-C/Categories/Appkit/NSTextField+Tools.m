//
//  Created by Frank Gregor on 12/02/15.
//  Copyright (c) 2015 LAYERED. All rights reserved.
//

#import "NSTextField+Tools.h"

@implementation LWPlainLabel

- (BOOL)allowsVibrancy {
    return NO;
}

@end


@implementation NSTextField (Tools)

+ (instancetype)playableLabel {
    let label = [[self alloc] initWithFrame:NSZeroRect];
    label.translatesAutoresizingMaskIntoConstraints = NO;
    label.wantsLayer      = YES;
    label.backgroundColor = NSColor.clearColor;
    label.textColor       = NSColor.controlTextColor;
    label.selectable      = NO;
    label.editable        = NO;
    label.bordered        = NO;

    return label;
}

- (void)setStringValue:(NSString *_Nonnull)stringValue animated:(BOOL)animated {
    if (!animated) {
        self.stringValue = stringValue;
        return;
    }

    let overlayTextField = [self ccn_overlayClone];
    self.stringValue = stringValue;
    [self ccn_crossfadeFromOverlay:overlayTextField];
}

// MARK: - Animated Value Changes

// The old text stays visible through a copy of this field placed on top of it, because a text field
// cannot show two values at once. The clone is taken before the new value is set.
- (NSTextField *)ccn_overlayClone {
    NSTextField *overlayTextField          = [NSTextField new];
    overlayTextField.frame                 = self.frame;
    overlayTextField.autoresizingMask      = self.autoresizingMask;
    overlayTextField.alignment             = self.alignment;
    overlayTextField.font                  = self.font;
    overlayTextField.textColor             = self.textColor;
    overlayTextField.editable              = self.editable;
    overlayTextField.selectable            = self.selectable;
    overlayTextField.backgroundColor       = self.backgroundColor;
    overlayTextField.drawsBackground       = self.drawsBackground;
    overlayTextField.bordered              = self.bordered;
    overlayTextField.bezeled               = self.bezeled;
    overlayTextField.enabled               = self.enabled;
    overlayTextField.attributedStringValue = self.attributedStringValue;
    overlayTextField.wantsLayer            = YES;
    [self.superview addSubview:overlayTextField];

    return overlayTextField;
}

- (void)ccn_crossfadeFromOverlay:(NSTextField *)overlayTextField {
    self.alphaValue = 0.0;

    __weak typeof(self) wSelf = self;
    [[NSOperationQueue mainQueue] addOperationWithBlock:^{
        [NSAnimationContext runAnimationGroup:^(NSAnimationContext *context) {
            wSelf.animator.alphaValue = 1.0;
            overlayTextField.animator.alphaValue = 0;

        } completionHandler:^{
            [overlayTextField removeFromSuperview];
        }];
    }];
}

@end
