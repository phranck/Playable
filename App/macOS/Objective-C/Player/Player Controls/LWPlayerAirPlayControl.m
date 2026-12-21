//
//  Created by Frank Gregor on 21.09.26.
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWPlayerAirPlayControl.h"
#import "LWPlayerAirPlayPopoverController.h"
#import "LWAirPlayReceiver.h"

// A filled circle symbol, like the buttons beside it.
//
// One symbol for both states. The fill used to be what said the audio had gone to a speaker, and it
// is now what every button in the row carries, so the row no longer says that on its own. Which
// speaker has it is the popover's business, and a name in the row would be a second answer to keep
// in step.
static NSString *const kLWPlayerAirPlaySymbolName = @"airplay.audio.circle.fill";

@interface LWPlayerAirPlayControl ()
// Built when it is first asked for. A popover that is never opened costs nothing, and this one costs
// a browse of the network whilst it is open.
@property (nonatomic, strong) NSPopover *popover;
@property (nonatomic, strong) LWPlayerAirPlayPopoverController *popoverController;
@end

@implementation LWPlayerAirPlayControl

+ (instancetype)buttonWithSize:(NSSize)buttonSize actionHandler:(LWButtonAction)actionHandler {
    let button = (LWPlayerAirPlayControl *)[super buttonWithSize:buttonSize actionHandler:nil];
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

- (void)setChosenReceivers:(NSArray<LWAirPlayReceiver *> *)chosenReceivers {
    _chosenReceivers = [chosenReceivers copy];

    self.popoverController.chosenReceivers = chosenReceivers;
    self.needsDisplay = YES;
}

- (void)setSpeakerVolumes:(NSDictionary<NSString *, NSNumber *> *)speakerVolumes {
    _speakerVolumes = [speakerVolumes copy];
    self.popoverController.speakerVolumes = _speakerVolumes;
}

- (void)setGroupVolume:(NSNumber *)groupVolume {
    _groupVolume = groupVolume;
    self.popoverController.groupVolume = groupVolume;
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
        _popoverController = LWPlayerAirPlayPopoverController.new;
        // Set the initial selection once. Reopening an existing popover while a network change is
        // pending must not reset its pending flag and allow another membership request to overlap.
        _popoverController.chosenReceivers = self.chosenReceivers ?: @[];
        _popoverController.speakerVolumes = self.speakerVolumes ?: @{};
        _popoverController.groupVolume = self.groupVolume;

        @weakify(self);
        _popoverController.receiversChangeHandler = ^(NSArray<LWAirPlayReceiver *> *receivers) {
            @strongify(self);

            if (self.receiversChangeHandler) {
                self.receiversChangeHandler(receivers);
            }
        };
        _popoverController.volumeChangeHandler = ^(NSString *identifier, float volume, void (^completion)(NSError *)) {
            @strongify(self);
            if (self.volumeChangeHandler) self.volumeChangeHandler(identifier, volume, completion);
            else completion(nil);
        };

        _popover = NSPopover.new;
        _popover.contentViewController = _popoverController;
        _popover.animates = YES;
        // Transient, so it closes the way a popover closes: by clicking elsewhere or pressing escape.
        _popover.behavior = NSPopoverBehaviorTransient;
    }

    // Above the button. AppKit's coordinate system is not flipped, so the maximum-y edge is the top
    // one, and NSPopover moves itself to another edge when there is not enough room on this one.
    [self.popover showRelativeToRect:self.bounds ofView:self preferredEdge:NSMaxYEdge];
}

// MARK: - Drawing

- (void)drawRect:(NSRect)dirtyRect {
    [self drawSymbolNamed:kLWPlayerAirPlaySymbolName description:NSLocalizedString(@"AirPlay", @"Player button")];
}

@end
