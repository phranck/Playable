//
//  Created by Frank Gregor on 18/09/2026.
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWStatusItemController.h"
#import "LWStatusMenuPanel.h"
#import "LWStatusMenuViewController.h"
#import "LWChannel.h"
#import "LWSpectrumView.h"

#import "NSApplication+Tools.h"
#import "NSUserDefaults+Playable.h"

// The symbol Playable is known by in the menu bar.
static NSString *const kStatusItemSymbolName = @"waveform.path";

// How large it is drawn. The bar stands 22 points tall on every Mac, and a symbol of this size keeps
// the room around it that the system's own items keep.
static const CGFloat kStatusItemSymbolPointSize = 16.0;

/**
 The analyser drawn in place of the symbol whilst something is playing.

 Five bars of the sixteen that are measured, taken together so nothing between them is lost. They stand
 as tall as the symbol they replace, which is what keeps the item the same size whether a podcast is
 playing or not.
 */
static const NSUInteger kStatusItemBandCount = 5;
static const CGFloat kStatusItemBarWidth = 2.5;
static const CGFloat kStatusItemBarHeight = 16.0;

// As wide as the symbol it stands in for, measured off `waveform.path` at the size the item draws it:
// 23 points. The item then keeps its width whether a podcast is playing or not, so nothing beside it in
// the menu bar shifts when one starts.
static const CGFloat kStatusItemWidth = 23.0;

// What a silent band still shows, so the row stays a row between two beats.
static const CGFloat kStatusItemRestingHeight = 2.0;

// What stands between the mark and the number beside it. A hair space, because the gap a plain one
// leaves is already too much for something as small as a menu bar item.
static NSString *const kStatusItemTitleGap = @"\u200A";

// How far the number is dropped from where the button would put it. A status item lines its title up
// with the middle of the box the text sits in, and that box holds room for descenders a figure never
// uses, which leaves the number riding above the text in the items beside it.
static const CGFloat kStatusItemTitleBaselineOffset = -1.5;

// How often the item is drawn again. The readings arrive with every buffer the audio engine hands over,
// which is far more often than the eye follows, and the menu bar is the one place in the app that draws
// whether anybody is looking at it or not.
static const NSTimeInterval kStatusItemDrawInterval = 1.0 / 15.0;


@interface LWStatusItemController ()
@property (nonatomic, strong) NSStatusItem *statusItem;
@property (nonatomic, strong) LWStatusMenuPanel *panel;
@property (nonatomic, strong) LWStatusMenuViewController *menuViewController;
@property (nullable, nonatomic, strong) id spectrumWatcherToken;
@property (nonatomic, assign) NSTimeInterval lastSpectrumDraw;
@end

@implementation LWStatusItemController

- (instancetype)init {
    self = [super init];
    if (!self) return nil;

    [self setupStatusItem];
    [self setupPanel];
    [self setupNotifications];

    // The list may already be in hand, where the window was built first, and this costs nothing where
    // it is: the manager shares one request between everybody who asks at the same moment.
    [self refreshChannels];

    return self;
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];

    if (self.spectrumWatcherToken) {
        [LWPlayer.sharedInstance removeSpectrumWatcher:self.spectrumWatcherToken];
    }
}

// MARK: - API

- (void)removeFromMenuBar {
    [self.panel dismiss];
    [NSStatusBar.systemStatusBar removeStatusItem:self.statusItem];
    self.statusItem = nil;
}

// MARK: - Setup

- (void)setupStatusItem {
    self.statusItem = [NSStatusBar.systemStatusBar statusItemWithLength:NSVariableStatusItemLength];

    let button = self.statusItem.button;
    button.image = [self menuBarSymbol];
    button.imagePosition = NSImageLeading;
    button.target = self;
    button.action = @selector(toggleThePanel:);

    [self updateLiveCount];
}

- (void)setupPanel {
    let menuViewController = LWStatusMenuViewController.new;

    @weakify(self);
    menuViewController.dismissHandler = ^{
        @strongify(self);
        [self.panel dismiss];
    };
    self.menuViewController = menuViewController;

    self.panel = [LWStatusMenuPanel panelWithContentViewController:menuViewController];
}

