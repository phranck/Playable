//
//  Created by Frank Gregor on 20/03/2017.
//  Copyright © 2017 LAYERED. All rights reserved.
//

@import Carbon;

#import "NSView+Playable.h"
#import "LWChannelGridItemDetailView.h"
#import "LWChannelGridItem.h"
#import "LWChannel.h"
#import "LWChannel+PodcastText.h"
#import "LWChannelGridFlowLayout.h"

#import "NSButton+Tools.h"
#import "NSColor+Playable.h"
#import "NSFont+Playable.h"
#import "NSImage+Playable.h"
#import "NSImage+Tools.h"
#import "NSImageView+Playable.h"
#import "NSTextField+Tools.h"


static const CGFloat kLWChannelGridItemArrowHeight = 11.0;
static const CGFloat kLWChannelGridItemArrowWidth = 42.0;
static const CGFloat kLWDetailIconEdgeLength = 24.0;



@interface LWChannelGridItemDetailView ()
@property (nullable, nonatomic, weak) LWChannel *shownLeader;
@property (nonatomic, strong) NSView *contentClip;
@property (nonatomic, strong) NSView *container;
@property (nonatomic, readonly) NSEdgeInsets containerEdgeInset;
@property (nonatomic, readonly) CGFloat containerHeight;
@property (nonatomic, readonly) NSSize arrowSize;

@property (nonatomic, strong) NSImageView *coverart;
@property (nonatomic, strong) NSTextField *title;
@property (nonatomic, strong) NSTextField *author;
@property (nonatomic, strong) NSTextField *channelDescriptionLabel;
@property (nonatomic, strong) NSButton *websiteButton;
@property (nonatomic, strong) NSButton *twitterButton;
@property (nonatomic, strong) NSButton *chatButton;
@property (nullable, nonatomic, copy) NSString *shownActivityDay;
@property (nullable, nonatomic, strong) NSImageView *lastActivityIcon;
@property (nullable, nonatomic, strong) NSTextField *lastActivity;
@property (nonatomic, readonly) CGFloat imageEdgeLength;
@end

@implementation LWChannelGridItemDetailView

- (BOOL)performKeyEquivalent:(NSEvent *)event {
    if (event.keyCode == kVK_Escape) {
        if ([self.delegate respondsToSelector:@selector(gridItemDetailViewShouldClose:)]) {
            [self.delegate gridItemDetailViewShouldClose:self];
        }
        return YES;
    }

    return [super performKeyEquivalent:event];
}

- (void)dealloc {
    LWLogInfo(@"dealloc");

    [self unbind:LWSelectedItemFrameKeyPath];

    _channel = nil;
}

- (void)prepareForReuse {
    [super prepareForReuse];

    // LWChannelGridViewController binds this view to the layout every time it hands one out, and the
    // binding keeps the layout observing a view that is on its way back into the reuse pool.
    [self unbind:LWSelectedItemFrameKeyPath];
    [self removeContents];

    self.delegate = nil;
    self.selectedItemFrame = NSZeroRect;
}

/// Takes out everything `setupUI` builds, so it can be built for another podcast or another text.
- (void)removeContents {
    [self.coverart removeFromSuperview];
    self.coverart = nil;

    [self.title removeFromSuperview];
    self.title = nil;

    [self.author removeFromSuperview];
    self.author = nil;

    [self.channelDescriptionLabel removeFromSuperview];
    self.channelDescriptionLabel = nil;

    [self.websiteButton removeFromSuperview];
    self.websiteButton = nil;

    [self.twitterButton removeFromSuperview];
    self.twitterButton = nil;

    [self.chatButton removeFromSuperview];
    self.chatButton = nil;

    [self.lastActivityIcon removeFromSuperview];
    self.lastActivityIcon = nil;

    [self.lastActivity removeFromSuperview];
    self.lastActivity = nil;

    [self.container removeFromSuperview];
    self.container = nil;

    [self.contentClip removeFromSuperview];
    self.contentClip = nil;
}

