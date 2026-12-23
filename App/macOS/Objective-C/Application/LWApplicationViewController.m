//
//  Created by Frank Gregor on 30/04/16.
//  Copyright © 2016 LAYERED. All rights reserved.
//

#import "LWApplicationDelegate.h"
#import "LWApplicationViewController.h"
#import "LWChannelGridViewController.h"
#import "LWChannelGridFlowLayout.h"
#import "LWPlayerViewController.h"
#import "LWUserInfoViewController.h"
#import "LWAuthViewController.h"
#import "LWLoginLogoutButton.h"

#import "LWPreferencesWindowController.h"

#import "NSAppearance+Playable.h"
#import "NSApplication+MainMenu.h"
#import "NSApplication+Tools.h"
#import "NSColor+Playable.h"
#import "NSImage+Playable.h"
#import "NSImage+Tools.h"
#import "NSString+UILabels.h"
#import "NSView+Playable.h"
#import "NSViewController+Playable.h"
#import "NSWindow+Playable.h"

#import "PFUser+Playable.h"


typedef void(^LWLoginLogoutButtonAction)(__kindof NSButton *actionButton);



// How finely the player's arrival is handed to Core Animation. At this many the step between two
// samples is under a tenth of a point, which is less than a screen can draw.
static const NSUInteger kPlayerArrivalSampleCount = 240;

static const CGFloat kChannelFilterSegmentWidth = 44.0;

// Keeps the menu clear of the round button it belongs to.
static const CGFloat kToolbarMenuGap = 6.0;

#pragma mark - LWToolbarMenuButton

/// Opens its menu below itself, on the press like every menu, and from the keyboard and VoiceOver as well.
@interface LWToolbarMenuButton : LWToolbarActionButton
@end

@implementation LWToolbarMenuButton

- (instancetype)initWithFrame:(NSRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.title = @"";
        self.bezelStyle = NSBezelStyleAccessoryBar;
        self.imagePosition = NSImageOnly;
        self.imageScaling = NSImageScaleNone;
        self.target = self;
        self.action = @selector(openMenu:);
        self.accessibilityRole = NSAccessibilityMenuButtonRole;
    }
    return self;
}

- (void)mouseDown:(NSEvent *)event {
    if (self.enabled) {
        [self openMenu:self];
    }
}

- (void)openMenu:(id)sender {
    self.highlighted = YES;
    [self.menu popUpMenuPositioningItem:nil atLocation:NSMakePoint(0, NSMaxY(self.bounds) + kToolbarMenuGap) inView:self];
    self.highlighted = NO;
}

@end

#pragma mark - LWToolbarSearchControl

static const CGFloat kToolbarSearchOpenWidth = 185.0;
static const CGFloat kSearchSymbolLeftInset = 10.0;
static const CGFloat kSearchTextGap = 8.0;

// The symbol the system's own search field clears itself with. Drawn at the field's font size it comes
// out as NSSearchField draws it, a 13 point mark in a 15 point image.
static NSString *const kSearchClearSymbolName = @"xmark.circle.fill";

// The area NSSearchField gives its clear button to be clicked in, which is larger than the mark.
static const CGFloat kSearchClearHitSize = 24.0;

// Let AppKit manage focus changes, including field editing and inactive windows. The outline
// belongs to the complete search capsule, rather than just the inset text area.
@interface LWToolbarSearchField : NSTextField
@end

@implementation LWToolbarSearchField
- (NSRect)focusRingMaskBounds {
    return [self convertRect:self.superview.bounds fromView:self.superview];
}

- (void)drawFocusRingMask {
    NSRect bounds = self.focusRingMaskBounds;
    CGFloat radius = NSHeight(bounds) / 2;
    [[NSBezierPath bezierPathWithRoundedRect:bounds xRadius:radius yRadius:radius] fill];
}
@end

@interface LWToolbarSearchControl : LWToolbarActionButton
@property (nonatomic, readonly, getter=isOpen) BOOL open;
@property (nonatomic, readonly) NSTextField *textField;

/// Stands at the right end while the open field holds text, and empties it when clicked.
@property (nonatomic, readonly) NSButton *clearButton;
@property (nonatomic, readonly) NSRect symbolRect;
- (void)beginSearchInteraction;
- (void)setOpen:(BOOL)open animated:(BOOL)animated;

/**
 Empties the field as though the text had been deleted by hand.

 The field's delegate hears of it through `-controlTextDidChange:`, exactly as it hears of a keystroke,
 and whatever held the caret keeps it.

 @param sender The clear button, or nil where the search is emptied in code.
 */
- (void)clearText:(nullable id)sender;
@end

// AppKit draws the template image. Only its position follows the expansion.
@interface LWToolbarSearchCell : NSButtonCell
@end

@implementation LWToolbarSearchCell
- (void)drawImage:(NSImage *)image withFrame:(NSRect)frame inView:(NSView *)controlView {
    [super drawImage:image withFrame:((LWToolbarSearchControl *)controlView).symbolRect inView:controlView];
}
@end

@interface LWToolbarSearchControl ()
@property (nonatomic, strong) NSLayoutConstraint *widthConstraint;
@property (nonatomic, assign) NSRect symbolInk;
@property (nonatomic, assign) NSRect clearInk;
@property (nonatomic, strong) CADisplayLink *openingLink;
@property (nonatomic, assign) CFTimeInterval openingBegan;
@property (nonatomic, assign) CGFloat openingFromWidth;
@property (nonatomic, copy) void (^openingCompletion)(void);
@end

@implementation LWToolbarSearchControl

+ (Class)cellClass {
    return LWToolbarSearchCell.class;
}