// A state change is the only thing that alters which podcasts are on air, and the manager reports it
// without having fetched the new list, so the list is asked for here rather than read.
- (void)setupNotifications {
    let notificationCenter = NSNotificationCenter.defaultCenter;
    [notificationCenter addObserver:self selector:@selector(refreshChannels) name:LWPushNotificationChannelStateUpdated object:nil];
    [notificationCenter addObserver:self selector:@selector(refreshChannels) name:LWUserSessionRecoveredNotification object:nil];

    // Several registrations can turn out to be one podcast, which changes the figure and the panel's rows.
    [notificationCenter addObserver:self selector:@selector(showChannels) name:LWCatalogDidRegroupNotification object:nil];

    // What the item shows follows what the player is doing, and the setting that governs the analyser
    // governs this one too: somebody who has switched the bars off in the player has not asked for them
    // in the menu bar either.
    for (NSString *theName in @[ LWPlayerDidStartPlayingNotification,
                                 LWPlayerDidResumePlayingNotification,
                                 LWPlayerDidPausePlayingNotification,
                                 LWPlayerDidStopPlayingNotification,
                                 // The only one that also tells of an episode.
                                 LWPlaybackDidChangeNotification,
                                 LWDidChangeSpectrumSettingNotification ]) {
        [notificationCenter addObserver:self selector:@selector(updateSpectrumWatching) name:theName object:nil];
    }

    [self updateSpectrumWatching];
}

// A template image, so the menu bar draws the symbol in whatever colour it is using at the time. That
// is the one thing a colour baked into the picture cannot follow, and the bar inverts under a dark
// wallpaper as readily as it does under a light one.
- (NSImage *)menuBarSymbol {
    let symbol = [NSImage imageWithSystemSymbolName:kStatusItemSymbolName
                         accessibilityDescription:NSApplication.applicationName];
    if (!symbol) {
        LWLogError(@"no SF Symbol named '%@' on this system", kStatusItemSymbolName);
        return nil;
    }

    let configuration = [NSImageSymbolConfiguration configurationWithPointSize:kStatusItemSymbolPointSize
                                                                        weight:NSFontWeightRegular];
    let drawn = [symbol imageWithSymbolConfiguration:configuration] ?: symbol;
    drawn.template = YES;

    return drawn;
}

// MARK: - The analyser in the menu bar

// Watched whilst there is something to watch, and let go of otherwise, because this is the one watcher
// that is there whether anybody is looking or not: with it in place the sound is measured for as long as
// it plays.
- (void)updateSpectrumWatching {
    let player = LWPlayer.sharedInstance;
    let sounding = (player.status == LWPlayerStatusPlaying || player.status == LWPlayerStatusWaiting);
    let wanted = (sounding && NSUserDefaults.standardUserDefaults.showsSpectrumAnalyzer);

    if (!wanted) {
        if (self.spectrumWatcherToken) {
            [player removeSpectrumWatcher:self.spectrumWatcherToken];
            self.spectrumWatcherToken = nil;
        }

        self.statusItem.button.image = [self menuBarSymbol];
        return;
    }

    if (self.spectrumWatcherToken) {
        return;
    }

    @weakify(self);
    self.spectrumWatcherToken = [player addSpectrumWatcher:^(NSArray<NSNumber *> *bands) {
        @strongify(self);
        [self drawBandsIntoTheMenuBar:bands];
    }];
}

- (void)drawBandsIntoTheMenuBar:(NSArray<NSNumber *> *)bands {
    let now = NSDate.timeIntervalSinceReferenceDate;
    if (now - self.lastSpectrumDraw < kStatusItemDrawInterval) {
        return;
    }
    self.lastSpectrumDraw = now;

    self.statusItem.button.image = [self menuBarImageForBands:[LWSpectrumView bands:bands groupedInto:kStatusItemBandCount]];
}

