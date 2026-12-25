//
//  LWScreenshotSession.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWScreenshotSession.h"

#if DEBUG
#import <AppKit/AppKit.h>
#import "LWChannel.h"
#import "LWChannelManager.h"
#import "LWPlayer.h"
#import "LWShelfInterface.h"
#import "LWShelfWindow.h"
#import "LWStatusItemController.h"
#import "Macros.h"
#import "NSUserDefaults+Playable.h"

/// The podcast of the open book, so every run shows the same one.
static NSString *const kBookName = @"Der Weisheit";

@interface LWStatusItemController (ScreenshotSession)
- (void)toggleThePanel:(id)sender;
@end

// The app is sandboxed and cannot write where the script reads, so both talk over standard output and a signal.
static volatile sig_atomic_t _pictureWasTaken = 0;

static void LWListenForTheShutter(void) {
    signal(SIGUSR1, SIG_IGN);
    let source = dispatch_source_create(DISPATCH_SOURCE_TYPE_SIGNAL, SIGUSR1, 0, dispatch_get_main_queue());
    dispatch_source_set_event_handler(source, ^{ _pictureWasTaken = 1; });
    dispatch_resume(source);
}

/// Goes on drawing until a condition holds or the time is over.
static void LWSpinUntil(NSTimeInterval seconds, BOOL (^isDone)(void)) {
    let deadline = [NSDate dateWithTimeIntervalSinceNow:seconds];
    while (!isDone() && deadline.timeIntervalSinceNow > 0) {
        [NSRunLoop.currentRunLoop runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];
    }
}

static void LWSpin(NSTimeInterval seconds) { LWSpinUntil(seconds, ^{ return NO; }); }

static void LWAnnounce(NSWindow *window, NSString *state) {
    _pictureWasTaken = 0;
    fprintf(stdout, "LWSHOT %s %ld\n", state.UTF8String, (long)window.windowNumber);
    fflush(stdout);
    LWSpinUntil(30, ^BOOL { return _pictureWasTaken; });
}

/// A covered window is not kept up to date, and one that is not key is drawn as one nobody uses.
static void LWShowAndAnnounce(NSWindow *window, NSString *state) {
    for (NSUInteger attempt = 0; attempt < 12 && !(NSApp.isActive && window.isKeyWindow); attempt++) {
        [NSApp activateIgnoringOtherApps:YES];
        [window makeKeyAndOrderFront:nil];
        LWSpin(0.3);
    }
    LWSpin(1.5);
    LWAnnounce(window, state);
}

@implementation LWScreenshotSession

+ (void)runWithShelf:(LWShelfInterface *)shelf statusItem:(LWStatusItemController *)statusItem {
    LWListenForTheShutter();
    let prefix = [NSUserDefaults.standardUserDefaults stringForKey:@"LWShotPrefix"] ?: @"shot";
    NSString *(^named)(NSString *) = ^(NSString *state) { return [NSString stringWithFormat:@"%@-%@", prefix, state]; };
    let catalog = LWChannelManager.sharedManager;
    let player = LWPlayer.sharedInstance;
    let window = shelf.window;

    [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];
    window.level = NSFloatingWindowLevel;
    [window setContentSize:NSMakeSize(1480, 900)];
    [window center];
    [shelf show:nil];

    __block BOOL isLoaded = NO;
    [catalog updateWithCompletion:^{ isLoaded = YES; }];
    LWSpinUntil(60, ^{ return isLoaded; });
    fprintf(stdout, "LWSHOT-INFO live %lu\n", (unsigned long)catalog.liveChannels.count);
    // The covers arrive after the list.
    LWSpin(8);
    LWShowAndAnnounce(window, named(@"shelf"));

    for (LWChannel *channel in catalog.loadedChannels) if ([channel.name isEqualToString:kBookName]) [shelf openPodcast:channel.channelId];
    LWSpin(3);
    LWShowAndAnnounce(window, named(@"book"));

    if (catalog.liveChannels.count) {
        // The bars measure the sound before the volume reaches it, so they move without a sound.
        player.volume = 0;
        [player setupPlayerWithChannel:catalog.liveChannels.firstObject];
        LWSpinUntil(40, ^BOOL { return player.status == LWPlayerStatusPlaying; });
        player.volume = 0;
        LWSpin(6);
        LWShowAndAnnounce(window, named(@"player"));
    }

    if (NSUserDefaults.standardUserDefaults.desaturatesWhenWindowIsInactive) {
        // Another window takes the focus and sits in a corner.
        let corner = NSScreen.mainScreen.visibleFrame.origin;
        let other = [[NSWindow alloc] initWithContentRect:NSMakeRect(corner.x + 4, corner.y + 4, 60, 40) styleMask:NSWindowStyleMaskTitled
                                                  backing:NSBackingStoreBuffered defer:NO];
        other.releasedWhenClosed = NO;
        [other makeKeyAndOrderFront:nil];
        LWSpin(2);
        LWAnnounce(window, named(@"greyscale"));
        [other close];
    }

    if (statusItem) {
        [statusItem toggleThePanel:nil];
        LWSpin(2.5);
        for (NSWindow *panel in NSApp.windows) {
            if (panel.isVisible && [panel.className containsString:@"StatusMenuPanel"]) LWShowAndAnnounce(panel, named(@"panel"));
        }
        [statusItem toggleThePanel:nil];
    }

    [shelf openSettings:nil];
    LWSpin(2);
    LWShowAndAnnounce(window, named(@"settings"));

    [player stop];
    exit(0);
}

@end
#endif
