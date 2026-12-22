#import "LWAppearanceViewController.h"
#import "LWSettingsUI.h"

/// The analyzer uses a switch. Each of the other groups has exclusive previews.
typedef NS_ENUM(NSInteger, LWPreviewGroup) {
    /// A light, dark or split window.
    LWPreviewStyle,
    /// A row of covers in the app switcher.
    LWPreviewCovers,
    /// A player with a neutral, dynamic or system background.
    LWPreviewPlayer,
    /// Neutral or tinted text and symbols on the same player.
    LWPreviewControls
};

/// The selection ring surrounds a 70 by 42 point preview.
static const CGSize LWPreviewSize = {76, 48};
/// Space reserved for the ring, even on unselected previews.
static const CGFloat LWRingWidth = 3;
/// Adjacent rings are 88 points apart from center to center.
static const CGFloat LWChoiceSpacing = 12;
/// The caption sits below the ring.
static const CGFloat LWCaptionSpacing = 5;
/// The switch row extends one inset beyond its group label on each side.
static const CGFloat LWInset = 16;
/// Headings, controls and descriptions form one group.
static const CGFloat LWGroupSpacing = 8;
/// Whitespace separates groups without adding dividers.
static const CGFloat LWSectionSpacing = 24;

/**
 Builds a wrapping Dynamic Type label.
 @param text Localized copy for one element.
 @param style Relative system size.
 @param bold Whether the text is a heading or choice.
 @return A label that can grow vertically inside a stack.
 */
static UILabel *LWAppearanceLabel(NSString *text, UIFontTextStyle style, BOOL bold) {
    UILabel *label = UILabel.new;
    UIFontDescriptor *descriptor = [UIFontDescriptor preferredFontDescriptorWithTextStyle:style];
    if (bold) descriptor = [descriptor fontDescriptorWithSymbolicTraits:UIFontDescriptorTraitBold] ?: descriptor;
    label.font = [UIFont fontWithDescriptor:descriptor size:0];
    label.adjustsFontForContentSizeCategory = YES;
    label.numberOfLines = 0;
    label.text = text;
    return label;
}

/**
 Fills a detail in the local coordinate system of the preview.
 @param frame Bounds in points relative to the ring.
 @param radius Corner radius in points.
 @param color Fill color in the preview's current appearance.
 */
static void LWFillPreview(CGRect frame, CGFloat radius, UIColor *color) {
    [color setFill];
    [[UIBezierPath bezierPathWithRoundedRect:frame cornerRadius:radius] fill];
}

/// One accessible choice combines the drawing, selection ring and localized caption.
@interface LWAppearanceChoice : UIControl
/// Determines how to interpret the stored value.
@property (nonatomic) LWPreviewGroup group;
/// The actual preference value, independent of the order of the controls.
@property (nonatomic) NSInteger value;
@end

@implementation LWAppearanceChoice

/**
 Creates a preview and reserves room for the entire caption.
 @param title Localized choice name.
 @param group Appearance setting represented by this row.
 @param value Preference to write when activated.
 @return A control whose selected state is also available to VoiceOver.
 */
- (instancetype)initWithTitle:(NSString *)title group:(LWPreviewGroup)group value:(NSInteger)value {
    self = [super initWithFrame:CGRectZero];
    if (!self) return nil;
    _group = group;
    _value = value;
    self.opaque = NO;
    self.contentMode = UIViewContentModeRedraw;
    self.isAccessibilityElement = YES;
    self.accessibilityLabel = title;
    self.accessibilityTraits = UIAccessibilityTraitButton;
    UILabel *caption = LWAppearanceLabel(title, UIFontTextStyleFootnote, YES);
    caption.textAlignment = NSTextAlignmentCenter;
    caption.translatesAutoresizingMaskIntoConstraints = NO;
    [self addSubview:caption];
    [NSLayoutConstraint activateConstraints:@[
        [caption.topAnchor constraintEqualToAnchor:self.topAnchor constant:LWPreviewSize.height + LWCaptionSpacing],
        [caption.leadingAnchor constraintEqualToAnchor:self.leadingAnchor],
        [caption.trailingAnchor constraintEqualToAnchor:self.trailingAnchor],
        [caption.bottomAnchor constraintEqualToAnchor:self.bottomAnchor]
    ]];
    return self;
}

