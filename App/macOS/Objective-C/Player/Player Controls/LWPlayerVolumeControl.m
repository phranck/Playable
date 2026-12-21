//
//  Created by Frank Gregor on 04/04/2017.
//  Copyright © 2017 LAYERED. All rights reserved.
//

#import "LWPlayerVolumeControl.h"
#import "LWPlayerVolumePopoverController.h"

// The button, and only the button. It does not say how loud anything is: the popover it opens does
// that, with a knob and a number, and a third answer in the row would be one more thing to keep in
// step for no gain. A filled circle symbol, like the stop and play buttons beside it.
static NSString *const kLWPlayerVolumeSymbolName = @"speaker.wave.2.circle.fill";

@interface LWPlayerVolumeControl ()
// Built when it is first asked for. A popover that is never opened costs nothing.
@property (nonatomic, strong) NSPopover *popover;
@property (nonatomic, strong) LWPlayerVolumePopoverController *popoverController;
@end

@implementation LWPlayerVolumeControl

+ (instancetype)buttonWithSize:(NSSize)buttonSize actionHandler:(LWButtonAction)actionHandler {
    let button = (LWPlayerVolumeControl *)[super buttonWithSize:buttonSize actionHandler:nil];
    button.style = LWBaseButtonStyleRound;

    // The click always does the same thing, so the button brings its own action rather than taking
    // one. Weakly held, because the button owns the block that would otherwise own it back.
    @weakify(button);
    button.actionHandler = ^(__kindof LWBaseButton *sender) {
        @strongify(button);
        [button togglePopover];
    };

    return button;
}

// MARK: - Custom Accessors

- (void)setVolume:(float)volume {
    [self setVolume:volume animated:NO];
}

- (void)setVolume:(float)volume animated:(BOOL)animated {
    _volume = MIN(MAX(volume, 0.0f), 1.0f);

    // Nothing in the row shows the level, so an animation is only worth running whilst the popover is
    // open and there is a knob to move.
    if (animated && self.popover.isShown) {
        [self.popoverController setVolume:_volume animated:YES];
        return;
    }

    self.popoverController.volume = _volume;
}

// MARK: - Popover

- (void)togglePopover {
    if (self.popover.isShown) {
        [self.popover close];
        return;
    }

    [self showPopover];
}

- (void)showPopover {
    if (!self.popover) {
        _popoverController = LWPlayerVolumePopoverController.new;

        @weakify(self);
        _popoverController.volumeChangeHandler = ^(float volume) {
            @strongify(self);
            self->_volume = volume;

            if (self.volumeChangeHandler) {
                self.volumeChangeHandler(volume);
            }
        };

        _popover = NSPopover.new;
        _popover.contentViewController = _popoverController;
        // Transient, so it closes the way a popover closes: by clicking elsewhere or pressing escape.
        _popover.behavior = NSPopoverBehaviorTransient;
    }

    self.popoverController.volume = self.volume;

    // Above the button. AppKit's coordinate system is not flipped, so the maximum-y edge is the top
    // one, and NSPopover moves itself to another edge when there is not enough room on this one.
    [self.popover showRelativeToRect:self.bounds ofView:self preferredEdge:NSMaxYEdge];
}

// MARK: - Drawing

- (void)drawRect:(NSRect)dirtyRect {
    [self drawSymbolNamed:kLWPlayerVolumeSymbolName description:NSLocalizedString(@"Volume", @"Player button")];
}

@end
