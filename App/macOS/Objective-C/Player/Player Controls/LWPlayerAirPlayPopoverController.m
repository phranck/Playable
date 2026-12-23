//
//  Created by Frank Gregor on 21.09.26.
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWPlayerAirPlayPopoverController.h"
#import "LWAirPlayReceiver.h"
#import "LWPlayerVolumeSlider.h"

#import <QuartzCore/QuartzCore.h>
#import <sys/sysctl.h>

#import "NSFont+Playable.h"
#import "NSImage+Playable.h"

static const CGFloat kContentWidth = 340.0;
static const CGFloat kContentPadding = 6.0;

// Taller than the symbol it holds, so a row has room above and below it. Below about 46 the symbol
// meets the row's edge and the list reads as one block rather than as a set of rows.
static const CGFloat kRowHeight = 48.0;
static const NSUInteger kMaximumVisibleSpeakers = 8;
static const CGFloat kSpeakerVolumeRowHeight = 82.0;
static const CGFloat kGroupVolumeRowHeight = 66.0;
static const CFTimeInterval kGroupEntranceDuration = 0.22;
static const CGFloat kVolumeControlSpacing = 8.0;
static const CGFloat kRowInset = 8.0;
static const CGFloat kRowSpacing = 12.0;

// How much room the device gets. Wide enough that a speaker and a HomePod are told apart at a
// glance rather than squinted at.
static const CGFloat kRowSymbolWidth = 30.0;

// What the symbol is set at, which is what decides how much of that room it actually fills.
static const CGFloat kRowSymbolPointSize = 23.0;

/// The name of the destination, large enough to read across a room from the player bar.
static const CGFloat kRowFontSize = 17.0;

/// What the thing is, under the name somebody gave it. Quiet enough not to compete with the name.
static const CGFloat kRowSubtitleFontSize = 12.5;
static const CGFloat kRowSubtitleOpacity = 0.85;

/// The gap between the two lines.
static const CGFloat kRowSubtitleGap = 1.0;

/// The checkbox on the right of every row, sized to be hit rather than aimed at.
static const CGFloat kRowToggleSize = 18.0;
static const CGFloat kSpinnerSize = 16.0;
static const CGFloat kStatusCenterInset = 20.0;

/// The notice under the list: the gap between its lines, and the room above and below them.
static const CGFloat kNoticeSpacing = 8.0;
static const CGFloat kNoticePadding = 10.0;

/// How far the hover mark is inset from the row, and how round it is.
static const CGFloat kHoverInset = 3.0;
static const CGFloat kHoverCornerRadius = 9.0;

static NSString *const kGroupVolumeRequestKey = @"<Playable group volume>";

typedef NS_ENUM(NSInteger, LWAirPlayRow) {
    /// Always first, and always there, because the audio has to be somewhere.
    LWAirPlayRowThisMac = 0,
};

static const NSInteger kFirstReceiverRow = 1;

/**
 A row that draws a mark behind itself whilst the pointer is over it.

 A list of destinations is a list of things to click, and without this nothing says so, because the
 rows do not highlight on selection either: which one is in force is said by the switch on the right.

 Whether it is the row under the pointer is decided by the table rather than here. A tracking area
 per row goes wrong in exactly the ways this list makes easy, because every row is rebuilt each time
 a speaker appears or goes away, and a row rebuilt under a still pointer never hears that the pointer
 is on it.
 */
@interface LWAirPlayRowView : NSTableRowView
@property (nonatomic, assign) BOOL hovered;
@property (nonatomic, assign) BOOL marksHover;
@end

@implementation LWAirPlayRowView

- (void)setHovered:(BOOL)hovered {
    if (_hovered == hovered) return;

    _hovered = hovered;
    self.needsDisplay = YES;
}

- (void)drawBackgroundInRect:(NSRect)dirtyRect {
    [super drawBackgroundInRect:dirtyRect];

    if (!self.hovered || !self.marksHover) {
        return;
    }

    let mark = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds, kHoverInset, kHoverInset)
                                               xRadius:kHoverCornerRadius
                                               yRadius:kHoverCornerRadius];
    [NSColor.quaternaryLabelColor setFill];
    [mark fill];
}

@end


/**
 The list, which is what knows where the pointer is.

 One tracking area over the whole visible list, and the row under the pointer worked out from its
 position. That survives the list being rebuilt and it survives scrolling, neither of which a
 tracking area on a row does.
 */
@interface LWAirPlayTableView : NSTableView

/// The row the pointer is over, or -1 for none.
@property (nonatomic, readonly) NSInteger hoveredRow;

@end

@implementation LWAirPlayTableView {
    NSTrackingArea *_tracking;
}

- (instancetype)init {
    self = [super initWithFrame:NSZeroRect];
    if (!self) return nil;

    _hoveredRow = -1;

    return self;
}

- (void)updateTrackingAreas {
    [super updateTrackingAreas];

    if (_tracking) {
        [self removeTrackingArea:_tracking];
    }

    // In the visible rect, so AppKit keeps it in step with scrolling by itself, and reporting
    // movement as well as entry, because the pointer crosses between rows without ever leaving.
    _tracking = [[NSTrackingArea alloc] initWithRect:NSZeroRect
                                             options:(NSTrackingMouseMoved |
                                                      NSTrackingMouseEnteredAndExited |
                                                      NSTrackingActiveInActiveApp |
                                                      NSTrackingInVisibleRect)
                                               owner:self
                                            userInfo:nil];
    [self addTrackingArea:_tracking];
}

- (void)mouseEntered:(NSEvent *)event {
    [self markRowUnderPointerOf:event];
}

- (void)mouseMoved:(NSEvent *)event {
    [self markRowUnderPointerOf:event];
}

- (void)mouseExited:(NSEvent *)event {
    [self markRow:-1];
}

- (void)markRowUnderPointerOf:(NSEvent *)event {
    [self markRow:[self rowAtPoint:[self convertPoint:event.locationInWindow fromView:nil]]];
}