- (void)setSelected:(BOOL)selected {
    [super setSelected:selected];
    self.accessibilityTraits = UIAccessibilityTraitButton | (selected ? UIAccessibilityTraitSelected : 0);
    [self setNeedsDisplay];
}

- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    const CGFloat pressedAlpha = 0.6;
    self.alpha = highlighted ? pressedAlpha : 1;
}

/// VoiceOver activates the same target as a tap on the preview or its caption.
- (BOOL)accessibilityActivate {
    [self sendActionsForControlEvents:UIControlEventTouchUpInside];
    return YES;
}

/**
 Paints a window with space for the cover samples.
 @param dark The preview can deliberately differ from the surrounding sheet.
 */
- (void)drawWindowDark:(BOOL)dark {
    const CGRect window = {{15.5, 15}, {45, 24}};
    const CGRect titleBar = {{18.5, 18}, {39, 3}};
    const CGFloat radius = 3;
    LWFillPreview(window, radius, [UIColor colorWithWhite:dark ? 0.2 : 1 alpha:1]);
    LWFillPreview(titleBar, radius, [UIColor colorWithWhite:dark ? 0.29 : 0.76 alpha:1]);
}

/// The grayscale example changes only the covers inside the window.
- (void)drawCovers {
    NSArray<UIColor *> *colors = self.value ? @[UIColor.systemGrayColor, UIColor.systemGray2Color, UIColor.systemGray3Color]
                                           : @[UIColor.systemRedColor, UIColor.systemTealColor, UIColor.systemYellowColor];
    const CGRect firstCover = {{22.5, 25.5}, {9, 9}};
    const CGFloat pitch = 11;
    const CGFloat radius = 2;
    for (NSUInteger index = 0; index < colors.count; index++) {
        LWFillPreview(CGRectOffset(firstCover, pitch * index, 0), radius, colors[index]);
    }
}

/**
 Keeps the sample cover and player constant when comparing foreground colors.
 @param dark Whether the neutral player sits in a dark preview.
 */
- (void)drawPlayerDark:(BOOL)dark {
    const CGRect player = {{9, 15.5}, {58, 17}};
    const CGRect cover = {{11, 17.5}, {13, 13}};
    const CGRect title = {{26, 21}, {31, 2}};
    const CGRect subtitle = {{26, 26}, {20, 2}};
    UIColor *background = [UIColor colorWithRed:0.55 green:0.2 blue:0.35 alpha:1];
    UIColor *artwork = [UIColor colorWithRed:0.24 green:0.1 blue:0.16 alpha:1];
    if (self.group == LWPreviewPlayer && self.value == LWSettingsPlayerColorNone) {
        background = [UIColor colorWithWhite:dark ? 0.25 : 0.47 alpha:1];
    } else if (self.group == LWPreviewPlayer && self.value == LWSettingsPlayerColorSystem) {
        background = UIColor.systemBlueColor;
        artwork = [UIColor colorWithRed:0.01 green:0.17 blue:0.42 alpha:1];
    }
    UIColor *ink = self.group == LWPreviewControls && self.value ? [UIColor colorWithRed:0.89 green:0.31 blue:0.56 alpha:1] : UIColor.whiteColor;
    LWFillPreview(player, CGRectGetHeight(player) / 2, background);
    LWFillPreview(cover, CGRectGetHeight(cover) / 2, artwork);
    LWFillPreview(title, 1, ink);
    LWFillPreview(subtitle, 1, ink);
}

/**
 Draws the same canvas for every sample. Auto clips the second pass at its midpoint.
 @param dark Which appearance to illustrate.
 */