// A template image, like the symbol it stands in for, so the menu bar draws the bars in whatever colour
// it is using at the time.
- (NSImage *)menuBarImageForBands:(NSArray<NSNumber *> *)bands {
    let width = kStatusItemWidth;
    let radius = kStatusItemBarWidth / 2;

    // What is left over once the five bars have their width, shared out between them.
    let spacing = (width - (kStatusItemBandCount * kStatusItemBarWidth)) / (kStatusItemBandCount - 1);

    // Each bar grows from the middle of the pill in both directions rather than up from its floor. A
    // menu bar item is centred in a bar 22 points tall, so bars standing on the floor of their image
    // leave a row of dots sitting low in it whenever the sound is quiet, which is most of the time
    // between beats.
    let image = [NSImage imageWithSize:NSMakeSize(width, kStatusItemBarHeight) flipped:NO drawingHandler:^BOOL(NSRect rect) {
        [NSColor.blackColor setFill];

        let middle = NSMidY(rect);

        for (NSUInteger index = 0; index < kStatusItemBandCount; index++) {
            let level = (index < bands.count ? MIN(MAX(bands[index].doubleValue, 0.0), 1.0) : 0.0);
            let barHeight = MAX(level * kStatusItemBarHeight, kStatusItemRestingHeight);
            let left = index * (kStatusItemBarWidth + spacing);

            let bar = NSMakeRect(left, middle - (barHeight / 2), kStatusItemBarWidth, barHeight);
            [[NSBezierPath bezierPathWithRoundedRect:bar xRadius:radius yRadius:MIN(radius, barHeight / 2)] fill];
        }

        return YES;
    }];

    image.template = YES;
    image.accessibilityDescription = NSApplication.applicationName;

    return image;
}

// MARK: - Actions

- (void)toggleThePanel:(id)sender {
    if (self.panel.isVisible) {
        [self.panel dismiss];
        return;
    }

    // Built from the list as it stands the moment it is opened, so the panel never shows what was live
    // when it was last looked at.
    [self.menuViewController reload];
    [self.panel showBelowStatusItemButton:self.statusItem.button];
}

// MARK: - Notifications

- (void)refreshChannels {
    @weakify(self);
    [LWChannelManager.sharedManager updateWithCompletion:^{
        // The manager answers on the queue it parsed on, and everything below draws.
        dispatch_async(dispatch_get_main_queue(), ^{
            @strongify(self);
            [self showChannels];
        });
    }];
}

/// Shows the list as the manager holds it, on the main thread and without asking for a new one.
- (void)showChannels {
    [self updateLiveCount];

    // Only whilst somebody is looking. A panel that is shut is built afresh when it is opened.
    // Shown again rather than only rebuilt, because a list of a different length is a panel of a
    // different height and it hangs from the menu bar by its top edge.
    if (self.panel.isVisible) {
        [self.menuViewController reload];
        [self.panel showBelowStatusItemButton:self.statusItem.button];
    }
}

// The figure stands beside the mark whilst anybody is on air, and nothing stands there otherwise, so
// the item is as quiet as the rest of the bar when there is nothing to say.
//
// Set in the menu bar's own size and a little heavier than what it is set in, because a figure of one
// character beside a symbol reads as part of it otherwise.
- (void)updateLiveCount {
    let liveCount = LWChannelManager.sharedManager.liveChannels.count;
    if (liveCount == 0) {
        self.statusItem.button.attributedTitle = [[NSAttributedString alloc] initWithString:@""];
        return;
    }

    let font = [NSFont systemFontOfSize:[NSFont menuBarFontOfSize:0.0].pointSize weight:NSFontWeightSemibold];
    let title = [NSString stringWithFormat:@"%@%lu", kStatusItemTitleGap, (unsigned long)liveCount];

    self.statusItem.button.attributedTitle = [[NSAttributedString alloc] initWithString:title
                                                                             attributes:@{
        NSFontAttributeName: font,
        NSBaselineOffsetAttributeName: @(kStatusItemTitleBaselineOffset)
    }];
}

@end
