//
//  Created by Frank Gregor on 04/04/2017.
//  Copyright © 2017 LAYERED. All rights reserved.
//

#import "LWPlayerVolumeSlider.h"

NSString *const LWPlayerVolumeSliderActionNotification = @"LWPlayerVolumeSliderActionNotification";

@implementation LWPlayerVolumeSlider

- (instancetype)init {
    self = [super init];
    if (!self) return nil;

    self.translatesAutoresizingMaskIntoConstraints = NO;

    return self;
}

// MARK: - Custom Accessors

- (void)setActionHandler:(LWPlayerVolumeSliderAction)actionHandler {
    if (actionHandler) {
        _actionHandler = [actionHandler copy];
        self.target = self;
        self.action = @selector(handleSliderAction:);
    }
    else {
        _actionHandler = nil;
        self.target = nil;
        self.action = nil;
    }
}

// MARK: - Actions

- (void)handleSliderAction:(LWPlayerVolumeSlider *)button {
    if (self.actionHandler) {
        if (self.deliversActionsImmediately) {
            self.actionHandler(self);
            [NSNotificationCenter.defaultCenter postNotificationName:LWPlayerVolumeSliderActionNotification object:self];
            return;
        }
        @weakify(self);
        dispatch_async(dispatch_get_main_queue(), ^{
            @strongify(self);
            self.actionHandler(self);
            [NSNotificationCenter.defaultCenter postNotificationName:LWPlayerVolumeSliderActionNotification object:self];
        });
    }
}

@end