- (void)drawSampleDark:(BOOL)dark {
    const CGRect ring = {CGPointZero, LWPreviewSize};
    const CGFloat radius = 6;
    LWFillPreview(CGRectInset(ring, LWRingWidth, LWRingWidth), radius, [UIColor colorWithWhite:dark ? 0.12 : 0.87 alpha:1]);
    if (self.group == LWPreviewStyle || self.group == LWPreviewCovers) {
        [self drawWindowDark:dark];
        if (self.group == LWPreviewCovers) [self drawCovers];
    } else {
        [self drawPlayerDark:dark];
    }
}

- (void)drawRect:(CGRect)rect {
    CGContextRef context = UIGraphicsGetCurrentContext();
    CGContextSaveGState(context);
    CGContextTranslateCTM(context, CGRectGetMidX(self.bounds) - LWPreviewSize.width / 2, 0);
    const CGRect ring = {CGPointZero, LWPreviewSize};
    const CGFloat ringRadius = 9;
    if (self.selected) LWFillPreview(ring, ringRadius, UIColor.systemBlueColor);
    BOOL dark = self.group == LWPreviewStyle ? self.value == UIUserInterfaceStyleDark : self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
    [self drawSampleDark:dark];
    if (self.group == LWPreviewStyle && self.value == UIUserInterfaceStyleUnspecified) {
        CGContextClipToRect(context, CGRectOffset(ring, CGRectGetMidX(ring), 0));
        [self drawSampleDark:YES];
    }
    CGContextRestoreGState(context);
}

@end

@interface LWAppearanceViewController ()
/// Writes each choice to the same domain as the settings root.
@property (nonatomic, strong) LWSettingsPreferences *preferences;
/// Rows stay mounted when larger type changes their axis.
@property (nonatomic, strong) NSMutableArray<NSLayoutConstraint *> *choiceWidths;
@end

@implementation LWAppearanceViewController

- (instancetype)initWithPreferences:(LWSettingsPreferences *)preferences {
    self = [super initWithNibName:nil bundle:nil];
    if (self) {
        _preferences = preferences;
        _choiceWidths = NSMutableArray.new;
        self.title = LWSettingsText(@"Appearance", @"Appearance page and settings row");
    }
    return self;
}

- (void)loadView {
    UIScrollView *scroll = UIScrollView.new;
    scroll.backgroundColor = UIColor.systemGroupedBackgroundColor;
    scroll.alwaysBounceVertical = YES;
    self.view = scroll;
    UIStackView *sections = UIStackView.new;
    sections.axis = UILayoutConstraintAxisVertical;
    sections.spacing = LWSectionSpacing;
    sections.translatesAutoresizingMaskIntoConstraints = NO;
    [scroll addSubview:sections];
    UILayoutGuide *content = scroll.contentLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [sections.topAnchor constraintEqualToAnchor:content.topAnchor constant:LWInset],
        [sections.bottomAnchor constraintEqualToAnchor:content.bottomAnchor constant:-LWInset],
        [sections.leadingAnchor constraintEqualToAnchor:content.leadingAnchor constant:LWInset],
        [sections.trailingAnchor constraintEqualToAnchor:content.trailingAnchor constant:-LWInset],
        [sections.widthAnchor constraintEqualToAnchor:scroll.safeAreaLayoutGuide.widthAnchor constant:-2 * LWInset]
    ]];
    [self.choiceWidths removeAllObjects];
    [sections addArrangedSubview:[self section:LWSettingsText(@"Theme", @"Light and dark appearance")
        control:[self choices:LWPreviewStyle selected:self.preferences.interfaceStyle
                       titles:@[LWSettingsText(@"Light", @"Light interface"), LWSettingsText(@"Dark", @"Dark interface"), LWSettingsText(@"Auto", @"Follow iOS")]
                       values:@[@(UIUserInterfaceStyleLight), @(UIUserInterfaceStyleDark), @(UIUserInterfaceStyleUnspecified)]]
        footer:LWSettingsText(@"Auto follows your iOS appearance setting.", @"Automatic appearance")]];
    [sections addArrangedSubview:[self section:LWSettingsText(@"Inactive App", @"App switcher preview")
        control:[self choices:LWPreviewCovers selected:self.preferences.grayscaleCovers
                       titles:@[LWSettingsText(@"Color", @"Keep cover colors"), LWSettingsText(@"Grayscale", @"Desaturate covers")]
                       values:@[@NO, @YES]]
        footer:LWSettingsText(@"This is how covers appear in the App Switcher.", @"Only cover art changes")]];
    [sections addArrangedSubview:[self section:LWSettingsText(@"Player Color", @"Player background")
        control:[self choices:LWPreviewPlayer selected:self.preferences.playerColor
                       titles:@[LWSettingsText(@"None", @"Neutral player"), LWSettingsText(@"Dynamic", @"Color from cover art"),
                                LWSettingsText(@"System", @"Follow the system language or use the system player color")]
                       values:@[@(LWSettingsPlayerColorNone), @(LWSettingsPlayerColorDynamic), @(LWSettingsPlayerColorSystem)]]
        footer:LWSettingsText(@"Dynamic uses the cover color.", @"Source of the dynamic player color")]];
    [sections addArrangedSubview:[self section:LWSettingsText(@"Controls", @"Player text and symbols")
        control:[self choices:LWPreviewControls selected:self.preferences.tintsPlayerDecorations
                       titles:@[LWSettingsText(@"Neutral", @"Black or white controls"), LWSettingsText(@"Tinted", @"Colored controls")]
                       values:@[@NO, @YES]]
        footer:LWSettingsText(@"Neutral displays text and symbols in black or white.", @"Neutral player controls")]];
    [sections addArrangedSubview:[self section:LWSettingsText(@"Analyzer", @"Spectrum analyzer") control:self.analyzerRow
        footer:LWSettingsText(@"When this is off, the player stops calculating the spectrum.", @"Analyzer processing")]];
}

