//
//  Created by Frank Gregor on 03/03/2017.
//  Copyright © 2017 LAYERED. All rights reserved.
//

#import "LWChannelGridSectionHeaderView.h"
#import "LWActivitySections.h"
#import "LWChannelGridContent.h"
#import "NSColor+Playable.h"
#import "NSFont+Playable.h"
#import "NSTextField+Tools.h"

/// Room between the title, the period, the number and the chevron.
static const CGFloat kElementSpacing = 8.0;

static const CGFloat kTitleFontSize = 18.0;

/// Smaller than the title it belongs to, which also keeps its figures apart from the number.
static const CGFloat kPeriodFontSize = 14.0;

@interface LWChannelGridSectionHeaderView ()
@property (nonatomic, strong) NSTextField *titleTextField;
@property (nonatomic, strong) NSTextField *countTextField;

/// Names how long ago the podcasts were last active. Takes no room where a section names no period.
@property (nonatomic, strong) NSTextField *periodTextField;
@property (nonatomic, strong) NSImageView *chevronView;

/// The gap before the period, which goes with it.
@property (nonatomic, strong) NSLayoutConstraint *periodSpacing;

/// Closes the period where there is none, because an empty label keeps a few points of its own.
@property (nonatomic, strong) NSLayoutConstraint *periodWidth;

/// Lies over the whole heading, so all of it can be clicked, and only where the section collapses.
@property (nonatomic, strong) NSButton *toggleButton;
@end

@implementation LWChannelGridSectionHeaderView

- (instancetype)initWithFrame:(NSRect)frame {
    self = [super initWithFrame:frame];
    if (!self) return nil;

    [self setupUI];
    [self setupConstraints];

    return self;
}

- (void)setupUI {
    self.titleTextField = [self newLabelWithSize:kTitleFontSize];
    self.periodTextField = [self newLabelWithSize:kPeriodFontSize];
    self.countTextField = [self newLabelWithSize:kTitleFontSize];

    let chevronView = NSImageView.new;
    chevronView.translatesAutoresizingMaskIntoConstraints = NO;
    chevronView.symbolConfiguration = [NSImageSymbolConfiguration configurationWithPointSize:14.0 weight:NSFontWeightSemibold];
    chevronView.accessibilityElement = NO;
    self.chevronView = chevronView;
    [self addSubview:chevronView];

    let toggleButton = [NSButton buttonWithTitle:@"" target:self action:@selector(toggle:)];
    toggleButton.translatesAutoresizingMaskIntoConstraints = NO;
    toggleButton.bordered = NO;
    toggleButton.transparent = YES;
    self.toggleButton = toggleButton;
    [self addSubview:toggleButton];

    [self updateColors];
}

- (NSTextField *)newLabelWithSize:(CGFloat)size {
    let label = NSTextField.playableLabel;
    label.font = [NSFont fontWithName:NSFont.playableMediumFontName size:size];
    label.alignment = NSTextAlignmentLeft;
    [self addSubview:label];

    return label;
}

// MARK: - Auto Layout

- (void)setupConstraints {
    let periodSpacing = [self.periodTextField.leftAnchor constraintEqualToAnchor:self.titleTextField.rightAnchor];
    let periodWidth = [self.periodTextField.widthAnchor constraintEqualToConstant:0];
    self.periodSpacing = periodSpacing;
    self.periodWidth = periodWidth;

    [NSLayoutConstraint activateConstraints:@[
        [self.titleTextField.leftAnchor constraintEqualToAnchor:self.leftAnchor constant:kOuterEdgeMargin/2],
        [self.titleTextField.centerYAnchor constraintEqualToAnchor:self.centerYAnchor constant:-2],

        periodSpacing,
        [self.periodTextField.firstBaselineAnchor constraintEqualToAnchor:self.titleTextField.firstBaselineAnchor],

        [self.countTextField.leftAnchor constraintEqualToAnchor:self.periodTextField.rightAnchor constant:kElementSpacing],
        [self.countTextField.firstBaselineAnchor constraintEqualToAnchor:self.titleTextField.firstBaselineAnchor],

        [self.chevronView.leftAnchor constraintEqualToAnchor:self.countTextField.rightAnchor constant:kElementSpacing],
        [self.chevronView.centerYAnchor constraintEqualToAnchor:self.titleTextField.centerYAnchor],

        [self.toggleButton.topAnchor constraintEqualToAnchor:self.topAnchor],
        [self.toggleButton.bottomAnchor constraintEqualToAnchor:self.bottomAnchor],
        [self.toggleButton.leftAnchor constraintEqualToAnchor:self.leftAnchor],
        [self.toggleButton.rightAnchor constraintEqualToAnchor:self.rightAnchor],
    ]];
}