- (void)markRow:(NSInteger)row {
    if (row == _hoveredRow) return;

    let previous = _hoveredRow;
    _hoveredRow = row;

    // Asked for without making them, because a row that is not on screen has nothing to redraw.
    ((LWAirPlayRowView *)[self rowViewAtRow:previous makeIfNecessary:NO]).hovered = NO;
    ((LWAirPlayRowView *)[self rowViewAtRow:row makeIfNecessary:NO]).hovered = YES;
}

@end


@interface LWPlayerAirPlayPopoverController () <NSTableViewDataSource, NSTableViewDelegate>
@property (nonatomic, strong) NSScrollView *scrollView;
@property (nonatomic, strong) LWAirPlayTableView *tableView;
@property (nonatomic, strong) LWAirPlayTableView *macTableView;
@property (nonatomic, strong) NSVisualEffectView *macHeader;
@property (nonatomic, strong) NSLayoutConstraint *listHeight;
@property (nonatomic, strong) NSView *groupFooter;
@property (nonatomic, strong) NSView *footerHost;
@property (nonatomic, strong) NSLayoutConstraint *footerHeight;
/// Says that the local network is withheld. Hidden otherwise.
@property (nonatomic, strong) NSStackView *accessNotice;
@property (nonatomic, strong) NSButton *settingsButton;
/// End the popover below the list or below the notice. Only one of them is active.
@property (nonatomic, strong) NSLayoutConstraint *listBottom;
@property (nonatomic, strong) NSLayoutConstraint *noticeBottom;

/// What the search has found, sorted by name. The Mac is not in here; it is row zero.
@property (nonatomic, strong) NSArray<LWAirPlayReceiver *> *receivers;
@property (nonatomic, assign) BOOL changePending;
@property (nonatomic, copy, nullable) NSString *pendingReceiverIdentifier;
@property (nonatomic, strong) NSMutableDictionary<NSString *, LWPlayerVolumeSlider *> *visibleSpeakerSliders;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSTextField *> *visibleSpeakerVolumeLabels;
@property (nonatomic, strong, nullable) LWPlayerVolumeSlider *visibleGroupSlider;
@property (nonatomic, strong, nullable) NSTextField *visibleGroupVolumeLabel;
/// The last slider position per target while the network has not yet confirmed it.
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSNumber *> *requestedVolumes;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSNumber *> *volumeRequestSequences;
@property (nonatomic, strong) NSMutableSet<NSString *> *volumeRequestsInFlight;
@property (nonatomic, assign) NSUInteger nextVolumeRequestSequence;
@property (nonatomic, assign) NSUInteger selectionAnimationGeneration;
@end

@implementation LWPlayerAirPlayPopoverController

- (instancetype)init {
    self = [super initWithNibName:nil bundle:nil];
    if (!self) return nil;

    _receivers = @[];
    _chosenReceivers = @[];
    _speakerVolumes = @{};
    _visibleSpeakerSliders = NSMutableDictionary.new;
    _visibleSpeakerVolumeLabels = NSMutableDictionary.new;
    _requestedVolumes = NSMutableDictionary.new;
    _volumeRequestSequences = NSMutableDictionary.new;
    _volumeRequestsInFlight = NSMutableSet.new;

    return self;
}

- (void)loadView {
    self.view = NSView.new;
    self.view.translatesAutoresizingMaskIntoConstraints = NO;

    [self setupList];
    [self setupAccessNotice];
    [self setupConstraints];
    [self updateAccessNotice];
}

- (void)viewWillAppear {
    [super viewWillAppear];

    [self reloadRows];
    [self updateListHeight];
}

- (void)viewDidAppear {
    [super viewDidAppear];
    if (self.chosenReceivers.count > 1) [self animateGroupFooterEntrance];
}

// MARK: - Custom Accessors

- (void)setChosenReceivers:(NSArray<LWAirPlayReceiver *> *)chosenReceivers {
    let previousReceivers = _chosenReceivers;
    if (![_chosenReceivers isEqualToArray:chosenReceivers]) {
        [self.requestedVolumes removeAllObjects];
        [self.volumeRequestSequences removeAllObjects];
    }
    _chosenReceivers = [chosenReceivers copy];
    self.changePending = NO;
    self.pendingReceiverIdentifier = nil;

    if (self.isViewLoaded) {
        if (self.view.window && !NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion &&
            ![previousReceivers isEqualToArray:chosenReceivers]) {
            [self animateSelectionChangeFromReceivers:previousReceivers];
        } else {
            self.selectionAnimationGeneration++;
            [self.groupFooter.layer removeAllAnimations];
            self.groupFooter.hidden = chosenReceivers.count < 2;
            self.footerHeight.constant = chosenReceivers.count > 1 ? kGroupVolumeRowHeight : 0;
            [self reloadRows];
            [self updateListHeight];
        }
    }
}