/**
 Aligns text with the preview rings and the switch label.
 @param title The heading VoiceOver can navigate to.
 @param control A choice row or the analyzer switch row.
 @param footer Explanation of the setting.
 @return One vertically expanding group.
 */
- (UIStackView *)section:(NSString *)title control:(UIView *)control footer:(NSString *)footer {
    UILabel *heading = LWAppearanceLabel(title, UIFontTextStyleSubheadline, YES);
    heading.accessibilityTraits |= UIAccessibilityTraitHeader;
    UILabel *description = LWAppearanceLabel(footer, UIFontTextStyleCaption1, NO);
    heading.textColor = description.textColor = UIColor.secondaryLabelColor;
    UIStackView *section = [[UIStackView alloc] initWithArrangedSubviews:@[[self inset:heading], control, [self inset:description]]];
    section.axis = UILayoutConstraintAxisVertical;
    section.spacing = LWGroupSpacing;
    return section;
}

/**
 Lines up headings, captions and choices with the text inside the full-width switch row.
 @param view Text or a row of previews.
 @return A full-width container with a leading inset.
 */
- (UIStackView *)inset:(UIView *)view {
    UIStackView *container = [[UIStackView alloc] initWithArrangedSubviews:@[view]];
    container.axis = UILayoutConstraintAxisVertical;
    container.alignment = UIStackViewAlignmentLeading;
    container.layoutMarginsRelativeArrangement = YES;
    container.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(0, LWInset, 0, LWInset);
    return container;
}

/**
 Binds the displayed order to explicit preference values.
 @param group The preference changed by this row.
 @param selected Stored value to highlight.
 @param titles Localized labels in display order.
 @param values Preference values in the same order.
 @return A row with exactly one selected choice.
 */
- (UIStackView *)choices:(LWPreviewGroup)group selected:(NSInteger)selected titles:(NSArray<NSString *> *)titles values:(NSArray<NSNumber *> *)values {
    UIStackView *row = UIStackView.new;
    row.spacing = LWChoiceSpacing;
    row.distribution = UIStackViewDistributionFillEqually;
    for (NSUInteger index = 0; index < titles.count; index++) {
        LWAppearanceChoice *choice = [[LWAppearanceChoice alloc] initWithTitle:titles[index] group:group value:values[index].integerValue];
        choice.selected = choice.value == selected;
        [choice addTarget:self action:@selector(selectChoice:) forControlEvents:UIControlEventTouchUpInside];
        [row addArrangedSubview:choice];
    }
    NSLayoutConstraint *width = [row.widthAnchor constraintEqualToConstant:LWPreviewSize.width];
    width.priority = UILayoutPriorityDefaultHigh;
    width.active = YES;
    [self.choiceWidths addObject:width];
    return [self inset:row];
}