- (instancetype)init {
    self = [super initWithFrame:NSZeroRect];
    if (!self) return nil;

    self.translatesAutoresizingMaskIntoConstraints = NO;
    self.title = @"";
    self.bezelStyle = NSBezelStyleAccessoryBar;
    self.imagePosition = NSImageOnly;
    self.imageScaling = NSImageScaleNone;
    self.image = [NSImage toolbarActionSymbolNamed:@"waveform.badge.magnifyingglass"
                                 description:NSLocalizedString(@"Search podcasts", @"Search Field Placeholder")];
    self.symbolInk = self.image.inkBounds;
    self.accessibilityLabel = self.image.accessibilityDescription;
    self.target = self;
    self.action = @selector(beginSearchInteraction);

    let field = LWToolbarSearchField.new;
    field.bezeled = NO;
    field.drawsBackground = NO;
    field.focusRingType = NSFocusRingTypeExterior;
    field.font = [NSFont systemFontOfSize:NSFont.systemFontSize];
    field.placeholderString = self.accessibilityLabel;
    field.accessibilityLabel = self.accessibilityLabel;
    field.hidden = YES;
    _textField = field;
    [self addSubview:field];

    let clearLabel = NSLocalizedString(@"Clear search", @"Search field clear button");
    let clearSymbol = [[NSImage imageWithSystemSymbolName:kSearchClearSymbolName accessibilityDescription:clearLabel]
                       imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPointSize:field.font.pointSize
                                                                                                   weight:NSFontWeightRegular]];
    let clearButton = [NSButton buttonWithImage:clearSymbol target:self action:@selector(clearText:)];
    clearButton.bordered = NO;
    clearButton.imagePosition = NSImageOnly;
    clearButton.imageScaling = NSImageScaleNone;
    clearButton.contentTintColor = NSColor.secondaryLabelColor;
    clearButton.accessibilityLabel = clearLabel;
    clearButton.hidden = YES;

    // A click leaves the caret in the field. Taking focus would end the editing, and an empty field that
    // stops being edited closes the search.
    clearButton.refusesFirstResponder = YES;
    _clearButton = clearButton;
    self.clearInk = clearSymbol.inkBounds;
    [self addSubview:clearButton];

    [NSNotificationCenter.defaultCenter addObserver:self
                                           selector:@selector(textFieldDidChange:)
                                               name:NSControlTextDidChangeNotification
                                             object:field];

    self.widthConstraint = [self.widthAnchor constraintEqualToConstant:kLWToolbarItemHeight];
    [NSLayoutConstraint activateConstraints:@[
        self.widthConstraint,
        [self.heightAnchor constraintEqualToConstant:kLWToolbarItemHeight]
    ]];
    return self;
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
}

// MARK: - Clearing

- (void)clearText:(id)sender {
    // While the field is being edited its text lives in the field editor, which keeps showing whatever it
    // holds until it is told otherwise.
    self.textField.currentEditor.string = @"";
    self.textField.stringValue = @"";

    // Emptying the field in code is not an edit, so nothing would hear of it. Posted the way an edit posts
    // it, the delegate takes the empty search as it takes a keystroke, and the button hides the same way.
    [NSNotificationCenter.defaultCenter postNotificationName:NSControlTextDidChangeNotification object:self.textField];
}

- (void)textFieldDidChange:(NSNotification *)note {
    [self updateClearButton];
}

// Shown once the field itself is, and only with something in it to clear.
- (void)updateClearButton {
    let shown = (!self.textField.isHidden && self.textField.stringValue.length > 0);
    if (self.clearButton.isHidden == !shown) {
        return;
    }

    self.clearButton.hidden = !shown;
    [self setNeedsLayout:YES];
}

// The field and its clear button come and go together, which is why the field is never shown or hidden
// anywhere but here.
- (void)setFieldVisible:(BOOL)visible {
    self.textField.hidden = !visible;
    [self updateClearButton];
}

// MARK: - Search interaction

- (void)beginSearchInteraction {
    if (self.isOpen) {
        [self.window makeFirstResponder:self.textField];
        return;
    }

    @weakify(self);
    [self setOpen:YES animated:YES completion:^{
        @strongify(self);
        [self setFieldVisible:YES];
        [self.window makeFirstResponder:self.textField];
    }];
}

- (void)setOpen:(BOOL)open animated:(BOOL)animated {
    [self setOpen:open animated:animated completion:nil];
}

- (void)setOpen:(BOOL)open animated:(BOOL)animated completion:(void (^)(void))completion {
    if (_open == open) {
        if (completion) {
            if (self.openingLink) {
                self.openingCompletion = completion;
            } else {
                completion();
            }
        }
        return;
    }

    _open = open;
    [self endOpening];
    [self setFieldVisible:NO];
    self.state = NSControlStateValueOn;

    if (!animated || NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion) {
        self.widthConstraint.constant = (open ? kToolbarSearchOpenWidth : kLWToolbarItemHeight);
        [self setFieldVisible:open];
        self.state = (open ? NSControlStateValueOn : NSControlStateValueOff);
        [self setNeedsLayout:YES];
        if (completion)
            completion();
        return;
    }

    self.openingFromWidth = self.widthConstraint.constant;
    self.openingBegan = 0.0;
    self.openingCompletion = completion;
    self.openingLink = [self displayLinkWithTarget:self selector:@selector(stepOpening:)];
    [self.openingLink addToRunLoop:NSRunLoop.currentRunLoop forMode:NSRunLoopCommonModes];
}

// Both directions step the constraint per frame. The original arrival spring and departure curve
// remain unchanged; a constraint animator cannot reliably provide intermediate toolbar widths.
- (void)stepOpening:(CADisplayLink *)link {
    if (self.openingBegan == 0.0) {
        self.openingBegan = link.timestamp;
    }
    let elapsed = link.timestamp - self.openingBegan;
    let duration = (self.isOpen ? kLWArrivalDuration : kLWDepartureDuration);
    let settled = (elapsed >= duration);
    let targetWidth = (self.isOpen ? kToolbarSearchOpenWidth : kLWToolbarItemHeight);
    let remainder = (settled ? 0.0 : (self.isOpen ? LWArrivalRemainder(elapsed) : 1.0 - LWDepartureProgress(elapsed)));
    self.widthConstraint.constant = targetWidth - (targetWidth - self.openingFromWidth) * remainder;
    [self setNeedsLayout:YES];
    [self.superview layoutSubtreeIfNeeded];

    if (self.isOpen && remainder <= 0.0) {
        [self setFieldVisible:YES];
        if (self.openingCompletion) {
            let completion = self.openingCompletion;
            self.openingCompletion = nil;
            completion();
        }
    }
    if (settled) {
        self.state = (self.isOpen ? NSControlStateValueOn : NSControlStateValueOff);
        [self endOpening];
    }
}