- (void)animateSelectionChangeFromReceivers:(NSArray<LWAirPlayReceiver *> *)previousReceivers {
    let generation = ++self.selectionAnimationGeneration;
    let wasGrouped = previousReceivers.count > 1;
    let isGrouped = self.chosenReceivers.count > 1;
    NSMutableIndexSet *changedRows = NSMutableIndexSet.new;
    NSMutableIndexSet *addedRows = NSMutableIndexSet.new;
    NSMutableIndexSet *removedRows = NSMutableIndexSet.new;
    NSMutableArray<NSTableCellView *> *departingCells = NSMutableArray.new;

    for (NSUInteger index = 0; index < self.receivers.count; index++) {
        let receiver = self.receivers[index];
        let wasChosen = [previousReceivers containsObject:receiver];
        let isChosen = [self.chosenReceivers containsObject:receiver];
        if (wasChosen == isChosen) continue;
        [changedRows addIndex:index];
        if (isChosen) {
            [addedRows addIndex:index];
        } else {
            [removedRows addIndex:index];
            let cell = (NSTableCellView *)[self.tableView viewAtColumn:0 row:index makeIfNecessary:NO];
            if (cell) [departingCells addObject:cell];
        }
    }

    [self.macTableView reloadData];
    if (addedRows.count > 0) {
        [self.tableView reloadDataForRowIndexes:addedRows columnIndexes:[NSIndexSet indexSetWithIndex:0]];
    }
    for (NSTableCellView *cell in departingCells) {
        for (NSView *view in cell.subviews) {
            if ([view isKindOfClass:NSButton.class]) ((NSButton *)view).state = NSControlStateValueOff;
            [self animateVolumeControl:view appearing:NO];
        }
    }
    for (NSUInteger index = addedRows.firstIndex; index != NSNotFound; index = [addedRows indexGreaterThanIndex:index]) {
        let cell = (NSTableCellView *)[self.tableView viewAtColumn:0 row:index makeIfNecessary:YES];
        for (NSView *view in cell.subviews) [self animateVolumeControl:view appearing:YES];
    }

    if (!wasGrouped && isGrouped) self.groupFooter.hidden = NO;
    [self.groupFooter.layer removeAllAnimations];
    if (wasGrouped != isGrouped) [self animateGroupFooterAppearing:isGrouped];

    [self.view layoutSubtreeIfNeeded];
    [NSAnimationContext runAnimationGroup:^(NSAnimationContext *context) {
        context.duration = kGroupEntranceDuration;
        context.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
        if (changedRows.count > 0) [self.tableView noteHeightOfRowsWithIndexesChanged:changedRows];
        self.footerHeight.constant = isGrouped ? kGroupVolumeRowHeight : 0;
        [self updateListHeight];
        [self.view.animator layoutSubtreeIfNeeded];
    } completionHandler:^{
        if (generation != self.selectionAnimationGeneration) return;
        if (removedRows.count > 0) {
            [self.tableView reloadDataForRowIndexes:removedRows columnIndexes:[NSIndexSet indexSetWithIndex:0]];
            for (NSTableCellView *cell in departingCells) {
                for (NSView *view in cell.subviews) [view.layer removeAnimationForKey:@"speakerVolumeExit"];
            }
        }
        self.groupFooter.hidden = !isGrouped;
        [self.groupFooter.layer removeAllAnimations];
        for (LWAirPlayReceiver *receiver in previousReceivers) {
            if (![self.chosenReceivers containsObject:receiver]) {
                [self.visibleSpeakerSliders removeObjectForKey:receiver.identifier];
                [self.visibleSpeakerVolumeLabels removeObjectForKey:receiver.identifier];
            }
        }
    }];
}

- (void)animateVolumeControl:(NSView *)view appearing:(BOOL)appearing {
    if (![view.identifier isEqualToString:@"speakerVolumeControl"]) return;
    view.wantsLayer = YES;
    let animation = [CABasicAnimation animationWithKeyPath:@"opacity"];
    animation.fromValue = appearing ? @0 : @1;
    animation.toValue = appearing ? @1 : @0;
    animation.duration = kGroupEntranceDuration;
    animation.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
    if (!appearing) {
        animation.removedOnCompletion = NO;
        animation.fillMode = kCAFillModeForwards;
    }
    [view.layer addAnimation:animation forKey:appearing ? @"speakerVolumeEntrance" : @"speakerVolumeExit"];
}

- (void)animateGroupFooterAppearing:(BOOL)appearing {
    let slide = [CABasicAnimation animationWithKeyPath:@"transform.translation.y"];
    slide.fromValue = appearing ? @(-kGroupVolumeRowHeight) : @0;
    slide.toValue = appearing ? @0 : @(-kGroupVolumeRowHeight);
    slide.duration = kGroupEntranceDuration;
    slide.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
    [self.groupFooter.layer addAnimation:slide forKey:appearing ? @"groupEntrance" : @"groupExit"];

    let fade = [CABasicAnimation animationWithKeyPath:@"opacity"];
    fade.fromValue = appearing ? @0 : @1;
    fade.toValue = appearing ? @1 : @0;
    fade.duration = kGroupEntranceDuration;
    fade.timingFunction = slide.timingFunction;
    [self.groupFooter.layer addAnimation:fade forKey:appearing ? @"groupEntranceOpacity" : @"groupExitOpacity"];
}

- (void)setSpeakerVolumes:(NSDictionary<NSString *, NSNumber *> *)speakerVolumes {
    _speakerVolumes = [speakerVolumes copy];
    for (NSString *identifier in self.visibleSpeakerSliders) {
        [self displayVolume:self.requestedVolumes[identifier] ?: _speakerVolumes[identifier]
                   onSlider:self.visibleSpeakerSliders[identifier]
                      label:self.visibleSpeakerVolumeLabels[identifier]];
    }
}

- (void)setGroupVolume:(NSNumber *)groupVolume {
    _groupVolume = groupVolume;
    [self displayVolume:self.requestedVolumes[kGroupVolumeRequestKey] ?: groupVolume
               onSlider:self.visibleGroupSlider label:self.visibleGroupVolumeLabel];
}

- (void)setAccessDenied:(BOOL)accessDenied {
    _accessDenied = accessDenied;
    if (self.isViewLoaded) [self updateAccessNotice];
}

- (void)reloadRows {
    [self.visibleSpeakerSliders removeAllObjects];
    [self.visibleSpeakerVolumeLabels removeAllObjects];
    [self.tableView reloadData];
    [self.macTableView reloadData];
}

// MARK: - Setup