- (void)setupUI {
    @weakify(self);

    // The layout animates this view's height between zero and kDetailViewExpandedHeight whilst its
    // top edge stays put under the selected row. The contents keep their full height and ride the
    // bottom edge, so everything above the top edge has to be cut off rather than drawn over the row.
    self.layer.masksToBounds = YES;

    // Cut off at the arrow's base rather than at its tip. The strip above that line holds nothing but
    // the arrow, so anything shown there stands outside the shape the panel draws.
    let contentClip = NSView.new;
    contentClip.translatesAutoresizingMaskIntoConstraints = NO;
    contentClip.clipsToBounds = YES;
    self.contentClip = contentClip;
    [self addSubview:self.contentClip];

    let container = NSView.new;
    container.translatesAutoresizingMaskIntoConstraints = NO;
    self.container = container;
    [self.contentClip addSubview:self.container];


    self.coverart = NSImageView.playableRoundedImageView;
    [self.container addSubview:self.coverart];

    [self.coverart setCoverOfChannel:self.channel
                             drawnAt:self.imageEdgeLength
                         placeholder:NSImage.channelPlaceholder
                            animated:NO];


    let title = [self defaultTextField];
    title.font = [NSFont fontWithName:NSFont.playableBoldFontName size:26.0];
    title.textColor = NSColor.labelColor;
    title.stringValue = self.channel.name;
    title.lineBreakMode = NSLineBreakByTruncatingMiddle;
    [title sizeToFit];
    self.title = title;
    [self.container addSubview:self.title];


    if (self.channel.creator && ![self.channel.creator isEqual:[NSNull null]]) {
        let author = [self defaultTextField];
        author.font = [NSFont fontWithName:NSFont.playableRegularFontName size:13.0];
        author.textColor = NSColor.disabledControlTextColor;
        author.stringValue = [self.channel.creator copy];
        author.cell.wraps = YES;
        author.lineBreakMode = NSLineBreakByTruncatingTail;
        [author sizeToFit];
        self.author = author;
        [self.container addSubview:self.author];
    }


    if (self.channel.channelDescription) {
        let channelDescriptionLabel = [self defaultTextField];
        channelDescriptionLabel.font = [NSFont fontWithName:NSFont.playableRegularFontName size:16.0];
        channelDescriptionLabel.textColor = NSColor.labelColor;
        channelDescriptionLabel.stringValue = [self.channel.channelDescription copy];
        channelDescriptionLabel.usesSingleLineMode = NO;
        channelDescriptionLabel.maximumNumberOfLines = 7;
        [channelDescriptionLabel sizeToFit];
        self.channelDescriptionLabel = channelDescriptionLabel;
        [self.container addSubview:self.channelDescriptionLabel];
    }


    if (self.channel.websiteURL) {
        let websiteButton = [self defaultButtonWithImageName:@"detail-website"];
        websiteButton.actionHandler = ^(NSButton *actionButton) {
            @strongify(self);
            [NSWorkspace.sharedWorkspace openURL:self.channel.websiteURL];
        };
        self.websiteButton = websiteButton;
        [self.container addSubview:self.websiteButton];
    }


    if (self.channel.twitterURL) {
        let twitterButton = [self defaultButtonWithImageName:@"detail-twitter"];
        twitterButton.actionHandler = ^(NSButton *actionButton) {
            @strongify(self);
            [NSWorkspace.sharedWorkspace openURL:self.channel.twitterURL];
        };
        self.twitterButton = twitterButton;
        [self.container addSubview:self.twitterButton];
    }


    if (self.channel.chatURL) {
        let chatButton = [self defaultButtonWithImageName:@"detail-chat"];
        chatButton.actionHandler = ^(NSButton *actionButton) {
            @strongify(self);
            [NSWorkspace.sharedWorkspace openURL:self.channel.chatURL];
        };
        self.chatButton = chatButton;
        [self.container addSubview:self.chatButton];
    }


    self.shownActivityDay = [self.channel lastActivityDayWithLocale:NSLocale.currentLocale];
    if (self.shownActivityDay) {
        let lastActivityIcon = [NSImageView imageViewWithImage:[NSImage imageWithSystemSymbolName:@"clock" accessibilityDescription:nil]];
        lastActivityIcon.translatesAutoresizingMaskIntoConstraints = NO;
        lastActivityIcon.symbolConfiguration = [NSImageSymbolConfiguration configurationWithPointSize:18.0 weight:NSFontWeightRegular];
        lastActivityIcon.contentTintColor = NSColor.labelColor;
        // The text beside it already says everything.
        lastActivityIcon.accessibilityElement = NO;
        self.lastActivityIcon = lastActivityIcon;
        [self.container addSubview:self.lastActivityIcon];

        let lastActivity = [self defaultTextField];
        lastActivity.font = [NSFont fontWithName:NSFont.playableRegularFontName size:13.0];
        lastActivity.textColor = NSColor.labelColor;
        lastActivity.stringValue = [NSString stringWithFormat:NSLocalizedString(@"Last activity: %@", @"Podcast details, day of the latest activity"), self.shownActivityDay];
        lastActivity.lineBreakMode = NSLineBreakByTruncatingTail;
        self.lastActivity = lastActivity;
        [self.container addSubview:self.lastActivity];
    }
}