- (void)endOpening {
    [self.openingLink invalidate];
    self.openingLink = nil;
    self.openingCompletion = nil;
}

- (void)viewDidMoveToWindow {
    [super viewDidMoveToWindow];
    if (!self.window) {
        [self endOpening];
        self.widthConstraint.constant = (self.isOpen ? kToolbarSearchOpenWidth : kLWToolbarItemHeight);
        [self setFieldVisible:self.isOpen];
        self.state = (self.isOpen ? NSControlStateValueOn : NSControlStateValueOff);
    }
}

// MARK: - Layout

- (BOOL)showsInteractionFeedback {
    return !self.isOpen && self.openingLink == nil;
}

- (NSRect)symbolRect {
    let travel = kToolbarSearchOpenWidth - kLWToolbarItemHeight;
    let progress = MIN(MAX((NSWidth(self.bounds) - kLWToolbarItemHeight) / travel, 0.0), 1.0);
    let centredInkX = NSMidX(self.bounds);
    let insetInkX = NSMinX(self.bounds) + kSearchSymbolLeftInset + NSWidth(self.symbolInk) / 2;
    let centreX = centredInkX + (insetInkX - centredInkX) * progress;
    return NSMakeRect(centreX - NSMidX(self.symbolInk), NSMidY(self.bounds) - NSMidY(self.symbolInk),
                      self.image.size.width, self.image.size.height);
}

- (void)layout {
    [super layout];
    let lineHeight = ceil(self.textField.font.ascender - self.textField.font.descender + self.textField.font.leading);
    let originX = NSMinX(self.symbolRect) + NSMaxX(self.symbolInk) + kSearchTextGap;
    var textEndX = NSMaxX(self.bounds) - kSearchSymbolLeftInset;

    // The mark stands as far in from the right end as the magnifying glass does from the left, and the
    // text stops short of it rather than running underneath.
    if (!self.clearButton.isHidden) {
        let clearCenterX = NSMaxX(self.bounds) - kSearchSymbolLeftInset - NSWidth(self.clearInk) / 2;
        self.clearButton.frame = NSMakeRect(clearCenterX - kSearchClearHitSize / 2, NSMidY(self.bounds) - kSearchClearHitSize / 2,
                                            kSearchClearHitSize, kSearchClearHitSize);
        textEndX = clearCenterX - NSWidth(self.clearInk) / 2 - kSearchTextGap;
    }

    self.textField.frame = NSMakeRect(originX, NSMidY(self.bounds) - lineHeight / 2,
                                      MAX(0.0, textEndX - originX), lineHeight);
    [self.textField noteFocusRingMaskChanged];
    [self setNeedsDisplay:YES];
}

@end

@interface LWApplicationViewController () <NSPopoverDelegate, NSToolbarDelegate, NSMenuItemValidation,
                                           NSTextFieldDelegate, LWUserInfoViewDelegate>
@property (nonatomic, strong) LWPlayerViewController *playerViewController;
@property (nonatomic, assign, getter=isPlayerBarVisible) BOOL playerBarVisible;
@property (nonatomic, strong) NSLayoutConstraint *playerViewBottomConstraint;
@property (nonatomic, strong) NSLayoutConstraint *playerViewWidthConstraint;
@property (nonatomic, strong) LWChannelGridViewController *gridViewController;

@property (nonatomic, readonly) NSArray<NSString *> *defaultToolbarItemIdentifiers;
@property (nonatomic, readonly) NSArray<NSString *> *selectableToolbarItemIdentifiers;

@property (nonatomic, readonly) LWLoginLogoutButton *authenticateButton;
@property (nonatomic, readonly) LWLoginLogoutButtonAction authenticateButtonLoggedOutStateAction;
@property (nonatomic, readonly) LWLoginLogoutButtonAction authenticateButtonLoggedInStateAction;
@property (nonatomic, strong) NSSegmentedControl *channelFilterControl;
@property (nonatomic, strong) LWToolbarMenuButton *sortOrderControl;
@property (nonatomic, strong) LWToolbarSearchControl *searchControl;

@property (nonatomic, strong) NSPopover *userInfoPopover;
@property (nonatomic, strong) LWUserInfoViewController *userInfoViewController;

@property (nonatomic, strong) NSVisualEffectView *frostedHeader;
@property (nonatomic, strong) NSLayoutConstraint *frostedHeaderBottomConstraint;
@property (nonatomic, assign) CGFloat playerInset;

@property (nullable, nonatomic, strong) id playbackKeyMonitor;
@end

@implementation LWApplicationViewController

- (void)loadView {
    self.view = NSView.new;
    self.view.translatesAutoresizingMaskIntoConstraints = NO;
    self.view.wantsLayer = YES;
}

- (void)viewDidLoad {
    [super viewDidLoad];

    [self setupUI];
    [self setupConstraints];
    [self setupNotifications];
    [self setupPlaybackKey];
    [self showPlayerBarIfSomethingIsPlaying];
}

// The bar is otherwise put up by the notification a podcast sends when it starts, and a window opened
// after that was started from the menu bar never heard it: this controller did not exist at the time.
// So what the player is doing is asked for rather than waited for.
- (void)showPlayerBarIfSomethingIsPlaying {
    let player = LWPlayer.sharedInstance;
    if (!player.currentChannel || player.status == LWPlayerStatusEnded || player.status == LWPlayerStatusUndefined) {
        return;
    }

    [self setPlayerBarVisible:YES];
}

- (void)viewWillAppear {
    [super viewWillAppear];

    let currentUserHasSubscribedChannels = PFUser.currentUser.hasSubscribedChannels;
    [self setChannelFilterCriteria:LWChannelFilterCriteriaSubscribed enabled:currentUserHasSubscribedChannels];
}

