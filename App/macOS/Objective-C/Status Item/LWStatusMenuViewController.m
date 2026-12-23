//
//  Created by Frank Gregor on 18/09/2026.
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWStatusMenuViewController.h"
#import "LWStatusMenuCard.h"
#import "LWStatusMenuPlayerRow.h"
#import "LWStatusMenuRow.h"
#import "LWPlayerTint.h"

#import "LWApplicationDelegate.h"
#import "LWChannel.h"
#import "LWContentUnavailableView.h"

#import "NSApplication+Tools.h"
#import "NSFont+Playable.h"
#import "NSTextField+Tools.h"

// How many podcasts the panel lists before it sends the rest to the window. A panel taller than the
// screen is not a panel, and at this many the window is the better place to look anyway.
static const NSUInteger kMaximumChannelRows = 8;

// How firmly the colour of what is playing is laid over the card's material. Lighter than the player
// bar in the window takes it, because a card in the menu bar is small and a colour at that strength
// turns it into a block.
static const CGFloat kPlayerCardWashOpacity = 0.45;

// What stands in the card whilst nobody is on air.
static NSString *const kNothingLiveSymbolName = @"waveform.slash";

// The symbols along the foot, one per card.
static NSString *const kWindowSymbolName = @"macwindow";
static NSString *const kSettingsSymbolName = @"gearshape";
static NSString *const kQuitSymbolName = @"power";


@interface LWStatusMenuViewController ()
@property (nonatomic, strong) NSStackView *rootStack;
@property (nonatomic, strong) NSMutableArray<LWStatusMenuChannelRow *> *channelRows;

/// The card owns its row. Reloading must also release the old spectrum subscription.
@property (nonatomic, weak, nullable) LWStatusMenuPlayerRow *playerRow;
/// An open panel can rebuild its row without another appearance callback.
@property (nonatomic) BOOL panelVisible;
@end

@implementation LWStatusMenuViewController

- (instancetype)init {
    self = [super initWithNibName:nil bundle:nil];
    if (!self) return nil;

    _channelRows = NSMutableArray.new;

    return self;
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
}

// MARK: - NSViewController

// The panel itself carries nothing: no background, no material, no rounding. Every one of those belongs
// to the cards, which is what makes them read as floating over whatever is behind the panel.
- (void)loadView {
    let view = NSView.new;
    view.translatesAutoresizingMaskIntoConstraints = NO;

    let rootStack = NSStackView.new;
    rootStack.translatesAutoresizingMaskIntoConstraints = NO;
    rootStack.orientation = NSUserInterfaceLayoutOrientationVertical;
    rootStack.alignment = NSLayoutAttributeLeading;
    rootStack.spacing = kLWStatusMenuSpacing;
    self.rootStack = rootStack;
    [view addSubview:rootStack];

    [NSLayoutConstraint activateConstraints:@[
        [view.widthAnchor constraintEqualToConstant:kLWStatusMenuWidth],

        // The panel keeps more room to its own edge than the cards keep to each other, because glass
        // samples past its own edge and the window is where that sampling stops.
        [rootStack.topAnchor constraintEqualToAnchor:view.topAnchor constant:kLWStatusMenuPanelInset],
        [rootStack.bottomAnchor constraintEqualToAnchor:view.bottomAnchor constant:-kLWStatusMenuPanelInset],
        [rootStack.leadingAnchor constraintEqualToAnchor:view.leadingAnchor constant:kLWStatusMenuPanelInset],
        [rootStack.trailingAnchor constraintEqualToAnchor:view.trailingAnchor constant:-kLWStatusMenuPanelInset],
    ]];

    self.view = view;
}

- (void)viewDidLoad {
    [super viewDidLoad];

    [self setupNotifications];
    [self reload];
}

/// AppKit orders the same panel in and out without releasing its content.
- (void)viewDidAppear {
    [super viewDidAppear];
    self.panelVisible = YES;
    self.playerRow.panelVisible = YES;
}

/// Release demand before the panel disappears, including when another window takes focus.
- (void)viewWillDisappear {
    self.panelVisible = NO;
    self.playerRow.panelVisible = NO;
    [super viewWillDisappear];
}

// MARK: - Setup