- (void)setupConstraints {
    var constraints = NSMutableArray.new;

    // For the first frames of the animation the panel is shorter than the arrow, and the strip below
    // it has no room at all. The height gives way before the top edge does, so it stays at nothing
    // rather than going negative.
    let clipTopConstraint = [self.contentClip.topAnchor constraintEqualToAnchor:self.topAnchor
                                                                       constant:self.arrowSize.height];
    clipTopConstraint.priority = NSLayoutPriorityRequired - 1;

    [constraints addObjectsFromArray:@[
        clipTopConstraint,
        [self.contentClip.heightAnchor constraintGreaterThanOrEqualToConstant:0.0],
        [self.contentClip.leftAnchor constraintEqualToAnchor:self.leftAnchor],
        [self.contentClip.rightAnchor constraintEqualToAnchor:self.rightAnchor],
        [self.contentClip.bottomAnchor constraintEqualToAnchor:self.bottomAnchor],

        // Pinned to the bottom edge at its full height rather than stretched between both edges. The
        // bottom edge is the one the animation moves, so the contents travel with it at their proper
        // size and disappear behind the top edge instead of being squashed flat.
        [self.container.bottomAnchor constraintEqualToAnchor:self.contentClip.bottomAnchor],
        [self.container.heightAnchor constraintEqualToConstant:self.containerHeight],
        [self.container.leftAnchor constraintEqualToAnchor:self.contentClip.leftAnchor],
        [self.container.rightAnchor constraintEqualToAnchor:self.contentClip.rightAnchor],

        [self.coverart.centerYAnchor constraintEqualToAnchor:self.coverart.superview.centerYAnchor],
        [self.coverart.leftAnchor constraintEqualToAnchor:self.coverart.superview.leftAnchor constant:self.containerEdgeInset.left],
        [self.coverart.heightAnchor constraintEqualToConstant:self.imageEdgeLength],
        [self.coverart.widthAnchor constraintEqualToAnchor:self.coverart.heightAnchor],

        [self.title.topAnchor constraintEqualToAnchor:self.coverart.topAnchor],
        [self.title.leftAnchor constraintEqualToAnchor:self.coverart.rightAnchor constant:kOuterEdgeMargin],
        [self.title.rightAnchor constraintEqualToAnchor:self.title.superview.rightAnchor constant:-kOuterEdgeMargin],
        [self.title.heightAnchor constraintEqualToConstant:NSHeight(self.title.frame)],
    ]];

    var leftAnchor   = self.title.leftAnchor;
    var rightAnchor  = self.coverart.rightAnchor;
    var bottomAnchor = self.title.bottomAnchor;

    if (self.author) {
        [constraints addObjectsFromArray:@[
            [self.author.leftAnchor constraintEqualToAnchor:self.title.leftAnchor],
            [self.author.topAnchor constraintEqualToAnchor:bottomAnchor constant:-kInnerEdgeMargin/2],
            [self.author.heightAnchor constraintEqualToConstant:NSHeight(self.author.frame)],
        ]];
        bottomAnchor = self.author.bottomAnchor;
    }

    if (self.channelDescriptionLabel) {
        [constraints addObjectsFromArray:@[
            [self.channelDescriptionLabel.topAnchor constraintEqualToAnchor:bottomAnchor constant:kInnerEdgeMargin],
            [self.channelDescriptionLabel.leftAnchor constraintEqualToAnchor:leftAnchor],
            [self.channelDescriptionLabel.rightAnchor constraintEqualToAnchor:self.channelDescriptionLabel.superview.rightAnchor constant:-self.containerEdgeInset.right],
        ]];
        bottomAnchor = self.channelDescriptionLabel.bottomAnchor;
    }

    if (self.websiteButton) {
        [constraints addObjectsFromArray:@[
            [self.websiteButton.leftAnchor constraintEqualToAnchor:rightAnchor constant:kOuterEdgeMargin],
            [self.websiteButton.bottomAnchor constraintEqualToAnchor:self.coverart.bottomAnchor],
            [self.websiteButton.topAnchor constraintGreaterThanOrEqualToAnchor:bottomAnchor]
        ]];
        rightAnchor = self.websiteButton.rightAnchor;
    }

    if (self.twitterButton) {
        [constraints addObjectsFromArray:@[
            [self.twitterButton.leftAnchor constraintEqualToAnchor:rightAnchor constant:kOuterEdgeMargin],
            [self.twitterButton.bottomAnchor constraintEqualToAnchor:self.coverart.bottomAnchor],
            [self.twitterButton.topAnchor constraintGreaterThanOrEqualToAnchor:bottomAnchor]
        ]];
        rightAnchor = self.twitterButton.rightAnchor;
    }

    if (self.chatButton) {
        [constraints addObjectsFromArray:@[
            [self.chatButton.leftAnchor constraintEqualToAnchor:rightAnchor constant:kOuterEdgeMargin],
            [self.chatButton.bottomAnchor constraintEqualToAnchor:self.coverart.bottomAnchor],
            [self.chatButton.topAnchor constraintGreaterThanOrEqualToAnchor:bottomAnchor]
        ]];
        rightAnchor = self.chatButton.rightAnchor;
    }

    // The last entry of the same row, which leaves the fixed height as it is.
    if (self.lastActivity) {
        [constraints addObjectsFromArray:@[
            [self.lastActivityIcon.leftAnchor constraintEqualToAnchor:rightAnchor constant:kOuterEdgeMargin],
            [self.lastActivityIcon.bottomAnchor constraintEqualToAnchor:self.coverart.bottomAnchor],
            [self.lastActivityIcon.topAnchor constraintGreaterThanOrEqualToAnchor:bottomAnchor],
            [self.lastActivityIcon.widthAnchor constraintEqualToConstant:kLWDetailIconEdgeLength],
            [self.lastActivityIcon.heightAnchor constraintEqualToConstant:kLWDetailIconEdgeLength],
            [self.lastActivity.leftAnchor constraintEqualToAnchor:self.lastActivityIcon.rightAnchor constant:kInnerEdgeMargin],
            [self.lastActivity.centerYAnchor constraintEqualToAnchor:self.lastActivityIcon.centerYAnchor],
            [self.lastActivity.rightAnchor constraintLessThanOrEqualToAnchor:self.lastActivity.superview.rightAnchor constant:-self.containerEdgeInset.right],
        ]];
    }

    [NSLayoutConstraint activateConstraints:constraints];

    constraints = nil;
    rightAnchor = nil;
}