// -populateMainWindow in LWApplicationDelegate can put this controller into a freshly built window,
// so the constraint is rebuilt rather than kept: a layout guide belongs to the window it came from.
- (void)viewDidAppear {
    [super viewDidAppear];

    let window = self.view.window;
    if (!window) {
        return;
    }

    self.frostedHeaderBottomConstraint.active = NO;

    let contentLayoutGuide = (NSLayoutGuide *)window.contentLayoutGuide;
    self.frostedHeaderBottomConstraint = [self.frostedHeader.bottomAnchor constraintEqualToAnchor:contentLayoutGuide.topAnchor];
    self.frostedHeaderBottomConstraint.active = YES;

    // The toolbar only exists once the controller is in a window, so which filter is marked is set here
    // rather than whilst the items are built.
    [self showChannelFilterCriteriaAsSelected:LWChannelManager.sharedManager.channelFilterCriteria];
    [self updateSortOrderControl];
}

// The header is as tall as the title bar because it is pinned to the guide that marks it, and the grid
// takes that height from the header rather than from the window. Asking the window means asking when
// it has settled, and it settles late: it reports zero, then 32, then 52. A header pinned to the guide
// resizes when the guide does, and that resize is what brings us back here.
- (void)viewDidLayout {
    [super viewDidLayout];

    [self.gridViewController setTopInset:NSHeight(self.frostedHeader.frame) bottomInset:self.playerInset];
    [self updatePlayerWidth];
}

- (void)dealloc {
    // -populateMainWindow in LWApplicationDelegate builds a fresh controller whenever the main
    // window is gone, so the registrations of the previous one must go with it.
    [NSNotificationCenter.defaultCenter removeObserver:self];

    if (self.playbackKeyMonitor) {
        [NSEvent removeMonitor:self.playbackKeyMonitor];
    }
}

// MARK: - Setup

- (void)setupUI {
    self.gridViewController = LWChannelGridViewController.viewController;
    self.gridViewController.defaults = NSUserDefaults.standardUserDefaults;
    [self.view addSubview:self.gridViewController.view];

    // Sits where the title bar is and frosts the podcasts passing behind it, exactly as the player
    // does. It goes in above the grid and below everything else.
    self.frostedHeader = NSView.frostedBackgroundView;
    [self.view addSubview:self.frostedHeader];

    self.playerViewController = LWPlayerViewController.viewController;
    [self addChildViewController:self.playerViewController];
    [self.view addSubview:self.playerViewController.view];
}

- (void)setupNotifications {
    let nc = NSNotificationCenter.defaultCenter;
    [nc addObserver:self selector:@selector(handleLogInSignupNotification:)                 name:LWSignUpSuccessNotification               object:nil];
    [nc addObserver:self selector:@selector(handleLogInSignupNotification:)                 name:LWLogInSuccessNotification                object:nil];
    [nc addObserver:self selector:@selector(handleLogOutNotification:)                      name:LWLogOutNotification                      object:nil];
    [nc addObserver:self selector:@selector(handleChannelSubscriptionUpdatedNotification:)  name:LWChannelSubscriptionUpdatedNotification  object:nil];
    [nc addObserver:self selector:@selector(updateSortOrderControl)                         name:LWDidChangeChannelFilterCriteriaNotification object:nil];
    [nc addObserver:self selector:@selector(handlePlayerDidStartPlayingNotification:)       name:LWPlayerDidStartPlayingNotification       object:nil];
    [nc addObserver:self selector:@selector(handlePlayerDidStopPlayingNotification:)        name:LWPlayerDidStopPlayingNotification        object:nil];
}

// MARK: - Auto Layout

- (void)setupConstraints {
    if (!self.playerViewBottomConstraint) {
        self.playerViewBottomConstraint = [self.playerViewController.view.bottomAnchor constraintEqualToAnchor:self.playerViewController.view.superview.bottomAnchor];
        self.playerViewBottomConstraint.constant = kLWPlayerViewHeight;
    }

    // The header's bottom is pinned to the window's content layout guide in -viewDidAppear, which is
    // what makes it exactly as tall as the title bar and keeps it that way.
    [NSLayoutConstraint activateConstraints:@[
        [self.frostedHeader.topAnchor constraintEqualToAnchor:self.frostedHeader.superview.topAnchor],
        [self.frostedHeader.leftAnchor constraintEqualToAnchor:self.frostedHeader.superview.leftAnchor],
        [self.frostedHeader.rightAnchor constraintEqualToAnchor:self.frostedHeader.superview.rightAnchor],

        [self.gridViewController.view.topAnchor constraintEqualToAnchor:self.gridViewController.view.superview.topAnchor],
        [self.gridViewController.view.leftAnchor constraintEqualToAnchor:self.gridViewController.view.superview.leftAnchor],
        [self.gridViewController.view.rightAnchor constraintEqualToAnchor:self.gridViewController.view.superview.rightAnchor],
        [self.gridViewController.view.bottomAnchor constraintEqualToAnchor:self.gridViewController.view.superview.bottomAnchor],
        
        // The player floats clear of the window on three sides rather than sitting flush against it, and
        // it stands in the middle of whatever width is left over.
        [self.playerViewController.view.centerXAnchor constraintEqualToAnchor:self.playerViewController.view.superview.centerXAnchor],
        [self.playerViewController.view.heightAnchor constraintEqualToConstant:kLWPlayerViewHeight],

        self.playerViewBottomConstraint
    ]];

    [self constrainPlayerWidth];
}

// The player follows the window between two widths and stops at both. Stretched wider, the analyser
// spreads its bands across room they were never measured for, and the bar stops reading as a control
// and starts reading as a stripe.
//
// Both bounds come from the grid: the narrower is the window that holds four podcasts across, the wider
// the one that holds five, each less the gap the player keeps at either side.
//
// It is one constraint with a constant that is worked out on every layout pass, rather than a bound
// pair plus a constraint tying the player to the window. That pair reads the same way and is not the
// same thing: a required upper bound on something that hangs off the window's width is an upper bound
// on the window, and the window could not be dragged any wider.
- (CGFloat)playerWidthForWindowWidth:(CGFloat)windowWidth {
    let narrowest = LWGridWindowWidthForColumns(4) - (2 * kOuterEdgeMargin);
    let widest = LWGridWindowWidthForColumns(5) - (2 * kOuterEdgeMargin);

    return MIN(MAX(windowWidth - (2 * kOuterEdgeMargin), narrowest), widest);
}

