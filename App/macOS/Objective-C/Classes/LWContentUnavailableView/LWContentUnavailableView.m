//
//  Created by Frank Gregor on 18/09/2026.
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWContentUnavailableView.h"

#import "NSFont+Playable.h"
#import "NSTextField+Tools.h"

// What stands here is read at a glance or not at all, so the three parts take the three colours the
// system keeps for text that is meant to be read: the title in the one text is written in, the sentence
// under it and the symbol above it one step quieter. Held back any further, as they were, and the whole
// notice disappears into the material it is drawn on.

/**
 The two sizes this comes in.

 A window has room for a symbol somebody notices from across the desk; a card 300 points wide has room
 for a line and a mark beside it. The proportions are the same in both, which is what makes them read as
 one component at two sizes rather than as two designs.
 */
typedef struct {
    CGFloat symbolPointSize;
    CGFloat titleFontSize;
    CGFloat messageFontSize;
    CGFloat symbolSpacing;
    CGFloat titleSpacing;
    CGFloat messageWidth;
    CGFloat horizontalPadding;

    // More than at the sides, because what stands here is a small thing in a big empty place and room
    // above and below it is what says the place is empty rather than short of one row.
    CGFloat verticalPadding;
} LWContentUnavailableMetrics;

static const LWContentUnavailableMetrics kRegularMetrics = {
    .symbolPointSize = 46.0,
    .titleFontSize = 17.0,
    .messageFontSize = 13.0,
    .symbolSpacing = 14.0,
    .titleSpacing = 6.0,
    .messageWidth = 320.0,
    .horizontalPadding = 24.0,
    .verticalPadding = 40.0
};

static const LWContentUnavailableMetrics kCompactMetrics = {
    .symbolPointSize = 22.0,
    .titleFontSize = 13.0,
    .messageFontSize = 11.0,
    .symbolSpacing = 8.0,
    .titleSpacing = 3.0,
    .messageWidth = 220.0,
    .horizontalPadding = 10.0,
    .verticalPadding = 22.0
};


@interface LWContentUnavailableView ()
@property (nonatomic, assign) LWContentUnavailableMetrics metrics;
@property (nonatomic, strong) NSImageView *symbolView;
@property (nonatomic, strong) NSTextField *titleLabel;
@property (nullable, nonatomic, strong) NSTextField *messageLabel;
@end

@implementation LWContentUnavailableView

+ (instancetype)viewWithSymbolNamed:(NSString *)symbolName title:(NSString *)title message:(NSString *)message {
    return [self viewWithSymbolNamed:symbolName title:title message:message metrics:kRegularMetrics];
}

+ (instancetype)viewWithSymbolNamed:(NSString *)symbolName
                              title:(NSString *)title
                            message:(NSString *)message
                          titleFont:(NSFont *)titleFont
                        messageFont:(NSFont *)messageFont {
    return [self viewWithSymbolNamed:symbolName title:title message:message metrics:kRegularMetrics titleFont:titleFont messageFont:messageFont];
}

+ (instancetype)compactViewWithSymbolNamed:(NSString *)symbolName title:(NSString *)title message:(NSString *)message {
    return [self viewWithSymbolNamed:symbolName title:title message:message metrics:kCompactMetrics];
}

+ (instancetype)viewWithSymbolNamed:(NSString *)symbolName
                              title:(NSString *)title
                            message:(NSString *)message
                            metrics:(LWContentUnavailableMetrics)metrics {
    return [self viewWithSymbolNamed:symbolName
                               title:title
                             message:message
                             metrics:metrics
                           titleFont:[NSFont fontWithName:NSFont.playableMediumFontName size:metrics.titleFontSize]
                         messageFont:[NSFont fontWithName:NSFont.playableRegularFontName size:metrics.messageFontSize]];
}

+ (instancetype)viewWithSymbolNamed:(NSString *)symbolName
                              title:(NSString *)title
                            message:(NSString *)message
                            metrics:(LWContentUnavailableMetrics)metrics
                          titleFont:(NSFont *)titleFont
                        messageFont:(NSFont *)messageFont {
    LWContentUnavailableView *view = [[self alloc] initWithFrame:NSZeroRect];
    view.translatesAutoresizingMaskIntoConstraints = NO;
    view.metrics = metrics;
    [view setupWithSymbolNamed:symbolName title:title message:message titleFont:titleFont messageFont:messageFont];

    return view;
}