// MARK: - Custom Accessors

- (NSEdgeInsets)containerEdgeInset {
    let containerEdgeInset = NSEdgeInsetsMake(20.0, 20.0, 20.0, 20.0);
    return containerEdgeInset;
}

// What is left of the fully expanded view once the arrow has its strip at the top. The contents keep
// this height for the whole animation, which is what lets them slide rather than compress.
- (CGFloat)containerHeight {
    return kDetailViewExpandedHeight - self.arrowSize.height;
}

- (CGFloat)imageEdgeLength {
    let imageEdgeLength = self.containerHeight - (self.containerEdgeInset.top + self.containerEdgeInset.bottom);
    return imageEdgeLength;
}

- (NSSize)arrowSize {
    return NSMakeSize(kLWChannelGridItemArrowWidth, kLWChannelGridItemArrowHeight);
}

- (void)setChannel:(LWChannel *)channel {
    _channel = channel;
    self.shownLeader = channel.leader;

    // An open panel is written again when another registration of its podcast takes the lead.
    [self removeContents];
    [self setupUI];
    [self setupConstraints];
    [self setNeedsDisplay:YES];
}

// MARK: - Helper

- (NSTextField *)defaultTextField {
    let textField = NSTextField.playableLabel;
    textField.textColor  = NSColor.textColor;
    textField.selectable = YES;

    return textField;
}

- (NSButton *)defaultButtonWithImageName:(NSString *)imageName {
    var _image = [NSImage imageNamed:imageName];
    _image = [_image imageTintedWithColor:NSColor.labelColor];
    _image.size = NSMakeSize(kLWDetailIconEdgeLength, kLWDetailIconEdgeLength);

    let _button = [NSButton buttonWithImage:_image actionHandler:nil];
    _button.translatesAutoresizingMaskIntoConstraints = NO;
    _button.wantsLayer = YES;
    _button.bordered = NO;

    [_button sizeToFit];

    return _button;
}

// One weight for the whole outline, the arrow included.
static const CGFloat kPanelBorderWidth = 0.5;

// MARK: - Whilst another window is in front