- (void)constrainPlayerWidth {
    let playerView = self.playerViewController.view;

    self.playerViewWidthConstraint = [playerView.widthAnchor
                                      constraintEqualToConstant:[self playerWidthForWindowWidth:NSWidth(self.view.bounds)]];
    self.playerViewWidthConstraint.active = YES;
}

- (void)updatePlayerWidth {
    let width = [self playerWidthForWindowWidth:NSWidth(self.view.bounds)];
    if (ABS(self.playerViewWidthConstraint.constant - width) < 0.5) {
        return;
    }

    self.playerViewWidthConstraint.constant = width;
}

// MARK: - Custom Accessors

// The segments stand in the order the criteria are numbered, so one is the other's index and no table
// is needed to get from a segment to what it filters by.
- (NSSegmentedControl *)channelFilterControl {
    if (_channelFilterControl) {
        return _channelFilterControl;
    }

    let allLabel = NSLocalizedString(@"All", @"Toolbar label, every podcast");
    let subscribedLabel = NSLocalizedString(@"Subscribed", @"Toolbar label, the podcasts this account follows");
    _channelFilterControl = [NSSegmentedControl segmentedControlWithImages:@[
        [NSImage toolbarSymbolNamed:@"square.grid.3x3.topleft.filled" description:allLabel],
        [NSImage toolbarSymbolNamed:@"hand.thumbsup.fill" description:subscribedLabel]
    ]
                                                              trackingMode:NSSegmentSwitchTrackingSelectOne
                                                                    target:self
                                                                    action:@selector(selectChannelFilter:)];
    [_channelFilterControl setToolTip:allLabel forSegment:LWChannelFilterCriteriaAvailable];
    [_channelFilterControl setToolTip:subscribedLabel forSegment:LWChannelFilterCriteriaSubscribed];
    for (NSInteger index = 0; index < _channelFilterControl.segmentCount; index++) {
        [_channelFilterControl setImageScaling:NSImageScaleNone forSegment:index];
        [_channelFilterControl setWidth:kChannelFilterSegmentWidth forSegment:index];
    }
    // Account availability and the saved selection are applied in viewWillAppear/viewDidAppear.
    [_channelFilterControl setEnabled:NO forSegment:LWChannelFilterCriteriaSubscribed];
    _channelFilterControl.selectedSegment = LWChannelFilterCriteriaAvailable;

    return _channelFilterControl;
}

- (void)setChannelFilterCriteria:(LWChannelFilterCriteria)criteria enabled:(BOOL)enabled {
    if (criteria < 0 || criteria >= self.channelFilterControl.segmentCount) {
        return;
    }

    [self.channelFilterControl setEnabled:enabled forSegment:criteria];
}

- (void)showChannelFilterCriteriaAsSelected:(LWChannelFilterCriteria)criteria {
    let control = self.channelFilterControl;
    if (criteria < 0 || criteria >= control.segmentCount || ![control isEnabledForSegment:criteria]) {
        return;
    }
    control.selectedSegment = criteria;
}

- (LWToolbarMenuButton *)sortOrderControl {
    if (!_sortOrderControl) {
        let label = NSLocalizedString(@"Sort By", @"Toolbar label and menu title, the order of the podcasts");
        _sortOrderControl = [[LWToolbarMenuButton alloc] initWithFrame:NSMakeRect(0, 0, kLWToolbarItemHeight, kLWToolbarItemHeight)];
        _sortOrderControl.image = [NSImage toolbarActionSymbolNamed:@"arrow.up.arrow.down" description:label];
        _sortOrderControl.toolTip = label;
        _sortOrderControl.accessibilityLabel = label;
        _sortOrderControl.menu = [[NSMenu alloc] initWithTitle:label];
        _sortOrderControl.menu.itemArray = [self.class sortOrderMenuItemsWithTarget:self];
        [self updateSortOrderControl];
    }
    return _sortOrderControl;
}

/// The favorites keep the order they are published in, so there is nothing to choose for them.
- (BOOL)canSort {
    return LWChannelManager.sharedManager.channelFilterCriteria != LWChannelFilterCriteriaSubscribed;
}

- (void)updateSortOrderControl {
    _sortOrderControl.enabled = self.canSort;
    _sortOrderControl.accessibilityValue = [self.class titleOfSortOrder:self.gridViewController.sortOrder];
}

+ (NSString *)titleOfSortOrder:(LWActivityOrder)order {
    switch (order) {
        case LWActivityOrderLatest:    return NSLocalizedString(@"Latest Activity", @"Sorts the podcasts");
        case LWActivityOrderName:      return NSLocalizedString(@"Alphabetical", @"Sorts the podcasts");
        case LWActivityOrderFollowers: return NSLocalizedString(@"Followers", @"Sorts the podcasts");
    }
    return @"";
}

+ (NSArray<NSMenuItem *> *)sortOrderMenuItemsWithTarget:(id)target {
    let items = [NSMutableArray<NSMenuItem *> array];
    for (NSInteger order = 0; order < LWActivityOrderCount; order++) {
        let item = [[NSMenuItem alloc] initWithTitle:[self titleOfSortOrder:order] action:@selector(selectSortOrder:) keyEquivalent:@""];
        item.target = target;
        item.tag = order;
        [items addObject:item];
    }
    return items;
}

- (LWToolbarSearchControl *)searchControl {
    if (!_searchControl) {
        _searchControl = LWToolbarSearchControl.new;
        _searchControl.textField.delegate = self;
    }
    return _searchControl;
}

- (NSArray<NSString *> *)defaultToolbarItemIdentifiers {
    return @[
        NSToolbarFlexibleSpaceItemIdentifier,
        kLWChannelFilterIdentifier,
        kLWSortOrderIdentifier,
        NSToolbarFlexibleSpaceItemIdentifier,
        kLWToolbarSearchFieldIdentifier,
        NSToolbarSpaceItemIdentifier,
        kLWToolbarLoginButtonIdentifier,
    ];
}

