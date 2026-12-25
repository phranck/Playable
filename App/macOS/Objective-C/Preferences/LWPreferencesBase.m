//
//  Created by Frank Gregor on 30/06/2017.
//  Copyright © 2017 LAYERED. All rights reserved.
//

#import "LWPreferencesBase.h"
#import "NSTextField+Tools.h"

// The room a pane keeps between its settings and the window edge.
static const CGFloat kPaneMargin = 24.0;

// Every pane is this wide, so the window keeps its width whilst somebody moves between panes and only
// its height follows whichever pane is showing. Wide enough for the widest row any pane has.
static const CGFloat kPaneWidth = 620.0;

// A pane shorter than this looks like a letterbox under the toolbar. One holding a single setting is
// the case that needs it.
static const CGFloat kMinimumPaneHeight = 110.0;

static const CGFloat kSettingsGridRowSpacing    = 10.0;

const CGFloat kLWSettingsControlSpacing = 8.0;

// Every label fills a column of this one width, so the line where the labels end and the controls
// begin falls in the same place in every pane.
static const CGFloat kSettingsLabelColumnWidth = 180.0;


@implementation LWPreferencesBase

- (instancetype)init {
    self = [super init];
    if (!self) return nil;

    _preferencesId = LWPreferencesIdUndefined;

    return self;
}

- (void)loadView {
    let contentView = NSVisualEffectView.new;
    contentView.blendingMode = NSVisualEffectBlendingModeBehindWindow;
    contentView.material = NSVisualEffectMaterialWindowBackground;
    contentView.state = NSVisualEffectStateFollowsWindowActiveState;

    let settingsGrid = [NSGridView gridViewWithNumberOfColumns:2 rows:0];
    settingsGrid.translatesAutoresizingMaskIntoConstraints = NO;
    settingsGrid.rowSpacing = kSettingsGridRowSpacing;
    settingsGrid.columnSpacing = kLWSettingsControlSpacing;

    // Labels end where the controls begin, which is what makes a column of settings read as one list
    // rather than as a set of unrelated rows.
    [settingsGrid columnAtIndex:0].xPlacement = NSGridCellPlacementTrailing;
    [settingsGrid columnAtIndex:1].xPlacement = NSGridCellPlacementLeading;
    _settingsGrid = settingsGrid;

    [contentView addSubview:settingsGrid];

    // The grid starts at the left margin so the label column begins at the same place in every pane,
    // and it sits in the middle of whatever height is left over, so a pane holding a single setting
    // has it centred rather than pinned under the toolbar.
    [NSLayoutConstraint activateConstraints:@[
        [settingsGrid.topAnchor constraintGreaterThanOrEqualToAnchor:contentView.topAnchor constant:kPaneMargin],
        [settingsGrid.bottomAnchor constraintLessThanOrEqualToAnchor:contentView.bottomAnchor constant:-kPaneMargin],
        [settingsGrid.centerYAnchor constraintEqualToAnchor:contentView.centerYAnchor],

        [settingsGrid.leftAnchor constraintEqualToAnchor:contentView.leftAnchor constant:kPaneMargin],
        [settingsGrid.rightAnchor constraintLessThanOrEqualToAnchor:contentView.rightAnchor constant:-kPaneMargin],

        [contentView.heightAnchor constraintGreaterThanOrEqualToConstant:kMinimumPaneHeight],
    ]];

    // The width is asked for rather than demanded. A pane whose row genuinely needs more room gets it
    // and the window grows by that much, where a demand would leave Auto Layout with a system it
    // cannot solve, a pane of no sensible size, and a window frame built from it.
    let preferredWidth = [contentView.widthAnchor constraintEqualToConstant:kPaneWidth];
    preferredWidth.priority = NSLayoutPriorityRequired - 1;
    preferredWidth.active = YES;

    [contentView.widthAnchor constraintGreaterThanOrEqualToConstant:kPaneWidth].active = YES;

    self.view = contentView;
}

// MARK: - Settings Controls

+ (NSTextField *)settingsLabelWithString:(NSString *)labelText {
    let label = NSTextField.playableLabel;
    label.font = [NSFont systemFontOfSize:NSFont.systemFontSize];
    label.alignment = NSTextAlignmentRight;
    label.maximumNumberOfLines = 0;
    label.stringValue = labelText;

    // The label takes the whole column rather than only as much as its text needs, which is what puts
    // every pane's controls on the same line and lets a long label wrap instead of pushing them along.
    [label.widthAnchor constraintEqualToConstant:kSettingsLabelColumnWidth].active = YES;

    return label;
}

+ (NSTextField *)settingsDescriptionWithString:(NSString *)descriptionText {
    let description = NSTextField.playableLabel;
    description.font = [NSFont systemFontOfSize:NSFont.smallSystemFontSize];
    description.textColor = NSColor.secondaryLabelColor;
    description.alignment = NSTextAlignmentLeft;
    description.maximumNumberOfLines = 0;
    description.stringValue = descriptionText;

    // Whatever the margins and the label column leave over. The pane has a fixed width, so text left to
    // wrap where it liked would run past the window edge.
    let descriptionWidth = kPaneWidth - (2 * kPaneMargin) - kSettingsLabelColumnWidth - kLWSettingsControlSpacing;
    [description.widthAnchor constraintEqualToConstant:descriptionWidth].active = YES;

    return description;
}

// MARK: - Custom Accessors

- (NSString *)preferencesIdentifier {
    switch (self.preferencesId) {
        case LWPreferencesIdUndefined:     return nil;
        case LWPreferencesIdGeneral:       return @"PreferencesGeneral";
        case LWPreferencesIdAppearance:    return @"PreferencesAppearance";
        case LWPreferencesIdAudio:         return @"PreferencesAudio";
        case LWPreferencesIdSync:          return @"PreferencesSync";
    }
}

@end