// The player is shared, so what the window starts shows here and the other way round. Every one of
// these changes which row carries the mark, and none of them changes which podcasts are on air.
- (void)setupNotifications {
    let notificationCenter = NSNotificationCenter.defaultCenter;
    for (NSString *theName in @[ LWPlayerDidStartPlayingNotification,
                                 LWPlayerDidChangedChannelNotification,
                                 LWPlayerDidPausePlayingNotification,
                                 LWPlayerDidResumePlayingNotification,
                                 LWPlayerDidStopPlayingNotification ]) {
        [notificationCenter addObserver:self selector:@selector(handlePlayerChanged) name:theName object:nil];
    }

    // A colour taken from a different cover, or a setting changed, is a panel drawn in a different
    // colour throughout, so it is built again rather than repainted in pieces.
    [notificationCenter addObserver:self selector:@selector(reload) name:LWDidChangePlayerTintNotification object:nil];
}

// MARK: - API

- (void)reload {
    [self.channelRows removeAllObjects];
    self.playerRow.panelVisible = NO;
    self.playerRow = nil;

    // Over a copy, because taking a view out of its superview is what takes it out of the stack's own
    // list, and that is the list being walked.
    for (NSView *theView in [self.rootStack.arrangedSubviews copy]) {
        [theView removeFromSuperview];
    }

    [self addPlayerCard];
    [self addLiveCard];
    [self addActionCards];
    [self updatePlayingMarks];

    [self.view layoutSubtreeIfNeeded];
}

// MARK: - Building the panel

// A card of its own for what is playing, above the list of who is on air, because somebody opening the
// panel whilst something plays came to reach that rather than to look for another.
- (void)addPlayerCard {
    if (![self isSomethingPlaying]) {
        return;
    }

    let card = LWStatusMenuCard.card;
    card.contentInsets = NSEdgeInsetsMake(kLWStatusMenuListCardPadding, kLWStatusMenuListCardPadding,
                                          kLWStatusMenuListCardPadding, kLWStatusMenuListCardPadding);

    // The colour of what is playing, over the card's own material, which is what the player bar in the
    // window does with the same colour.
    card.washColor = [LWPlayerTint.sharedTint.color colorWithAlphaComponent:kPlayerCardWashOpacity];

    /// Rebuilds while hidden must not subscribe until the panel appears again.
    let row = [LWStatusMenuPlayerRow rowForChannel:LWPlayer.sharedInstance.currentPodcast];
    [card addContentView:row height:kLWStatusMenuPlayerRowHeight];
    self.playerRow = row;
    row.panelVisible = self.panelVisible;
    [self addCard:card];
}

// Whether the mini player belongs in the panel at all. A player that has ended or never started has
// nothing to show and no cover to show it with.
- (BOOL)isSomethingPlaying {
    let player = LWPlayer.sharedInstance;
    if (!player.currentChannel) {
        return NO;
    }

    return (player.status == LWPlayerStatusPlaying
            || player.status == LWPlayerStatusWaiting
            || player.status == LWPlayerStatusPaused);
}

- (void)addLiveCard {
    let card = LWStatusMenuCard.card;
    card.contentInsets = NSEdgeInsetsMake(kLWStatusMenuListCardPadding, kLWStatusMenuListCardPadding,
                                          kLWStatusMenuListCardPadding, kLWStatusMenuListCardPadding);

    // Named rather than deduced, because an empty list stands in for a list that is not there yet and
    // the two together come out as an array of anything.
    NSArray<LWChannel *> *liveChannels = LWChannelManager.sharedManager.liveChannels ?: @[];

    if (liveChannels.count == 0) {
        let nothingLive = [LWContentUnavailableView compactViewWithSymbolNamed:kNothingLiveSymbolName
                                                                          title:NSLocalizedString(@"Nobody is live right now", @"Status menu, empty list")
                                                                        message:NSLocalizedString(@"A podcast going on air shows up here.", @"Status menu, empty list explanation")];
        [card addContentView:nothingLive height:0.0];
        [self addCard:card];

        return;
    }

    // The wording the grid's own section header uses, so the panel and the window say the same thing
    // about the same list.
    let format = (liveChannels.count == 1
                  ? NSLocalizedString(@"%@ live stream", @"Grid Section Header, singular")
                  : NSLocalizedString(@"%@ live streams", @"Grid Section Header, plural"));
    [card addContentView:[self secondaryLabelWithString:[NSString stringWithFormat:format, @(liveChannels.count)]]
                  height:0.0];

    let shown = MIN(liveChannels.count, kMaximumChannelRows);

    @weakify(self);
    for (NSUInteger index = 0; index < shown; index++) {
        let theChannel = liveChannels[index];

        let row = [LWStatusMenuChannelRow rowForChannel:theChannel];
        row.actionHandler = ^{
            @strongify(self);
            [LWPlayer.sharedInstance setupPlayerWithChannel:theChannel];
            [self closeThePanel];
        };

        [self.channelRows addObject:row];
        [card addContentView:row height:kLWStatusMenuChannelRowHeight];
    }

    if (liveChannels.count > kMaximumChannelRows) {
        let overflowRow = [LWStatusMenuActionRow rowWithTitle:NSLocalizedString(@"Show them all in the window", @"Status menu, more live podcasts than the panel lists")];
        overflowRow.actionHandler = ^{
            @strongify(self);
            [self openTheWindow];
        };
        [card addContentView:overflowRow height:kLWStatusMenuActionRowHeight];
    }

    [self addCard:card];
}