- (NSArray<NSString *> *)selectableToolbarItemIdentifiers {
    return @[
        kLWChannelFilterIdentifier,
    ];
}

- (LWLoginLogoutButton *)authenticateButton {
    static dispatch_once_t _onceToken;
    static LWLoginLogoutButton *_button = nil;

    dispatch_once(&_onceToken, ^{
        let user = PFUser.currentUser;
        let placeholder = self.toolbarAvatarPlaceholder;

        _button = [LWLoginLogoutButton
                   buttonWithImage:nil
                   actionHandler:(LWUserManager.sharedManager.userIsAuthenticated ? self.authenticateButtonLoggedInStateAction : self.authenticateButtonLoggedOutStateAction)
        ];
        // Stated rather than taken from the image. An avatar arrives at whatever size the server sent
        // it, and a symbol's picture is larger than the mark drawn in it, so neither says how tall the
        // button belongs in the title bar.
        _button.frame = NSMakeRect(0, 0, kLWToolbarItemHeight, kLWToolbarItemHeight);
        _button.symbolName = (user.email ? kSignedInAvatarSymbolName : kSignedOutAvatarSymbolName);
        _button.accessibilityLabel = (user.email
                                      ? NSLocalizedString(@"Account", @"Toolbar avatar")
                                      : NSLocalizedString(@"Not signed in", @"Toolbar avatar"));

        if (user.email) {
            @weakify(self);
            [LWUserManager.sharedManager avatarImageForUser:user withPlaceholderImage:placeholder completion:^(NSImage *fetchedImage) {
                @strongify(self);
                [self showAvatarImage:fetchedImage orSymbolNamed:kSignedInAvatarSymbolName placeholder:placeholder];
            }];
        }
    });
    return _button;
}

// The fetch answers with the placeholder wherever there is no picture to be had, and a symbol is drawn
// by its mark whilst a photograph is drawn to fill the circle, so the two go to different places.
- (void)showAvatarImage:(NSImage *)image orSymbolNamed:(NSString *)symbolName placeholder:(NSImage *)placeholder {
    if (image == placeholder) {
        [self showAvatarSymbolNamed:symbolName];
        return;
    }

    self.authenticateButton.image = image;
}

// The symbol says whether anybody is signed in, so what it says is what anybody listening is told.
- (void)showAvatarSymbolNamed:(NSString *)symbolName {
    let signedIn = [symbolName isEqualToString:kSignedInAvatarSymbolName];

    self.authenticateButton.symbolName = symbolName;
    self.authenticateButton.accessibilityLabel = (signedIn
                                                  ? NSLocalizedString(@"Account", @"Toolbar avatar")
                                                  : NSLocalizedString(@"Not signed in", @"Toolbar avatar"));
}

// What stands in the avatar's place whilst somebody is signed in and has no picture of their own, and
// whilst nobody is. The question mark says the second on its own, so nothing is tinted red as well.
static NSString *const kSignedInAvatarSymbolName = @"person.circle";
static NSString *const kSignedOutAvatarSymbolName = @"person.crop.circle.badge.questionmark";

// The fetch wants an image to fall back on, and it is only ever compared against what comes back.
- (NSImage *)toolbarAvatarPlaceholder {
    return [NSImage toolbarSymbolNamed:kSignedInAvatarSymbolName
                           description:NSLocalizedString(@"Account", @"Toolbar avatar")];
}

- (LWLoginLogoutButtonAction)authenticateButtonLoggedOutStateAction {
    @weakify(self);
    return ^(NSButton *actionButton) {
        @strongify(self);
        [self showLoginSignupSheet];
    };
}

- (LWLoginLogoutButtonAction)authenticateButtonLoggedInStateAction {
    @weakify(self);
    return ^(NSButton *actionButton) {
        @strongify(self);
        if (self.userInfoPopover) {
            [self closeUserInfoPopover];
        }
        else {
            [self showUserInfoPopover:actionButton];
        }
    };
}

// MARK: - Notifications

- (void)handleLogInSignupNotification:(NSNotification *)note {
    PFUser *user = note.object;
    self.authenticateButton.actionHandler = self.authenticateButtonLoggedInStateAction;

    [self resetSegmentedControlToAvailable];

    let placeholder = self.toolbarAvatarPlaceholder;

    @weakify(self);
    [LWUserManager.sharedManager avatarImageForUser:user withPlaceholderImage:placeholder completion:^(NSImage *fetchedImage) {
        @strongify(self);
        [self showAvatarImage:fetchedImage orSymbolNamed:kSignedInAvatarSymbolName placeholder:placeholder];
    }];
}

- (void)handleLogOutNotification:(NSNotification *)note {
    self.authenticateButton.actionHandler = self.authenticateButtonLoggedOutStateAction;
    [self showAvatarSymbolNamed:kSignedOutAvatarSymbolName];

    [self resetSegmentedControlToAvailable];
}

// Signing in and signing out both put the grid back to every available podcast, because the
// subscribed segment belongs to whoever was signed in a moment ago.
- (void)resetSegmentedControlToAvailable {
    [self showChannelFilterCriteriaAsSelected:LWChannelFilterCriteriaAvailable];
    [self setChannelFilterCriteria:LWChannelFilterCriteriaSubscribed enabled:PFUser.currentUser.hasSubscribedChannels];
    [self applyChannelFilterCriteria:LWChannelFilterCriteriaAvailable];
}

- (void)handleChannelSubscriptionUpdatedNotification:(NSNotification *)note {
    let hasSubscribedChannels = PFUser.currentUser.hasSubscribedChannels;

    [self setChannelFilterCriteria:LWChannelFilterCriteriaSubscribed enabled:hasSubscribedChannels];
    NSApp.subscribedPodcastsMenuItem.enabled = hasSubscribedChannels;
}

- (void)handlePlayerDidStartPlayingNotification:(NSNotification *)note {
    [self setPlayerBarVisible:YES];
}

