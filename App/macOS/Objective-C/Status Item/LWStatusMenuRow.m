//
//  Created by Frank Gregor on 18/09/2026.
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWStatusMenuRow.h"
#import "LWStatusMenuCard.h"
#import "LWChannel.h"

#import "NSFont+Playable.h"
#import "NSImage+Playable.h"
#import "NSImageView+Playable.h"
#import "NSString+Playable.h"
#import "NSTextField+Tools.h"

// Stated as macros, because the cover below is worked out from the two of them and a constant cannot be
// built from another constant in C.
#define kChannelRowHeight 44.0

// What a row keeps between its edge and what it shows. The highlight reaches the row's edge, so this is
// also the distance the highlight stands clear of the text.
#define kRowPadding 6.0

const CGFloat kLWStatusMenuChannelRowHeight = kChannelRowHeight;
const CGFloat kLWStatusMenuActionRowHeight  = 28.0;

// The gap between the cover and the wording beside it, and between that wording and the figure on the
// right.
static const CGFloat kRowSpacing = 8.0;

// The cover in a row, which is as tall as the row leaves it.
static const CGFloat kCoverEdgeLength = kChannelRowHeight - (2 * kRowPadding);

// The mark beside the listener figure, drawn at the size the wording beside it is set in.
static const CGFloat kListenerSymbolPointSize = 10.0;

// How much of the selected wording the quieter lines keep whilst a row is marked. They are still the
// quieter lines, and dropping them to the secondary colour over the accent makes them unreadable.
static const CGFloat kSecondaryOnSelectionAlpha = 0.8;

// The sizes come from the menu the panel hangs off, through LWStatusMenuFontSize().


// MARK: - LWStatusMenuRow

@interface LWStatusMenuRow ()
@property (nonatomic, assign, getter=isHighlighted) BOOL highlighted;
@end

@implementation LWStatusMenuRow

- (instancetype)init {
    self = [super initWithFrame:NSZeroRect];
    if (!self) return nil;

    self.translatesAutoresizingMaskIntoConstraints = NO;
    self.wantsLayer = YES;

    return self;
}

// MARK: - NSView

// Tracked over whatever the row currently covers rather than over a rectangle measured now. The panel
// is built before it is laid out, so a rectangle taken here would be nothing at all.
//
// Active always, not only in the key window: the panel hangs off the menu bar and is usually open
// whilst another application is in front, which is the whole point of it.
- (void)updateTrackingAreas {
    [super updateTrackingAreas];

    for (NSTrackingArea *theArea in self.trackingAreas) {
        [self removeTrackingArea:theArea];
    }

    [self addTrackingArea:[[NSTrackingArea alloc] initWithRect:NSZeroRect
                                                      options:(NSTrackingActiveAlways | NSTrackingMouseEnteredAndExited | NSTrackingInVisibleRect)
                                                        owner:self
                                                     userInfo:nil]];
}

// The panel never takes the keyboard and never brings Playable to the front, so the first click on it is
// the click that has to act. Left alone, AppKit would spend it on making the window current.
- (BOOL)acceptsFirstMouse:(NSEvent *)event {
    return YES;
}

// Claimed here so the release that follows arrives at this row. A view that lets the press pass sees no
// release either.
- (void)mouseDown:(NSEvent *)event {
}

- (void)mouseEntered:(NSEvent *)event {
    self.highlighted = YES;
}

- (void)mouseExited:(NSEvent *)event {
    self.highlighted = NO;
}

- (void)mouseUp:(NSEvent *)event {
    if (self.actionHandler) {
        self.actionHandler();
    }
}

- (void)drawRect:(NSRect)dirtyRect {
    if (!self.isHighlighted) {
        return;
    }

    // The colour the system marks a chosen row in, which follows whatever accent colour is set in
    // System Settings. Rounded by the card's own corner less the distance the card holds it away from
    // that corner, so the two curves keep the same gap the whole way round.
    [NSColor.selectedContentBackgroundColor setFill];
    [[NSBezierPath bezierPathWithRoundedRect:self.bounds
                                    xRadius:kLWStatusMenuInnerCornerRadius
                                    yRadius:kLWStatusMenuInnerCornerRadius] fill];
}

// MARK: - Custom Accessors