// The panel loses its colour with the rest of the grid, artwork and all, so it does not sit there as
// the one coloured thing on a grey page.
- (void)viewDidMoveToWindow {
    [super viewDidMoveToWindow];

    [self desaturateWhilstWindowIsInactive];
}

// MARK: - NSView Drawing

// The panel is drawn again on every frame of the opening animation, because its arrow and its border
// both follow the height it has reached.
- (void)setFrameSize:(NSSize)newSize {
    [super setFrameSize:newSize];

    [self setNeedsDisplay:YES];
}

// The border comes in with the panel and goes out with it. Drawn at full strength from the first
// frame it reads as a stripe across the grid, because for those frames the panel is a few points tall
// and the line is all there is of it.
- (CGFloat)borderOpacity {
    let openHeight = kDetailViewExpandedHeight - self.arrowSize.height;
    if (openHeight <= 0.0) {
        return 1.0;
    }

    return MIN(MAX(NSHeight(self.bounds) / openHeight, 0.0), 1.0);
}

- (void)drawRect:(NSRect)dirtyRect {
    let itemCenterPoint = NSMakePoint(NSMinX(self.selectedItemFrame) + NSWidth(self.selectedItemFrame)/2, NSMinY(self.selectedItemFrame) + NSHeight(self.selectedItemFrame)/2);

    // The view is shorter than the arrow for the first and last frames of the animation, and a
    // negative height would leave the path inside out.
    // Half of a stroke falls outside the line it follows, and the panel is clipped to its own bounds,
    // so the bottom edge is kept half a line width inside them. Sitting on the boundary, half the
    // border would be cut away and the bottom would come out at half the weight of the top.
    let backgroundHeight = MAX(0.0, NSHeight(self.bounds) - self.arrowSize.height - kPanelBorderWidth / 2);
    let backgroundRect   = NSMakeRect(NSMinX(self.bounds), NSMinY(self.bounds) + kPanelBorderWidth / 2, NSWidth(self.bounds)+2, backgroundHeight);
    let arrowLeftPoint  = NSMakePoint(itemCenterPoint.x - self.arrowSize.width/2, NSMaxY(backgroundRect));
    let arrowTopPoint   = NSMakePoint(itemCenterPoint.x, NSMaxY(self.bounds) - 1);
    let arrowRightPoint = NSMakePoint(itemCenterPoint.x + self.arrowSize.width/2, NSMaxY(backgroundRect));

    let backgroundPath = NSBezierPath.bezierPath;
    backgroundPath.lineWidth = kPanelBorderWidth;

    [backgroundPath moveToPoint:NSMakePoint(NSMinX(backgroundRect), NSMaxY(backgroundRect))];
    [backgroundPath lineToPoint:arrowLeftPoint];
    [backgroundPath curveToPoint:arrowTopPoint
                   controlPoint1:NSMakePoint(itemCenterPoint.x - self.arrowSize.width/4, NSMaxY(backgroundRect))
                   controlPoint2:NSMakePoint(itemCenterPoint.x - self.arrowSize.width/7, NSMaxY(backgroundRect) + self.arrowSize.height)];
    [backgroundPath curveToPoint:arrowRightPoint
                   controlPoint1:NSMakePoint(itemCenterPoint.x + self.arrowSize.width/7, NSMaxY(backgroundRect) + self.arrowSize.height)
                   controlPoint2:NSMakePoint(itemCenterPoint.x + self.arrowSize.width/4, NSMaxY(backgroundRect))];
    [backgroundPath lineToPoint:NSMakePoint(NSMaxX(backgroundRect), NSMaxY(backgroundRect))];
    [backgroundPath lineToPoint:NSMakePoint(NSMaxX(backgroundRect), NSMinY(backgroundRect))];
    [backgroundPath lineToPoint:NSMakePoint(NSMinX(backgroundRect), NSMinY(backgroundRect))];
    [backgroundPath closePath];

    [NSColor.controlBackgroundColor setFill];
    [backgroundPath fill];

    // The alpha is set on the context rather than on the colour, so it multiplies the weight the
    // border colour already carries instead of replacing it.
    CGContextSaveGState(NSGraphicsContext.currentContext.CGContext);
    CGContextSetAlpha(NSGraphicsContext.currentContext.CGContext, self.borderOpacity);

    [NSColor.channelDetailBorderColor setStroke];
    [backgroundPath stroke];

    CGContextRestoreGState(NSGraphicsContext.currentContext.CGContext);
}

@end