- (void)handlePlayerDidStopPlayingNotification:(NSNotification *)note {
    [self setPlayerBarVisible:NO];
}

// The player rises from below the window and floats over the grid, which stays where it is. Only the
// room to scroll the last row clear of the player changes, and nothing moves on screen when it does.
//
// Out of sight the player sits its own full height below the window edge, which is further than the
// gap it keeps whilst showing, so nothing of it is left peeking out.
- (void)setPlayerBarVisible:(BOOL)playerBarVisible {
    // Picking a held stream up again opens it afresh, so it reports that it has started playing whilst
    // the bar has been standing there the whole time. Without this it would fly in a second time, from
    // under a window edge it never went back to.
    if (_playerBarVisible == playerBarVisible) {
        return;
    }

    _playerBarVisible = playerBarVisible;

    let newConstant = (playerBarVisible ? -kOuterEdgeMargin : kLWPlayerViewHeight);

    // The player's own height, the gap below it, and the same gap again above it, so the last row of
    // podcasts can be scrolled as clear of the player as the player is of the window.
    self.playerInset = (playerBarVisible ? kLWPlayerViewHeight + (2 * kOuterEdgeMargin) : 0.0);
    [self.view setNeedsLayout:YES];

    let playerView = self.playerViewController.view;
    let travel = kLWPlayerViewHeight + kOuterEdgeMargin;

    if (!playerBarVisible) {
        @weakify(self);
        [NSAnimationContext runAnimationGroup:^(NSAnimationContext *context) {
            context.duration = kLWDepartureDuration;
            context.timingFunction = LWDepartureCurve();

            @strongify(self);
            self.playerViewBottomConstraint.animator.constant = newConstant;

        } completionHandler:nil];

        return;
    }

    // The constraint is moved without animating and the travel is done by the layer instead, which is
    // what leaves the spring somewhere it can overshoot.
    self.playerViewBottomConstraint.constant = newConstant;
    [self.view layoutSubtreeIfNeeded];

    // Core Animation animates keyframes and knows no curve of this shape, so the curve is handed to it
    // as a list of where the player stands at even moments along the way.
    let rise = [CAKeyframeAnimation animationWithKeyPath:@"transform.translation.y"];
    let positions = [NSMutableArray arrayWithCapacity:kPlayerArrivalSampleCount];
    for (NSNumber *remainder in LWArrivalRemainderSamples(kPlayerArrivalSampleCount)) {
        [positions addObject:@(-travel * remainder.doubleValue)];
    }

    rise.values = positions;
    rise.duration = kLWArrivalDuration;
    rise.calculationMode = kCAAnimationLinear;

    playerView.wantsLayer = YES;
    [playerView.layer addAnimation:rise forKey:@"LWPlayerArrival"];
}

// MARK: - Playback Key

// Space toggles playback. It is watched for here rather than given to a menu item, because a menu
// key equivalent without a modifier is claimed before the first responder ever sees the key, and the
// search field would stop accepting a space at all.
- (void)setupPlaybackKey {
    @weakify(self);
    self.playbackKeyMonitor = [NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskKeyDown handler:^NSEvent *(NSEvent *event) {
        @strongify(self);
        if (![self shouldTogglePlaybackForKeyEvent:event]) {
            return event;
        }

        [LWPlayer.sharedInstance togglePlayback];
        return nil;
    }];
}

- (BOOL)shouldTogglePlaybackForKeyEvent:(NSEvent *)event {
    if (event.window != self.view.window) {
        return NO;
    }

    let modifiers = (event.modifierFlags & NSEventModifierFlagDeviceIndependentFlagsMask);
    if (modifiers != 0 || ![event.charactersIgnoringModifiers isEqualToString:@" "]) {
        return NO;
    }

    // Whilst somebody is typing, a space is a space. The field editor is an NSText, which is what the
    // search field puts in the responder chain whilst it has focus.
    if ([self.view.window.firstResponder isKindOfClass:NSText.class]) {
        return NO;
    }

    // Nothing loaded means nothing to toggle, and the key belongs to whoever else wants it.
    return (LWPlayer.sharedInstance.status != LWPlayerStatusUndefined);
}

// MARK: - Search

// Sent by the Find item in the Edit menu, so Command-F reaches the field whatever holds focus.
- (void)focusSearchField:(id)sender {
    [self.searchControl beginSearchInteraction];
}

// Empties the field, puts the grid back and ends the search. Emptying it goes through the control, which
// reports it as an edit, so the term is cleared in -controlTextDidChange: as it is for a keystroke.
- (void)dismissSearchField {
    [self.searchControl clearText:nil];

    [self.view.window makeFirstResponder:nil];
    [self.searchControl setOpen:NO animated:YES];
}

// Escape reaches the controller through the responder chain and closes an expanded channel. Whilst the
// caret sits in the search field the field editor answers it first, which is the delegate method below.
- (void)cancelOperation:(id)sender {
    [self.gridViewController collapseOpenDetailView];
}

// MARK: - NSTextFieldDelegate

- (void)controlTextDidChange:(NSNotification *)note {
    LWChannelManager.sharedManager.searchTerm = self.searchControl.textField.stringValue;
}

// The field is left open whilst something is in it, however focus was lost. Shutting it there would
// take a filtered grid and remove the one thing on screen that says why it is filtered.
- (void)controlTextDidEndEditing:(NSNotification *)note {
    if (self.searchControl.textField.stringValue.length == 0) {
        [self.searchControl setOpen:NO animated:YES];
    }
}

// Escape empties the field on its own, and the field editor keeps it for itself rather than passing it
// on, so the rest of what Escape means for the search happens here.
- (BOOL)control:(NSControl *)control textView:(NSTextView *)textView doCommandBySelector:(SEL)commandSelector {
    if (commandSelector == @selector(cancelOperation:)) {
        [self dismissSearchField];
        return YES;
    }

    return NO;
}

// MARK: - Actions

- (void)selectChannelFilter:(NSSegmentedControl *)sender {
    let selected = sender.selectedSegment;
    if (selected >= 0 && [sender isEnabledForSegment:selected]) {
        [self applyChannelFilterCriteria:(LWChannelFilterCriteria)selected];
    }
}