// What the panel can do, along its foot, each one a card of its own. Side by side and equally wide, so
// adding a fourth later changes nothing but the number.
- (void)addActionCards {
    @weakify(self);

    let windowCard = [LWStatusMenuActionCard cardWithSymbolNamed:kWindowSymbolName
                                                            title:NSLocalizedString(@"Window", @"Status menu action")];
    windowCard.actionHandler = ^{
        @strongify(self);
        [self openTheWindow];
    };

    let settingsCard = [LWStatusMenuActionCard cardWithSymbolNamed:kSettingsSymbolName
                                                              title:NSLocalizedString(@"Settings", @"Status menu action")];
    settingsCard.actionHandler = ^{
        @strongify(self);
        [NSApp activateIgnoringOtherApps:YES];
        [(LWApplicationDelegate *)NSApp.delegate populatePreferencesWindow:self];
        [self closeThePanel];
    };

    let quitCard = [LWStatusMenuActionCard cardWithSymbolNamed:kQuitSymbolName
                                                          title:NSLocalizedString(@"Quit", @"Status menu action")];
    quitCard.actionHandler = ^{
        @strongify(self);
        [self closeThePanel];
        [NSApp terminate:self];
    };

    let actions = [NSStackView stackViewWithViews:@[ windowCard, settingsCard, quitCard ]];
    actions.translatesAutoresizingMaskIntoConstraints = NO;
    actions.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    actions.distribution = NSStackViewDistributionFillEqually;
    actions.spacing = kLWStatusMenuSpacing;

    [self.rootStack addArrangedSubview:actions];
    [actions.widthAnchor constraintEqualToAnchor:self.rootStack.widthAnchor].active = YES;
}

- (void)addCard:(LWStatusMenuCard *)card {
    [self.rootStack addArrangedSubview:card];
    [card.widthAnchor constraintEqualToAnchor:self.rootStack.widthAnchor].active = YES;
}

- (NSTextField *)secondaryLabelWithString:(NSString *)string {
    let label = LWPlainLabel.playableLabel;
    label.font = [NSFont fontWithName:NSFont.playableRegularFontName size:LWStatusMenuSecondaryFontSize()];
    label.textColor = NSColor.secondaryLabelColor;
    label.stringValue = string;

    return label;
}

// MARK: - Actions

- (void)openTheWindow {
    [NSApp activateIgnoringOtherApps:YES];
    [(LWApplicationDelegate *)NSApp.delegate populateMainWindow];
    [self closeThePanel];
}

- (void)closeThePanel {
    if (self.dismissHandler) {
        self.dismissHandler();
    }
}

// MARK: - Notifications

- (void)handlePlayerChanged {
    // A panel that is shut is built afresh when it is opened, and one that stands open is rebuilt only
    // where the mini player has come or gone. Anything else would take a row out from under the pointer
    // to change the colour of a name.
    if ([self isSomethingPlaying] != (self.playerRow != nil)) {
        [self reload];
        return;
    }

    [self updatePlayingMarks];
}

- (void)updatePlayingMarks {
    let player = LWPlayer.sharedInstance;
    let isSounding = (player.status == LWPlayerStatusPlaying || player.status == LWPlayerStatusWaiting);

    for (LWStatusMenuChannelRow *theRow in self.channelRows) {
        theRow.playing = (isSounding && [theRow.channel memberWithId:player.currentChannel.channelId] != nil);
    }
}

@end