/// Keep the same controls and focus when the content size or available width changes.
- (void)viewWillLayoutSubviews {
    [super viewWillLayoutSubviews];
    CGFloat available = CGRectGetWidth(self.view.safeAreaLayoutGuide.layoutFrame) - 4 * LWInset;
    if (available <= 0) return;
    UIContentSizeCategory size = self.traitCollection.preferredContentSizeCategory;
    BOOL largeText = UIContentSizeCategoryCompareToCategory(size, UIContentSizeCategoryLarge) == NSOrderedDescending;
    for (NSLayoutConstraint *constraint in self.choiceWidths) {
        UIStackView *row = constraint.firstItem;
        NSUInteger count = row.arrangedSubviews.count;
        CGFloat width = count * LWPreviewSize.width + (count - 1) * LWChoiceSpacing;
        BOOL vertical = largeText || width > available;
        row.axis = vertical ? UILayoutConstraintAxisVertical : UILayoutConstraintAxisHorizontal;
        row.alignment = vertical ? UIStackViewAlignmentFill : UIStackViewAlignmentTop;
        constraint.constant = vertical ? available : width;
    }
}

/**
 Updates only the selected group. A theme change also previews the new style on this sheet.
 @param choice The activated preview.
 */
- (void)selectChoice:(LWAppearanceChoice *)choice {
    if (choice.selected) return;
    UIStackView *row = (UIStackView *)choice.superview;
    UINavigationController *sheet = self.navigationController;
    LWCrossfade(choice.group == LWPreviewStyle && sheet ? sheet.view : row);
    switch (choice.group) {
        case LWPreviewStyle:
            self.preferences.interfaceStyle = choice.value;
            sheet.overrideUserInterfaceStyle = self.preferences.interfaceStyle;
            break;
        case LWPreviewCovers: self.preferences.grayscaleCovers = choice.value; break;
        case LWPreviewPlayer: self.preferences.playerColor = choice.value; break;
        case LWPreviewControls: self.preferences.tintsPlayerDecorations = choice.value; break;
    }
    for (LWAppearanceChoice *item in row.arrangedSubviews) item.selected = item == choice;
}

/// The shared property posts the playback notification and leaves the selected style intact.
- (void)toggleAnalyzer:(UISwitch *)sender {
    self.preferences.defaults.showsSpectrumAnalyzer = sender.on;
}

/// The switch stays accessible as a single labeled control even when its title wraps.
- (UIView *)analyzerRow {
    UILabel *title = LWAppearanceLabel(LWSettingsText(@"Show Spectrum in Player", @"Analyzer switch"), UIFontTextStyleBody, NO);
    title.isAccessibilityElement = NO;
    UISwitch *toggle = UISwitch.new;
    toggle.on = self.preferences.defaults.showsSpectrumAnalyzer;
    toggle.accessibilityLabel = title.text;
    [toggle addTarget:self action:@selector(toggleAnalyzer:) forControlEvents:UIControlEventValueChanged];
    [toggle setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[title, toggle]];
    row.alignment = UIStackViewAlignmentCenter;
    row.spacing = LWChoiceSpacing;
    row.backgroundColor = UIColor.secondarySystemGroupedBackgroundColor;
    const CGFloat cornerRadius = 20;
    row.layer.cornerRadius = cornerRadius;
    row.layoutMarginsRelativeArrangement = YES;
    row.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(LWGroupSpacing, LWInset, LWGroupSpacing, LWInset);
    [row.heightAnchor constraintGreaterThanOrEqualToConstant:LWSettingsRowHeight].active = YES;
    return row;
}

@end
