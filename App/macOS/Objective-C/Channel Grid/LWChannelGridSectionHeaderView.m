//
//  Created by Frank Gregor on 03/03/2017.
//  Copyright © 2017 LAYERED. All rights reserved.
//

#import "LWChannelGridSectionHeaderView.h"
#import "LWActivitySections.h"
#import "LWChannelGridContent.h"
#import "NSColor+Podlive.h"
#import "NSFont+Podlive.h"
#import "NSTextField+Tools.h"

/// Room between the title, the number and the chevron.
static const CGFloat kElementSpacing = 6.0;

@interface LWChannelGridSectionHeaderView ()
@property (nonatomic, strong) NSTextField *titleTextField;
@property (nonatomic, strong) NSTextField *countTextField;
@property (nonatomic, strong) NSImageView *chevronView;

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
    self.titleTextField = [self newLabel];
    self.countTextField = [self newLabel];

    let chevronView = NSImageView.new;
    chevronView.translatesAutoresizingMaskIntoConstraints = NO;
    chevronView.symbolConfiguration = [NSImageSymbolConfiguration configurationWithPointSize:12.0 weight:NSFontWeightSemibold];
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

- (NSTextField *)newLabel {
    let label = NSTextField.podliveLabel;
    label.font = [NSFont fontWithName:NSFont.podliveMediumFontName size:16.0];
    label.alignment = NSTextAlignmentLeft;
    [self addSubview:label];

    return label;
}

// MARK: - Auto Layout

- (void)setupConstraints {
    [NSLayoutConstraint activateConstraints:@[
        [self.titleTextField.leftAnchor constraintEqualToAnchor:self.leftAnchor constant:kOuterEdgeMargin/2],
        [self.titleTextField.centerYAnchor constraintEqualToAnchor:self.centerYAnchor constant:-2],

        [self.countTextField.leftAnchor constraintEqualToAnchor:self.titleTextField.rightAnchor constant:kElementSpacing],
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
    let collapsible = (content.collapsible && section == LWActivitySectionSilent);
    let title = (content.groupedByActivity ? [self titleOfActivitySection:section] : [self titleOfFavoritesSection:section count:count]);

    self.titleTextField.stringValue = title.uppercaseString;
    self.countTextField.stringValue = (content.groupedByActivity ? @(count).stringValue : @"");
    self.chevronView.image = [NSImage imageWithSystemSymbolName:(expanded ? @"chevron.down" : @"chevron.right") accessibilityDescription:nil];
    self.chevronView.hidden = !collapsible;
    self.toggleButton.hidden = !collapsible;

    // The button speaks for the whole heading, so its parts are not read a second time.
    self.titleTextField.accessibilityElement = !collapsible;
    self.countTextField.accessibilityElement = (!collapsible && content.groupedByActivity);
    let format = (count == 1
                  ? NSLocalizedString(@"%@, %@ podcast", @"Collapsible grid section, singular")
                  : NSLocalizedString(@"%@, %@ podcasts", @"Collapsible grid section, plural"));
    self.toggleButton.accessibilityLabel = [NSString stringWithFormat:format, title, @(count)];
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
    self.countTextField.textColor = NSColor.tertiaryLabelColor;
    self.chevronView.contentTintColor = NSColor.secondaryLabelColor;
}

// The labels follow the system's label colors, which change with the appearance.
- (void)drawRect:(NSRect)dirtyRect {
    [self updateColors];
}

@end