- (void)setHighlighted:(BOOL)highlighted {
    if (_highlighted == highlighted) {
        return;
    }

    _highlighted = highlighted;
    [self setNeedsDisplay:YES];
    [self highlightingDidChange];
}

// MARK: - For subclasses

// What a row holds has to be recoloured when the fill behind it changes, and only the row knows what it
// holds.
- (void)highlightingDidChange {
}

@end


// MARK: - LWStatusMenuChannelRow

@interface LWStatusMenuChannelRow ()
@property (nonatomic, strong) LWChannel *channel;
@property (nonatomic, strong) NSImageView *coverView;
@property (nonatomic, strong) NSTextField *nameLabel;
@property (nonatomic, strong) NSTextField *creatorLabel;
@property (nonatomic, strong) NSTextField *listenerLabel;
@property (nonatomic, strong) NSImageView *listenerSymbolView;
@end

@implementation LWStatusMenuChannelRow

+ (instancetype)rowForChannel:(LWChannel *)channel {
    LWStatusMenuChannelRow *row = LWStatusMenuChannelRow.new;
    row.channel = channel;
    [row setupUI];
    [row setupNotifications];

    return row;
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
}

// MARK: - Setup

- (void)setupUI {
    let coverView = NSImageView.playableRoundedImageView;
    [coverView setCoverOfChannel:self.channel
                         drawnAt:kCoverEdgeLength
                     placeholder:NSImage.channelPlaceholder
                        animated:NO];
    self.coverView = coverView;
    [self addSubview:coverView];

    let nameLabel = LWPlainLabel.playableLabel;
    nameLabel.font = [NSFont fontWithName:NSFont.playableMediumFontName size:LWStatusMenuFontSize()];
    nameLabel.textColor = NSColor.controlTextColor;
    nameLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    nameLabel.stringValue = self.channel.name ?: @"";
    self.nameLabel = nameLabel;
    [self addSubview:nameLabel];

    let creatorLabel = LWPlainLabel.playableLabel;
    creatorLabel.font = [NSFont fontWithName:NSFont.playableRegularFontName size:LWStatusMenuSecondaryFontSize()];
    creatorLabel.textColor = NSColor.secondaryLabelColor;
    creatorLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    creatorLabel.stringValue = self.channel.creator ?: @"";
    self.creatorLabel = creatorLabel;
    [self addSubview:creatorLabel];

    // A template image tinted by the view rather than a symbol drawn in a colour, so the mark follows
    // the appearance the panel is drawn in without being built again.
    let listenerSymbol = [NSImage imageWithSystemSymbolName:kLWListenersSymbolName
                                   accessibilityDescription:NSLocalizedString(@"Listeners", @"Player symbol")];
    let symbolView = NSImageView.new;
    symbolView.translatesAutoresizingMaskIntoConstraints = NO;
    symbolView.image = [listenerSymbol imageWithSymbolConfiguration:
                        [NSImageSymbolConfiguration configurationWithPointSize:kListenerSymbolPointSize
                                                                        weight:NSFontWeightRegular]] ?: listenerSymbol;
    symbolView.image.template = YES;
    self.listenerSymbolView = symbolView;
    [self addSubview:symbolView];

    let listenerLabel = LWPlainLabel.playableLabel;
    listenerLabel.font = [NSFont fontWithName:NSFont.playableRegularFontName size:LWStatusMenuSecondaryFontSize()];
    listenerLabel.textColor = NSColor.secondaryLabelColor;
    listenerLabel.alignment = NSTextAlignmentRight;
    self.listenerLabel = listenerLabel;
    [self addSubview:listenerLabel];

    [self updateListenerCount];
    [self updateColors];

    [NSLayoutConstraint activateConstraints:@[
        [coverView.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:kRowPadding],
        [coverView.centerYAnchor constraintEqualToAnchor:self.centerYAnchor],
        [coverView.widthAnchor constraintEqualToConstant:kCoverEdgeLength],
        [coverView.heightAnchor constraintEqualToConstant:kCoverEdgeLength],

        [nameLabel.leadingAnchor constraintEqualToAnchor:coverView.trailingAnchor constant:kRowSpacing],
        [nameLabel.topAnchor constraintEqualToAnchor:coverView.topAnchor constant:-1.0],
        [nameLabel.trailingAnchor constraintLessThanOrEqualToAnchor:symbolView.leadingAnchor constant:-kRowSpacing],

        [creatorLabel.leadingAnchor constraintEqualToAnchor:nameLabel.leadingAnchor],
        [creatorLabel.bottomAnchor constraintEqualToAnchor:coverView.bottomAnchor constant:1.0],
        [creatorLabel.trailingAnchor constraintLessThanOrEqualToAnchor:symbolView.leadingAnchor constant:-kRowSpacing],

        [symbolView.trailingAnchor constraintEqualToAnchor:listenerLabel.leadingAnchor constant:-4.0],
        [symbolView.centerYAnchor constraintEqualToAnchor:self.centerYAnchor],

        [listenerLabel.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-kRowPadding],
        [listenerLabel.centerYAnchor constraintEqualToAnchor:self.centerYAnchor],
    ]];

    // The wording gives way before the figure does, because a name can be any length whilst a listener
    // count is three characters and is the reason the row is read at all.
    [nameLabel setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
    [creatorLabel setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
    [listenerLabel setContentCompressionResistancePriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationHorizontal];
}

- (void)setupNotifications {
    [NSNotificationCenter.defaultCenter addObserver:self
                                           selector:@selector(handleListenerCountUpdatedNotification:)
                                               name:LWPushNotificationChannelListenerCountUpdated
                                             object:nil];
}

// MARK: - Notifications

// Nothing is fetched. The manager has already put the figure into the channel by the time this arrives,
// exactly as it does for the grid, so the label is written again and that is all.
- (void)handleListenerCountUpdatedNotification:(NSNotification *)note {
    if (![self.channel memberWithId:note.userInfo[kUserInfoChannelIdKey]]) {
        return;
    }

    [self updateListenerCount];
}

// MARK: - Custom Accessors

- (void)setPlaying:(BOOL)playing {
    if (_playing == playing) {
        return;
    }

    _playing = playing;
    [self updateColors];
}

- (void)highlightingDidChange {
    [self updateColors];
}

// MARK: - Private

// A marked row is filled with the accent colour, so everything on it takes the colour the system writes
// on that fill. The mark a podcast carries whilst it is playing gives way to it: the accent name would
// disappear into the accent fill, and a row under the pointer is being looked at rather than listened
// for.
- (void)updateColors {
    let highlighted = self.isHighlighted;

    self.nameLabel.textColor = (highlighted
                                ? NSColor.selectedMenuItemTextColor
                                : (self.isPlaying ? NSColor.controlAccentColor : NSColor.controlTextColor));

    let quieter = (highlighted
                   ? [NSColor.selectedMenuItemTextColor colorWithAlphaComponent:kSecondaryOnSelectionAlpha]
                   : NSColor.secondaryLabelColor);
    self.creatorLabel.textColor = quieter;
    self.listenerLabel.textColor = quieter;
    self.listenerSymbolView.contentTintColor = quieter;
}

- (void)updateListenerCount {
    self.listenerLabel.stringValue = [NSString stringWithFormat:@"%li", (long)self.channel.listenerCount];
}

@end


// MARK: - LWStatusMenuActionRow

@interface LWStatusMenuActionRow ()
@property (nonatomic, strong) NSTextField *titleLabel;
@end

@implementation LWStatusMenuActionRow

- (void)highlightingDidChange {
    self.titleLabel.textColor = (self.isHighlighted ? NSColor.selectedMenuItemTextColor : NSColor.controlTextColor);
}

+ (instancetype)rowWithTitle:(NSString *)title {
    LWStatusMenuActionRow *row = LWStatusMenuActionRow.new;
    [row setupUIWithTitle:title];

    return row;
}

- (void)setupUIWithTitle:(NSString *)title {
    let titleLabel = LWPlainLabel.playableLabel;
    titleLabel.font = [NSFont fontWithName:NSFont.playableRegularFontName size:LWStatusMenuFontSize()];
    titleLabel.textColor = NSColor.controlTextColor;
    titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    titleLabel.stringValue = title;
    self.titleLabel = titleLabel;
    [self addSubview:titleLabel];

    [NSLayoutConstraint activateConstraints:@[
        [titleLabel.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:kRowPadding],
        [titleLabel.trailingAnchor constraintLessThanOrEqualToAnchor:self.trailingAnchor constant:-kRowPadding],
        [titleLabel.centerYAnchor constraintEqualToAnchor:self.centerYAnchor],
    ]];
}

@end