- (void)setupList {
    _tableView = [self newDestinationTable];
    _macTableView = [self newDestinationTable];
    _macTableView.translatesAutoresizingMaskIntoConstraints = NO;

    _macHeader = NSVisualEffectView.new;
    _macHeader.translatesAutoresizingMaskIntoConstraints = NO;
    _macHeader.material = NSVisualEffectMaterialHeaderView;
    _macHeader.blendingMode = NSVisualEffectBlendingModeBehindWindow;
    _macHeader.state = NSVisualEffectStateActive;
    [_macHeader addSubview:_macTableView];

    _scrollView = NSScrollView.new;
    _scrollView.translatesAutoresizingMaskIntoConstraints = NO;
    _scrollView.focusRingType = NSFocusRingTypeNone;
    _scrollView.drawsBackground = NO;
    _scrollView.hasVerticalScroller = YES;
    _scrollView.autohidesScrollers = YES;
    _scrollView.documentView = _tableView;

    _groupFooter = NSView.new;
    _groupFooter.translatesAutoresizingMaskIntoConstraints = NO;
    _groupFooter.wantsLayer = YES;
    let groupVolume = [self groupVolumeRow];
    groupVolume.translatesAutoresizingMaskIntoConstraints = NO;
    [_groupFooter addSubview:groupVolume];
    _groupFooter.hidden = self.chosenReceivers.count < 2;

    _footerHost = NSView.new;
    _footerHost.translatesAutoresizingMaskIntoConstraints = NO;
    _footerHost.wantsLayer = YES;
    _footerHost.layer.masksToBounds = YES;
    [_footerHost addSubview:_groupFooter];
    _footerHeight = [_footerHost.heightAnchor constraintEqualToConstant:
                     self.chosenReceivers.count > 1 ? kGroupVolumeRowHeight : 0];

    [NSLayoutConstraint activateConstraints:@[
        [groupVolume.topAnchor constraintEqualToAnchor:_groupFooter.topAnchor],
        [groupVolume.leftAnchor constraintEqualToAnchor:_groupFooter.leftAnchor],
        [groupVolume.rightAnchor constraintEqualToAnchor:_groupFooter.rightAnchor],
        [groupVolume.bottomAnchor constraintEqualToAnchor:_groupFooter.bottomAnchor],
        [_groupFooter.heightAnchor constraintEqualToConstant:kGroupVolumeRowHeight],
        [_groupFooter.topAnchor constraintEqualToAnchor:_footerHost.topAnchor],
        _footerHeight,
    ]];

    [_macHeader addSubview:_footerHost];
    [self.view addSubview:_macHeader];
    [self.view addSubview:_scrollView];

    [NSLayoutConstraint activateConstraints:@[
        [_macHeader.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [_macHeader.leftAnchor constraintEqualToAnchor:self.view.leftAnchor],
        [_macHeader.rightAnchor constraintEqualToAnchor:self.view.rightAnchor],
        [_macTableView.topAnchor constraintEqualToAnchor:_macHeader.topAnchor],
        [_macTableView.leftAnchor constraintEqualToAnchor:_macHeader.leftAnchor],
        [_macTableView.rightAnchor constraintEqualToAnchor:_macHeader.rightAnchor],
        [_macTableView.heightAnchor constraintEqualToConstant:kRowHeight],
        [_footerHost.topAnchor constraintEqualToAnchor:_macTableView.bottomAnchor],
        [_footerHost.leftAnchor constraintEqualToAnchor:_macHeader.leftAnchor],
        [_footerHost.rightAnchor constraintEqualToAnchor:_macHeader.rightAnchor],
        [_footerHost.bottomAnchor constraintEqualToAnchor:_macHeader.bottomAnchor],
        // Match the content bounds of a plain table cell in the scrolling list.
        [_groupFooter.leftAnchor constraintEqualToAnchor:_macHeader.leftAnchor constant:kContentPadding + 8.0],
        [_groupFooter.rightAnchor constraintEqualToAnchor:_macHeader.rightAnchor constant:-(kContentPadding + 9.0)],
        [_scrollView.topAnchor constraintEqualToAnchor:_macHeader.bottomAnchor],
        [_scrollView.leftAnchor constraintEqualToAnchor:self.view.leftAnchor constant:kContentPadding],
        [_scrollView.rightAnchor constraintEqualToAnchor:self.view.rightAnchor constant:-kContentPadding],
    ]];
}

/// Builds the notice in the type and the text column of the rows above it.
- (void)setupAccessNotice {
    let textInset = kRowInset + kRowSymbolWidth + kRowSpacing + kContentPadding;
    let trailingInset = kRowInset + kContentPadding;
    let textWidth = kContentWidth + 2 * kContentPadding - textInset - trailingInset;

    let title = [NSTextField wrappingLabelWithString:NSLocalizedString(@"No access to the local network", @"AirPlay without network access")];
    title.font = [NSFont fontWithName:NSFont.playableRegularFontName size:kRowFontSize] ?: [NSFont systemFontOfSize:kRowFontSize];
    title.textColor = NSColor.labelColor;

    let message = [NSTextField wrappingLabelWithString:
                   NSLocalizedString(@"AirPlay needs access to the local network. Allow “Local Network” for Playable in System Settings to see your speakers.",
                                     @"AirPlay without network access")];
    message.font = [NSFont fontWithName:NSFont.playableRegularFontName size:kRowSubtitleFontSize]
                ?: [NSFont systemFontOfSize:kRowSubtitleFontSize];
    message.textColor = NSColor.secondaryLabelColor;

    for (NSTextField *label in @[title, message]) {
        label.selectable = NO;
        label.preferredMaxLayoutWidth = textWidth;
    }

    _settingsButton = [NSButton buttonWithTitle:NSLocalizedString(@"Open System Settings", @"AirPlay without network access")
                                         target:self action:@selector(settingsClicked:)];

    _accessNotice = [NSStackView stackViewWithViews:@[title, message, _settingsButton]];
    _accessNotice.translatesAutoresizingMaskIntoConstraints = NO;
    _accessNotice.orientation = NSUserInterfaceLayoutOrientationVertical;
    _accessNotice.alignment = NSLayoutAttributeLeading;
    _accessNotice.spacing = kNoticeSpacing;
    [self.view addSubview:_accessNotice];

    _listBottom = [_scrollView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor constant:-kContentPadding];
    _noticeBottom = [_accessNotice.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor
                                                              constant:-(kNoticePadding + kContentPadding)];
    [NSLayoutConstraint activateConstraints:@[
        [_accessNotice.topAnchor constraintEqualToAnchor:_scrollView.bottomAnchor constant:kNoticePadding],
        [_accessNotice.leftAnchor constraintEqualToAnchor:self.view.leftAnchor constant:textInset],
        [_accessNotice.widthAnchor constraintEqualToConstant:textWidth],
    ]];
}

/// Makes room for the notice only while it has something to say.
- (void)updateAccessNotice {
    self.accessNotice.hidden = !self.accessDenied;
    self.listBottom.active = NO;
    self.noticeBottom.active = NO;
    (self.accessDenied ? self.noticeBottom : self.listBottom).active = YES;
}

- (LWAirPlayTableView *)newDestinationTable {
    let table = LWAirPlayTableView.new;
    table.headerView = nil;
    table.rowHeight = kRowHeight;
    table.backgroundColor = NSColor.clearColor;
    table.style = NSTableViewStylePlain;
    table.focusRingType = NSFocusRingTypeNone;
    table.selectionHighlightStyle = NSTableViewSelectionHighlightStyleNone;
    table.dataSource = self;
    table.delegate = self;
    table.target = self;
    table.action = @selector(rowClicked:);

    let column = [[NSTableColumn alloc] initWithIdentifier:@"destination"];
    column.resizingMask = NSTableColumnAutoresizingMask;
    [table addTableColumn:column];
    return table;
}

- (void)animateGroupFooterEntrance {
    [self animateGroupFooterAppearing:YES];
}

// MARK: - Auto Layout

- (void)setupConstraints {
    _listHeight = [self.scrollView.heightAnchor constraintEqualToConstant:0];

    [NSLayoutConstraint activateConstraints:@[
        [self.scrollView.widthAnchor constraintEqualToConstant:kContentWidth],
        _listHeight,
    ]];
}

// The header owns This Mac; up to eight compact speakers fit in the list below it.
- (void)updateListHeight {
    let selected = [self selectedReceiverCountInBrowser];
    let wanted = (CGFloat)(self.receivers.count - selected) * kRowHeight
               + (CGFloat)selected * kSpeakerVolumeRowHeight;
    self.listHeight.constant = self.receivers.count > kMaximumVisibleSpeakers
                             ? MIN(wanted, kMaximumVisibleSpeakers * kRowHeight) : wanted;
}

// MARK: - NSTableViewDataSource

- (NSInteger)numberOfRowsInTableView:(NSTableView *)tableView {
    return tableView == self.macTableView ? 1 : (NSInteger)self.receivers.count;
}

- (NSInteger)displayRow:(NSInteger)row inTableView:(NSTableView *)tableView {
    return tableView == self.macTableView ? LWAirPlayRowThisMac : row + kFirstReceiverRow;
}

// MARK: - NSTableViewDelegate

- (CGFloat)tableView:(NSTableView *)tableView heightOfRow:(NSInteger)row {
    row = [self displayRow:row inTableView:tableView];
    return row >= kFirstReceiverRow && [self isChosenRow:row] ? kSpeakerVolumeRowHeight : kRowHeight;
}

- (NSTableRowView *)tableView:(NSTableView *)tableView rowViewForRow:(NSInteger)row {
    let rowView = LWAirPlayRowView.new;
    rowView.marksHover = YES;

    // Taken from the list rather than waited for, so a row built under a still pointer, which is
    // every row each time a speaker appears, comes out marked straight away.
    rowView.hovered = row == ((LWAirPlayTableView *)tableView).hoveredRow;

    return rowView;
}

- (NSView *)tableView:(NSTableView *)tableView viewForTableColumn:(NSTableColumn *)column row:(NSInteger)row {
    row = [self displayRow:row inTableView:tableView];
    let receiver = [self receiverForRow:row];
    let chosen = [self isChosenRow:row];

    let cell = NSTableCellView.new;

    let deviceImage = row == LWAirPlayRowThisMac ? NSImage.currentDeviceImage : nil;
    let symbol = [NSImageView imageViewWithImage:deviceImage ?: [self symbolForRow:row]];
    symbol.translatesAutoresizingMaskIntoConstraints = NO;
    symbol.imageScaling = NSImageScaleProportionallyUpOrDown;

    // The Mac image is the system's picture of this model. Speaker symbols follow the row colour.
    if (!deviceImage) symbol.contentTintColor = NSColor.secondaryLabelColor;
    [cell addSubview:symbol];

    let name = receiver ? receiver.name : NSLocalizedString(@"This Mac", @"AirPlay destination");
    let label = [NSTextField labelWithString:name];
    label.translatesAutoresizingMaskIntoConstraints = NO;
    label.lineBreakMode = NSLineBreakByTruncatingTail;
    label.font = [NSFont fontWithName:NSFont.playableRegularFontName size:kRowFontSize] ?: [NSFont systemFontOfSize:kRowFontSize];
    label.textColor = (receiver || chosen) ? NSColor.labelColor : NSColor.secondaryLabelColor;
    [cell addSubview:label];

    // What the thing actually is, under the name somebody gave it. "Büro" says where the sound goes
    // and nothing about what is standing there.
    let product = [self productNameForRow:row];
    NSTextField *subtitle = nil;
    if (product) {
        subtitle = [NSTextField labelWithString:product];
        subtitle.translatesAutoresizingMaskIntoConstraints = NO;
        subtitle.lineBreakMode = NSLineBreakByTruncatingTail;
        subtitle.font = [NSFont fontWithName:NSFont.playableRegularFontName size:kRowSubtitleFontSize]
                        ?: [NSFont systemFontOfSize:kRowSubtitleFontSize];
        subtitle.textColor = NSColor.secondaryLabelColor;
        subtitle.alphaValue = kRowSubtitleOpacity;
        [cell addSubview:subtitle];
    }

    // The native checkbox reports the confirmed destination. A connection in progress gets a
    // spinner in its place, so the box only becomes checked after the request succeeds.
    NSView *status = nil;
    let connecting = receiver && [self.pendingReceiverIdentifier isEqualToString:receiver.identifier];
    if (connecting) {
        let spinner = NSProgressIndicator.new;
        spinner.style = NSProgressIndicatorStyleSpinning;
        spinner.controlSize = NSControlSizeSmall;
        spinner.indeterminate = YES;
        spinner.translatesAutoresizingMaskIntoConstraints = NO;
        spinner.accessibilityLabel = NSLocalizedString(@"Connecting", @"AirPlay destination");
        [spinner startAnimation:nil];
        status = spinner;
    } else {
        let toggle = [NSButton checkboxWithTitle:@"" target:self action:@selector(destinationCheckboxClicked:)];
        toggle.state = chosen ? NSControlStateValueOn : NSControlStateValueOff;
        toggle.focusRingType = NSFocusRingTypeNone;
        toggle.accessibilityLabel = name;
        toggle.tag = receiver ? 1 : 0;
        toggle.identifier = receiver.identifier;
        status = toggle;
    }
    status.translatesAutoresizingMaskIntoConstraints = NO;
    [cell addSubview:status];

    cell.textField = label;
    cell.imageView = symbol;

    // The two lines as one block, so the pair is centred on the row rather than each line on its
    // own. Without it a row with a subtitle and one without do not line up, because the name would
    // sit wherever what is under it left room.
    let text = NSLayoutGuide.new;
    [cell addLayoutGuide:text];

    NSMutableArray<NSLayoutConstraint *> *layout = [@[
        [symbol.centerXAnchor constraintEqualToAnchor:cell.leftAnchor constant:kRowInset + kRowSymbolWidth / 2.0],
        [symbol.centerYAnchor constraintEqualToAnchor:cell.centerYAnchor],
        [symbol.widthAnchor constraintEqualToConstant:deviceImage ? 44.0 : kRowSymbolWidth],
        // Held to a square, so the row's height is decided here rather than by whichever symbol
        // happens to be the tallest.
        [symbol.heightAnchor constraintEqualToConstant:deviceImage ? 44.0 : kRowSymbolWidth],

        [label.leftAnchor constraintEqualToAnchor:cell.leftAnchor
                                          constant:kRowInset + kRowSymbolWidth + kRowSpacing
                                                 + (row == LWAirPlayRowThisMac ? kContentPadding : 0.0)],

        [text.topAnchor constraintEqualToAnchor:label.topAnchor],

        [status.leftAnchor constraintGreaterThanOrEqualToAnchor:label.rightAnchor constant:kRowSpacing],
        [status.centerXAnchor constraintEqualToAnchor:cell.rightAnchor
                                            constant:-kStatusCenterInset
                                                   - (row == LWAirPlayRowThisMac ? kContentPadding : 0.0)],
        [status.centerYAnchor constraintEqualToAnchor:text.centerYAnchor],
        [status.widthAnchor constraintEqualToConstant:connecting ? kSpinnerSize : kRowToggleSize],
        [status.heightAnchor constraintEqualToConstant:connecting ? kSpinnerSize : kRowToggleSize],
    ] mutableCopy];

    if (subtitle) {
        [layout addObjectsFromArray:@[
            [subtitle.leftAnchor constraintEqualToAnchor:label.leftAnchor],
            [subtitle.topAnchor constraintEqualToAnchor:label.bottomAnchor constant:kRowSubtitleGap],
            [subtitle.rightAnchor constraintLessThanOrEqualToAnchor:status.leftAnchor constant:-kRowSpacing],
            [text.bottomAnchor constraintEqualToAnchor:subtitle.bottomAnchor],
        ]];
    }
    else {
        [layout addObject:[text.bottomAnchor constraintEqualToAnchor:label.bottomAnchor]];
    }

    if (chosen && receiver) {
        let percentage = [self newVolumeLabel];
        let slider = [self volumeSliderForIdentifier:receiver.identifier label:percentage];
        let quiet = [self newVolumeSymbol:@"speaker.fill"];
        let loud = [self newVolumeSymbol:@"speaker.wave.3.fill"];
        slider.identifier = @"speakerVolumeControl";
        quiet.identifier = @"speakerVolumeControl";
        loud.identifier = @"speakerVolumeControl";
        percentage.identifier = @"speakerVolumeControl";
        [cell addSubview:slider];
        [cell addSubview:quiet];
        [cell addSubview:loud];
        [cell addSubview:percentage];
        self.visibleSpeakerSliders[receiver.identifier] = slider;
        self.visibleSpeakerVolumeLabels[receiver.identifier] = percentage;
        [layout addObjectsFromArray:@[
            [text.topAnchor constraintEqualToAnchor:cell.topAnchor constant:kRowInset],
            [quiet.leftAnchor constraintEqualToAnchor:label.leftAnchor],
            [quiet.centerYAnchor constraintEqualToAnchor:slider.centerYAnchor],
            [quiet.widthAnchor constraintEqualToConstant:18.0],
            [slider.leftAnchor constraintEqualToAnchor:quiet.rightAnchor constant:kVolumeControlSpacing],
            [slider.rightAnchor constraintEqualToAnchor:loud.leftAnchor constant:-kVolumeControlSpacing],
            [loud.centerYAnchor constraintEqualToAnchor:slider.centerYAnchor],
            [loud.widthAnchor constraintEqualToConstant:18.0],
            [loud.rightAnchor constraintEqualToAnchor:percentage.leftAnchor constant:-kVolumeControlSpacing],
            [slider.topAnchor constraintEqualToAnchor:text.bottomAnchor constant:5.0],
            [slider.bottomAnchor constraintLessThanOrEqualToAnchor:cell.bottomAnchor constant:-kRowInset],
            [percentage.rightAnchor constraintEqualToAnchor:cell.rightAnchor constant:-kRowInset],
            [percentage.centerYAnchor constraintEqualToAnchor:slider.centerYAnchor],
            [percentage.widthAnchor constraintEqualToConstant:42.0],
        ]];
    } else {
        [layout addObject:[text.centerYAnchor constraintEqualToAnchor:cell.centerYAnchor]];
    }

    [NSLayoutConstraint activateConstraints:layout];

    return cell;
}

- (NSView *)groupVolumeRow {
    let row = NSView.new;
    let title = [NSTextField labelWithString:NSLocalizedString(@"Group volume", @"AirPlay volume")];
    title.translatesAutoresizingMaskIntoConstraints = NO;
    title.font = [NSFont fontWithName:NSFont.playableRegularFontName size:kRowSubtitleFontSize]
              ?: [NSFont systemFontOfSize:kRowSubtitleFontSize];
    title.textColor = NSColor.secondaryLabelColor;

    let percentage = [self newVolumeLabel];
    let slider = [self volumeSliderForIdentifier:nil label:percentage];
    let quiet = [self newVolumeSymbol:@"speaker.fill"];
    let loud = [self newVolumeSymbol:@"speaker.wave.3.fill"];
    self.visibleGroupSlider = slider;
    self.visibleGroupVolumeLabel = percentage;
    [row addSubview:title];
    [row addSubview:slider];
    [row addSubview:quiet];
    [row addSubview:loud];
    [row addSubview:percentage];

    [NSLayoutConstraint activateConstraints:@[
        [title.leftAnchor constraintEqualToAnchor:row.leftAnchor constant:kRowInset + kRowSymbolWidth + kRowSpacing],
        [title.topAnchor constraintEqualToAnchor:row.topAnchor constant:kRowInset],
        [quiet.leftAnchor constraintEqualToAnchor:title.leftAnchor],
        [quiet.centerYAnchor constraintEqualToAnchor:slider.centerYAnchor],
        [quiet.widthAnchor constraintEqualToConstant:18.0],
        [slider.leftAnchor constraintEqualToAnchor:quiet.rightAnchor constant:kVolumeControlSpacing],
        [slider.topAnchor constraintEqualToAnchor:title.bottomAnchor constant:4.0],
        [slider.rightAnchor constraintEqualToAnchor:loud.leftAnchor constant:-kVolumeControlSpacing],
        [loud.centerYAnchor constraintEqualToAnchor:slider.centerYAnchor],
        [loud.widthAnchor constraintEqualToConstant:18.0],
        [loud.rightAnchor constraintEqualToAnchor:percentage.leftAnchor constant:-kVolumeControlSpacing],
        [slider.bottomAnchor constraintLessThanOrEqualToAnchor:row.bottomAnchor constant:-kRowInset],
        [percentage.rightAnchor constraintEqualToAnchor:row.rightAnchor constant:-kRowInset],
        [percentage.centerYAnchor constraintEqualToAnchor:slider.centerYAnchor],
        [percentage.widthAnchor constraintEqualToConstant:42.0],
    ]];
    return row;
}

- (NSImageView *)newVolumeSymbol:(NSString *)name {
    let image = [NSImage imageWithSystemSymbolName:name accessibilityDescription:nil];
    let configuration = [NSImageSymbolConfiguration configurationWithPointSize:12.0 weight:NSFontWeightRegular];
    let view = [NSImageView imageViewWithImage:[image imageWithSymbolConfiguration:configuration]];
    view.translatesAutoresizingMaskIntoConstraints = NO;
    view.contentTintColor = NSColor.secondaryLabelColor;
    return view;
}

- (NSTextField *)newVolumeLabel {
    let label = [NSTextField labelWithString:@"—"];
    label.translatesAutoresizingMaskIntoConstraints = NO;
    label.alignment = NSTextAlignmentRight;
    label.textColor = NSColor.secondaryLabelColor;
    label.font = [NSFont monospacedDigitSystemFontOfSize:NSFont.smallSystemFontSize
                                                 weight:NSFontWeightRegular];
    return label;
}

- (LWPlayerVolumeSlider *)volumeSliderForIdentifier:(NSString *)identifier label:(NSTextField *)label {
    let slider = LWPlayerVolumeSlider.new;
    slider.controlSize = NSControlSizeSmall;
    slider.focusRingType = NSFocusRingTypeNone;
    slider.minValue = 0.0;
    slider.maxValue = 1.0;
    slider.continuous = YES;
    slider.deliversActionsImmediately = YES;
    slider.accessibilityLabel = identifier ? NSLocalizedString(@"Speaker volume", @"AirPlay volume")
                                           : NSLocalizedString(@"Group volume", @"AirPlay volume");
    let target = identifier ?: kGroupVolumeRequestKey;
    [self displayVolume:self.requestedVolumes[target] ?: (identifier ? self.speakerVolumes[identifier] : self.groupVolume)
               onSlider:slider label:label];

    @weakify(self);
    slider.actionHandler = ^(LWPlayerVolumeSlider *changed) {
        @strongify(self);
        if (!self) return;
        let level = changed.floatValue;
        label.stringValue = [NSString stringWithFormat:@"%.0f%%", roundf(level * 100.0f)];
        [self requestVolume:level forIdentifier:identifier];
    };
    return slider;
}

- (void)requestVolume:(float)volume forIdentifier:(NSString *)identifier {
    let target = identifier ?: kGroupVolumeRequestKey;
    self.requestedVolumes[target] = @(volume);
    self.volumeRequestSequences[target] = @(++self.nextVolumeRequestSequence);
    if (![self.volumeRequestsInFlight containsObject:target]) [self sendRequestedVolumeForTarget:target];
}

- (void)sendRequestedVolumeForTarget:(NSString *)target {
    let requested = self.requestedVolumes[target];
    if (!requested) return;
    let sequence = self.volumeRequestSequences[target];
    let identifier = target == kGroupVolumeRequestKey ? nil : target;
    if (!self.volumeChangeHandler) {
        [self.requestedVolumes removeObjectForKey:target];
        [self.volumeRequestSequences removeObjectForKey:target];
        [self displayConfirmedVolumeForTarget:target];
        return;
    }

    [self.volumeRequestsInFlight addObject:target];
    @weakify(self);
    self.volumeChangeHandler(identifier, requested.floatValue, ^(NSError *error) {
        @strongify(self);
        if (!self) return;
        let latest = self.requestedVolumes[target];
        [self.volumeRequestsInFlight removeObject:target];
        if (latest && ![self.volumeRequestSequences[target] isEqualToNumber:sequence]) {
            [self sendRequestedVolumeForTarget:target];
        } else {
            [self.requestedVolumes removeObjectForKey:target];
            [self.volumeRequestSequences removeObjectForKey:target];
            [self displayConfirmedVolumeForTarget:target];
        }
    });
}

- (void)displayConfirmedVolumeForTarget:(NSString *)target {
    if (target == kGroupVolumeRequestKey) {
        [self displayVolume:self.groupVolume onSlider:self.visibleGroupSlider label:self.visibleGroupVolumeLabel];
    } else {
        [self displayVolume:self.speakerVolumes[target]
                   onSlider:self.visibleSpeakerSliders[target]
                      label:self.visibleSpeakerVolumeLabels[target]];
    }
}

- (void)displayVolume:(NSNumber *)volume onSlider:(LWPlayerVolumeSlider *)slider label:(NSTextField *)label {
    if (!slider || !label) return;
    slider.enabled = volume != nil;
    slider.floatValue = volume ? volume.floatValue : 0.0f;
    label.stringValue = volume ? [NSString stringWithFormat:@"%.0f%%", roundf(volume.floatValue * 100.0f)]
                               : @"—";
}

// MARK: - Actions

- (void)settingsClicked:(NSButton *)sender {
    if (self.settingsHandler) self.settingsHandler();
}

- (void)rowClicked:(NSTableView *)sender {
    let clickedRow = sender.clickedRow;
    if (self.changePending || clickedRow < 0) return;
    let row = [self displayRow:clickedRow inTableView:sender];
    let receiver = [self receiverForRow:row];
    if (row >= kFirstReceiverRow && !receiver) return;
    [self requestSelectionForReceiver:receiver];
}

- (void)destinationCheckboxClicked:(NSButton *)sender {
    if (self.changePending) return;
    LWAirPlayReceiver *receiver = nil;
    if (sender.tag != 0) {
        for (LWAirPlayReceiver *candidate in self.receivers) {
            if ([candidate.identifier isEqualToString:sender.identifier]) {
                receiver = candidate;
                break;
            }
        }
        if (!receiver) return;
    }
    [self requestSelectionForReceiver:receiver];
}

- (void)requestSelectionForReceiver:(LWAirPlayReceiver *)receiver {
    if (self.changePending || (!receiver && self.chosenReceivers.count == 0)) return;
    let requested = [self beginSelectionChangeForReceiver:receiver];

    if (self.receiversChangeHandler) {
        self.receiversChangeHandler(requested);
    } else {
        self.changePending = NO;
        self.pendingReceiverIdentifier = nil;
        [self reloadRows];
    }
}

- (NSArray<LWAirPlayReceiver *> *)beginSelectionChangeForReceiver:(LWAirPlayReceiver *)receiver {
    self.changePending = YES;
    self.pendingReceiverIdentifier = receiver.identifier;
    [self reloadRows];
    return [self selectionAfterTogglingReceiver:receiver];
}

- (NSArray<LWAirPlayReceiver *> *)selectionAfterTogglingReceiver:(LWAirPlayReceiver *)receiver {
    if (!receiver) return @[];

    NSMutableArray<LWAirPlayReceiver *> *next = [self.chosenReceivers mutableCopy];
    let index = [next indexOfObject:receiver];
    if (index == NSNotFound) [next addObject:receiver];
    else [next removeObjectAtIndex:index];
    return next;
}

// MARK: - Private

- (void)adoptReceivers:(NSArray<LWAirPlayReceiver *> *)receivers {
    NSMutableArray<LWAirPlayReceiver *> *visible = [receivers mutableCopy];
    for (LWAirPlayReceiver *chosen in self.chosenReceivers) {
        if (![visible containsObject:chosen]) [visible addObject:chosen];
    }
    self.receivers = visible;

    [self reloadRows];
    [self updateListHeight];
}

/// Only receiver rows carry a network destination.
- (nullable LWAirPlayReceiver *)receiverForRow:(NSInteger)row {
    if (row < kFirstReceiverRow) return nil;

    let index = (NSUInteger)(row - kFirstReceiverRow);

    return index < self.receivers.count ? self.receivers[index] : nil;
}

- (NSUInteger)selectedReceiverCountInBrowser {
    NSUInteger count = 0;
    for (LWAirPlayReceiver *receiver in self.receivers) {
        if ([self.chosenReceivers containsObject:receiver]) count++;
    }
    return count;
}

- (BOOL)isChosenRow:(NSInteger)row {
    if (row == LWAirPlayRowThisMac) return self.chosenReceivers.count == 0;

    return [self.chosenReceivers containsObject:[self receiverForRow:row]];
}

/**
 This machine's model identifier, such as `Mac16,11`.

 The one thing in this list that is not a receiver, so it does not arrive with a
 service record and has to be asked for here. The library turns it into a name
 and a symbol exactly as it does for a receiver.
 */
+ (NSString *)modelIdentifierOfThisMac {
    size_t length = 0;
    if (sysctlbyname("hw.model", NULL, &length, NULL, 0) != 0 || length == 0) {
        return @"";
    }

    char model[length];
    if (sysctlbyname("hw.model", model, &length, NULL, 0) != 0) {
        return @"";
    }

    return @(model);
}

/// What the library says to draw for a row, as a symbol set to the row's size.
- (NSImage *)symbolForRow:(NSInteger)row {
    let receiver = [self receiverForRow:row];
    let name = receiver ? receiver.symbolName
             : [LWAirPlayReceiver symbolNameForManufacturer:@"" model:[self.class modelIdentifierOfThisMac]];
    let symbol = [NSImage imageWithSystemSymbolName:name accessibilityDescription:nil];
    let size = [NSImageSymbolConfiguration configurationWithPointSize:kRowSymbolPointSize
                                                              weight:NSFontWeightRegular];

    return [symbol imageWithSymbolConfiguration:size];
}

/// What the row says under the name: the product, such as "Sonos One".
- (nullable NSString *)productNameForRow:(NSInteger)row {
    let receiver = [self receiverForRow:row];
    return receiver ? [receiver productNameFromResolvedNames:self.productNames]
                    : [LWAirPlayReceiver productNameForManufacturer:@"" model:[self.class modelIdentifierOfThisMac]];
}

@end
