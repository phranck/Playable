//
//  Created by Frank Gregor on 21.09.26.
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWPlayerAirPlayControl.h"
#import "LWPlayerAirPlayPopoverController.h"
#import "LWAirPlayBrowser.h"
#import "LWAirPlayReceiver.h"
#import "LWAirPlaySpeakerSearch.h"

// A filled circle symbol, like the buttons beside it.
//
// One symbol for both states. The fill used to be what said the audio had gone to a speaker, and it
// is now what every button in the row carries, so the row no longer says that on its own. Which
// speaker has it is the popover's business, and a name in the row would be a second answer to keep
// in step.
static NSString *const kLWPlayerAirPlaySymbolName = @"airplay.audio.circle.fill";

/// Seconds without an answer before the popover opens with whatever is known.
static const NSTimeInterval kSearchPatience = 2.0;

/// The page in System Settings that holds the switch for Playable.
static NSString *const kLocalNetworkSettingsAddress =
    @"x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_LocalNetwork";

@interface LWPlayerAirPlayControl () <NSPopoverDelegate>
/// Runs from a click until the popover closes.
@property (nonatomic, strong) LWAirPlaySpeakerSearch *search;
/// Whether a click still waits for its popover.
@property (nonatomic, assign) BOOL awaitsPopover;
/// Gives speakers time to answer after Playable has come back to the front. `nil` otherwise.
@property (nonatomic, strong, nullable) NSTimer *returnTimer;
// Built when it is first asked for. A popover that is never opened costs nothing.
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

- (void)dealloc {
    [_returnTimer invalidate];
}

- (void)viewWillMoveToWindow:(NSWindow *)newWindow {
    [super viewWillMoveToWindow:newWindow];

    // Without a window the popover has nothing to point at.
    if (!newWindow && self.awaitsPopover) {
        [self endWait];
        [self.search stop];
    }
}

// MARK: - Custom Accessors

- (LWAirPlaySpeakerSearch *)search {
    if (!_search) {
        @weakify(self);
        _search = [[LWAirPlaySpeakerSearch alloc] initWithPatience:kSearchPatience browserFactory:^{
            @strongify(self);
            return [self makeBrowser];
        }];
        _search.changeHandler = ^{
            @strongify(self);
            [self searchChanged];
        };
    }
    return _search;
}

/// Creates the browser of each search. Tests return one that stays off the network.
- (LWAirPlayBrowser *)makeBrowser { return LWAirPlayBrowser.new; }

/// Whether Playable is in front, rather than another app or a system dialog.
- (BOOL)isApplicationActive { return NSApp.isActive; }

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

    [self beginWait];
    [self.search start];
}

/// Remembers the click until there is something to show. A second click changes nothing.
- (void)beginWait {
    if (self.awaitsPopover) return;
    self.awaitsPopover = YES;
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(applicationDidBecomeActive:)
                                               name:NSApplicationDidBecomeActiveNotification object:nil];
}

- (void)endWait {
    self.awaitsPopover = NO;
    [self.returnTimer invalidate];
    self.returnTimer = nil;
    [NSNotificationCenter.defaultCenter removeObserver:self name:NSApplicationDidBecomeActiveNotification object:nil];
}

/**
 Playable is back in front, possibly because the question about the local network has been answered.

 The silence so far says nothing then, because nothing could answer. So it starts again.
 */
- (void)applicationDidBecomeActive:(NSNotification *)notification {
    let state = self.search.state;
    if (state == LWAirPlaySearchRunning || state == LWAirPlaySearchEmpty) {
        [self.returnTimer invalidate];
        @weakify(self);
        self.returnTimer = [NSTimer scheduledTimerWithTimeInterval:kSearchPatience repeats:NO block:^(NSTimer *timer) {
            @strongify(self);
            self.returnTimer = nil;
            [self openPopoverIfAnswered];
        }];
        return;
    }
    [self openPopoverIfAnswered];
}

/// Passes every result on to an open popover and opens a waiting one.
- (void)searchChanged {
    // A stopped search reports an empty list. The closing popover keeps what it shows.
    if (self.search.state == LWAirPlaySearchIdle) return;

    if (self.awaitsPopover) [self openPopoverIfAnswered];
    else [self updatePopover];
}

/// Opens the popover once the search has an answer and nothing is in front of Playable.
- (void)openPopoverIfAnswered {
    let state = self.search.state;
    if (!self.awaitsPopover || state == LWAirPlaySearchIdle || state == LWAirPlaySearchRunning) return;
    if (state == LWAirPlaySearchEmpty && self.returnTimer) return;
    if (!self.isApplicationActive) return;

    [self endWait];
    [self preparePopover];
    [self updatePopover];
    [self presentPopover];
}

- (void)updatePopover {
    self.popoverController.productNames = self.search.productNames;
    self.popoverController.accessDenied = self.search.state == LWAirPlaySearchDenied;
    [self.popoverController adoptReceivers:self.search.receivers];
}

- (void)preparePopover {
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
        _popoverController.settingsHandler = ^{
            @strongify(self);
            // The next click searches again and finds out whether access is allowed now.
            [self.popover close];
            [self openURL:[NSURL URLWithString:kLocalNetworkSettingsAddress]];
        };

        _popover = NSPopover.new;
        _popover.contentViewController = _popoverController;
        _popover.animates = YES;
        // Transient, so it closes the way a popover closes: by clicking elsewhere or pressing escape.
        _popover.behavior = NSPopoverBehaviorTransient;
        _popover.delegate = self;
    }
}

- (void)presentPopover {
    // Above the button. AppKit's coordinate system is not flipped, so the maximum-y edge is the top
    // one, and NSPopover moves itself to another edge when there is not enough room on this one.
    [self.popover showRelativeToRect:self.bounds ofView:self preferredEdge:NSMaxYEdge];
}

/// Opens a page outside Playable. Tests only record it.
- (void)openURL:(NSURL *)url {
    [NSWorkspace.sharedWorkspace openURL:url];
}

// MARK: - NSPopoverDelegate

/// A search that nobody is looking at costs a socket and a thread for nothing.
- (void)popoverWillClose:(NSNotification *)notification {
    [self.search stop];
}

// MARK: - Drawing

- (void)drawRect:(NSRect)dirtyRect {
    [self drawSymbolNamed:kLWPlayerAirPlaySymbolName description:NSLocalizedString(@"AirPlay", @"Player button")];
}

@end