// MARK: - Content

- (void)showSection:(NSInteger)section ofContent:(LWChannelGridContent *)content expanded:(BOOL)expanded {
    let count = [content countInSection:section];
    let collapsible = [content canCollapseSection:section];
    let title = (content.groupedByActivity ? [self titleOfActivitySection:section] : [self titleOfFavoritesSection:section count:count]);

    let period = (content.groupedByActivity ? [self periodOfActivitySection:section] : @"");

    self.titleTextField.stringValue = title.uppercaseString;
    self.periodTextField.stringValue = period.uppercaseString;
    self.periodSpacing.constant = (period.length > 0 ? kElementSpacing : 0);
    self.periodWidth.active = (period.length == 0);
    self.countTextField.stringValue = (content.groupedByActivity ? @(count).stringValue : @"");
    self.chevronView.image = [NSImage imageWithSystemSymbolName:(expanded ? @"chevron.down" : @"chevron.right") accessibilityDescription:nil];
    self.chevronView.hidden = !collapsible;
    self.toggleButton.hidden = !collapsible;

    // The button speaks for the whole heading, so its parts are not read a second time.
    self.titleTextField.accessibilityElement = !collapsible;
    self.periodTextField.accessibilityElement = (!collapsible && period.length > 0);
    self.countTextField.accessibilityElement = (!collapsible && content.groupedByActivity);
    let format = (count == 1
                  ? NSLocalizedString(@"%@, %@ podcast", @"Collapsible grid section, singular")
                  : NSLocalizedString(@"%@, %@ podcasts", @"Collapsible grid section, plural"));
    self.toggleButton.accessibilityLabel = [NSString stringWithFormat:format, (period.length > 0 ? [NSString stringWithFormat:@"%@, %@", title, period] : title), @(count)];
    self.toggleButton.accessibilityValue = (expanded
                                            ? NSLocalizedString(@"Expanded", @"State of a grid section")
                                            : NSLocalizedString(@"Collapsed", @"State of a grid section"));
}

- (NSString *)titleOfActivitySection:(NSInteger)section {
    switch ((LWActivitySection)section) {
        case LWActivitySectionOnAir:   return NSLocalizedString(@"On Air Now", @"Grid Section Header");
        case LWActivitySectionRecent:  return NSLocalizedString(@"Recently on Air", @"Grid Section Header");
        case LWActivitySectionEarlier: return NSLocalizedString(@"A While Ago", @"Grid Section Header");
        case LWActivitySectionSilent:  return NSLocalizedString(@"Silent for over a Year", @"Grid Section Header");
    }

    return @"";
}

// The live podcasts need no period, and the last title names its own.
- (NSString *)periodOfActivitySection:(NSInteger)section {
    switch ((LWActivitySection)section) {
        case LWActivitySectionRecent:  return NSLocalizedString(@"last 30 days", @"Period of a grid section, after its title");
        case LWActivitySectionEarlier: return NSLocalizedString(@"30 days to 1 year", @"Period of a grid section, after its title");
        case LWActivitySectionOnAir:
        case LWActivitySectionSilent:  return @"";
    }

    return @"";
}

// The header reads "3 LIVE STREAMS". Word order differs between languages, so the count, the state and
// the noun go into the format string rather than being joined here.
- (NSString *)titleOfFavoritesSection:(NSInteger)section count:(NSUInteger)count {
    let format = (section == LWChannelSectionLive
                  ? (count == 1
                     ? NSLocalizedString(@"%@ live stream", @"Grid Section Header, singular")
                     : NSLocalizedString(@"%@ live streams", @"Grid Section Header, plural"))
                  : (count == 1
                     ? NSLocalizedString(@"%@ stream", @"Grid Section Header, singular")
                     : NSLocalizedString(@"%@ streams", @"Grid Section Header, plural")));

    return [NSString stringWithFormat:format, @(count)];
}

- (void)toggle:(id)sender {
    if (self.toggleHandler) {
        self.toggleHandler();
    }
}

// MARK: - NSView

- (void)updateColors {
    self.titleTextField.textColor = NSColor.secondaryLabelColor;
    self.periodTextField.textColor = NSColor.tertiaryLabelColor;
    self.countTextField.textColor = NSColor.tertiaryLabelColor;
    self.chevronView.contentTintColor = NSColor.secondaryLabelColor;
}

// The labels follow the system's label colors, which change with the appearance.
- (void)drawRect:(NSRect)dirtyRect {
    [self updateColors];
}

@end