/// The tag of the chosen item is its `LWActivityOrder`.
- (void)selectSortOrder:(NSMenuItem *)sender {
    self.gridViewController.sortOrder = sender.tag;
    [self updateSortOrderControl];
}

- (void)applyChannelFilterCriteria:(LWChannelFilterCriteria)filterCriteria {
    let channelManager = LWChannelManager.sharedManager;
    if (channelManager.channelFilterCriteria != filterCriteria) {
        channelManager.channelFilterCriteria = filterCriteria;
    }
}

- (void)showLoginSignupSheet {
    let loginViewController = LWAuthViewController.viewController;
    loginViewController.authType = LWAuthenticationTypeLogin;

    let navigationController = [[LWNavigationController alloc] initWithRootViewController:loginViewController];
    [self presentViewControllerAsSheet:navigationController];
}

- (void)showUserInfoPopover:(NSButton *)sender {
    self.userInfoViewController = LWUserInfoViewController.viewController;
    self.userInfoViewController.delegate = self;

    self.userInfoPopover = NSPopover.new;
    self.userInfoPopover.contentViewController = self.userInfoViewController;
    self.userInfoPopover.delegate = self;
    self.userInfoPopover.behavior = NSPopoverBehaviorSemitransient;
    [self.userInfoPopover showRelativeToRect:NSZeroRect ofView:sender preferredEdge:NSRectEdgeMaxY];
}

- (void)closeUserInfoPopover {
    [self.userInfoPopover close];
    self.userInfoPopover = nil;
}

// MARK: - NSToolbarDelegate

- (NSArray<NSString *> *)toolbarDefaultItemIdentifiers:(NSToolbar *)toolbar {
    return self.defaultToolbarItemIdentifiers;
}

- (NSArray<NSString *> *)toolbarAllowedItemIdentifiers:(NSToolbar *)toolbar {
    return self.defaultToolbarItemIdentifiers;
}

- (NSArray<NSString *> *)toolbarSelectableItemIdentifiers:(NSToolbar *)toolbar {
    return self.selectableToolbarItemIdentifiers;
}

- (NSToolbarItem *)toolbar:(NSToolbar *)toolbar itemForItemIdentifier:(NSString *)itemIdentifier willBeInsertedIntoToolbar:(BOOL)flag {
    let toolbarItem = [[NSToolbarItem alloc] initWithItemIdentifier:itemIdentifier];

    if ([itemIdentifier isEqualToString:kLWToolbarSearchFieldIdentifier]) {
        toolbarItem.view = self.searchControl;
    } else if ([itemIdentifier isEqualToString:kLWChannelFilterIdentifier]) {
        toolbarItem.view = self.channelFilterControl;
    } else if ([itemIdentifier isEqualToString:kLWSortOrderIdentifier]) {
        toolbarItem.view = self.sortOrderControl;
    } else if ([itemIdentifier isEqualToString:kLWToolbarLoginButtonIdentifier]) {
        toolbarItem.view = self.authenticateButton;
    }

    // Keep the buttons flat, including on systems that add toolbar glass by default.
    if ([toolbarItem.view isKindOfClass:NSButton.class]) {
        toolbarItem.bordered = NO;
    }
    return toolbarItem;
}

// MARK: - NSPopoverDelegate

- (void)popoverDidClose:(NSNotification *)note {
    [self closeUserInfoPopover];
}

// MARK: - LWUserInfoViewDelegate

- (void)userInfoViewControllerWantsLogoutAction {
    @weakify(self);
    [LWUserManager.sharedManager logOutInBackgroundWithCompletion:^(NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            @strongify(self);
            [self closeUserInfoPopover];
        });
    }];
}

- (void)userInfoViewControllerWantsUserDeleteAction {
    NSInteger result = [self presentConfirmationWithTitle:NSLocalizedString(@"Delete Account", @"Alert Title")
                                              messageText:NSLocalizedString(@"Do you really want to delete your account?", @"Alert Message")
                                          informativeText:nil
                                        actionButtonTitle:NSString.remove];

    @weakify(self);

    switch (result) {
        // Cancel
        case NSAlertFirstButtonReturn: {
            dispatch_async(dispatch_get_main_queue(), ^{
                @strongify(self);
                [self closeUserInfoPopover];
            });
            break;
        }

        // Delete Account
        case NSAlertSecondButtonReturn: {
            dispatch_async(dispatch_get_main_queue(), ^{
                @strongify(self);
                [LWUserManager.sharedManager deleteAccountWithCompletion:^(Boolean deleteExecuted) {
                    @strongify(self);
                    [self closeUserInfoPopover];
                }];
            });
            break;
        }
    }
}

- (BOOL)validateMenuItem:(NSMenuItem *)menuItem {
    if ([menuItem isEqual:NSApp.subscribedPodcastsMenuItem]) {
        return PFUser.currentUser.hasSubscribedChannels;
    }

    if (menuItem.action == @selector(selectSortOrder:)) {
        menuItem.state = (menuItem.tag == self.gridViewController.sortOrder ? NSControlStateValueOn : NSControlStateValueOff);
        return self.canSort;
    }

    return YES;
}

// MARK: - Public API

- (void)showAvailablePodcasts {
    if (LWChannelManager.sharedManager.channelFilterCriteria == LWChannelFilterCriteriaAvailable) {
        return;
    }
    [self showChannelFilterCriteriaAsSelected:LWChannelFilterCriteriaAvailable];
    LWChannelManager.sharedManager.channelFilterCriteria = LWChannelFilterCriteriaAvailable;
}

- (void)showSubscribedPodcasts {
    if (PFUser.currentUser.hasSubscribedChannels) {
        if (LWChannelManager.sharedManager.channelFilterCriteria == LWChannelFilterCriteriaSubscribed) {
            return;
        }
        [self showChannelFilterCriteriaAsSelected:LWChannelFilterCriteriaSubscribed];
        LWChannelManager.sharedManager.channelFilterCriteria = LWChannelFilterCriteriaSubscribed;
    }
}

@end