// MARK: - Setup

- (void)setupWithSymbolNamed:(NSString *)symbolName
                       title:(NSString *)title
                     message:(NSString *)message
                   titleFont:(NSFont *)titleFont
                 messageFont:(NSFont *)messageFont {
    let metrics = self.metrics;

    // A template image tinted by the view, so the mark follows the appearance it is drawn in without
    // being built again.
    let symbol = [NSImage imageWithSystemSymbolName:symbolName accessibilityDescription:nil];
    if (!symbol) {
        LWLogError(@"no SF Symbol named '%@' on this system", symbolName);
    }

    let symbolView = NSImageView.new;
    symbolView.translatesAutoresizingMaskIntoConstraints = NO;
    symbolView.image = [symbol imageWithSymbolConfiguration:
                        [NSImageSymbolConfiguration configurationWithPointSize:metrics.symbolPointSize
                                                                        weight:NSFontWeightRegular]] ?: symbol;
    symbolView.image.template = YES;
    symbolView.contentTintColor = NSColor.secondaryLabelColor;
    // The title says it already.
    symbolView.cell.accessibilityElement = NO;
    self.symbolView = symbolView;
    [self addSubview:symbolView];

    let titleLabel = LWPlainLabel.playableLabel;
    titleLabel.font = titleFont;
    titleLabel.textColor = NSColor.labelColor;
    titleLabel.alignment = NSTextAlignmentCenter;
    titleLabel.stringValue = title;
    self.titleLabel = titleLabel;
    [self addSubview:titleLabel];

    var constraints = [NSMutableArray arrayWithArray:@[
        [symbolView.topAnchor constraintEqualToAnchor:self.topAnchor constant:metrics.verticalPadding],
        [symbolView.centerXAnchor constraintEqualToAnchor:self.centerXAnchor],

        [titleLabel.topAnchor constraintEqualToAnchor:symbolView.bottomAnchor constant:metrics.symbolSpacing],
        [titleLabel.centerXAnchor constraintEqualToAnchor:self.centerXAnchor],
        [titleLabel.leadingAnchor constraintGreaterThanOrEqualToAnchor:self.leadingAnchor constant:metrics.horizontalPadding],
        [titleLabel.trailingAnchor constraintLessThanOrEqualToAnchor:self.trailingAnchor constant:-metrics.horizontalPadding],
    ]];

    if (message.length == 0) {
        [constraints addObject:[self.bottomAnchor constraintEqualToAnchor:titleLabel.bottomAnchor constant:metrics.verticalPadding]];
        [NSLayoutConstraint activateConstraints:constraints];

        return;
    }

    // Wrapped at a width of its own rather than at whatever room it is given, because a sentence run
    // across a whole window is a sentence nobody reads to the end of.
    let messageLabel = LWPlainLabel.playableLabel;
    messageLabel.font = messageFont;
    messageLabel.textColor = NSColor.secondaryLabelColor;
    messageLabel.alignment = NSTextAlignmentCenter;
    messageLabel.stringValue = message;
    messageLabel.maximumNumberOfLines = 0;
    messageLabel.preferredMaxLayoutWidth = metrics.messageWidth;
    self.messageLabel = messageLabel;
    [self addSubview:messageLabel];

    [constraints addObjectsFromArray:@[
        [messageLabel.topAnchor constraintEqualToAnchor:titleLabel.bottomAnchor constant:metrics.titleSpacing],
        [messageLabel.centerXAnchor constraintEqualToAnchor:self.centerXAnchor],
        [messageLabel.widthAnchor constraintLessThanOrEqualToConstant:metrics.messageWidth],
        [messageLabel.leadingAnchor constraintGreaterThanOrEqualToAnchor:self.leadingAnchor constant:metrics.horizontalPadding],
        [messageLabel.trailingAnchor constraintLessThanOrEqualToAnchor:self.trailingAnchor constant:-metrics.horizontalPadding],

        [self.bottomAnchor constraintEqualToAnchor:messageLabel.bottomAnchor constant:metrics.verticalPadding],
    ]];

    [NSLayoutConstraint activateConstraints:constraints];
}

// MARK: - NSView

// Decoration, so a click goes to whatever lies under it.
- (NSView *)hitTest:(NSPoint)point {
    return nil;
}

@end
