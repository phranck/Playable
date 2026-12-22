#import "LWSoundSelectionViewController.h"
#import "LWCatalogViewController.h"

/// Outer page inset and the text inset within each group, in points.
static const CGFloat LWAudioInset = 16;

NSString *LWAudioText(NSString *key) {
    return [[NSBundle bundleForClass:LWSoundSelectionViewController.class] localizedStringForKey:key value:key table:@"AudioSettings"];
}

NSString *LWAudioModeTitle(LWAudioAnnouncement mode) {
    switch (mode) {
        case LWAudioAnnouncementNone: return LWAudioText(@"Nothing");
        case LWAudioAnnouncementSilent: return LWAudioText(@"A notification");
        case LWAudioAnnouncementWithSound: return LWAudioText(@"A notification with a sound");
    }
    return LWAudioText(@"A notification");
}

UIStackView *LWAudioPage(UIView *view, CGFloat top) {
    view.backgroundColor = UIColor.systemGroupedBackgroundColor;
    /// Let UIKit adjust the available height when the settings sheet changes size.
    UIScrollView *scroll = [UIScrollView new];
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    [view addSubview:scroll];
    /// Constrain only the width so large type can extend below the fold.
    UIStackView *page = [UIStackView new];
    page.translatesAutoresizingMaskIntoConstraints = NO;
    page.axis = UILayoutConstraintAxisVertical;
    page.spacing = 32;
    [scroll addSubview:page];
    /// The navigation controller owns the top bar and any enclosing sheet.
    UILayoutGuide *safe = view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [scroll.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor],
        [scroll.topAnchor constraintEqualToAnchor:safe.topAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor],
        [page.topAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.topAnchor constant:top],
        [page.bottomAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.bottomAnchor constant:-LWAudioInset],
        [page.leadingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.leadingAnchor constant:LWAudioInset],
        [page.trailingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.trailingAnchor constant:-LWAudioInset],
        [page.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor constant:-2 * LWAudioInset]
    ]];
    return page;
}

UIStackView *LWAudioGroup(NSArray<UIView *> *rows) {
    /// Separators overlay the bottom pixel of a row so they do not increase its height.
    UIStackView *group = [[UIStackView alloc] initWithArrangedSubviews:rows];
    group.axis = UILayoutConstraintAxisVertical;
    group.backgroundColor = UIColor.secondarySystemGroupedBackgroundColor;
    group.layer.cornerRadius = 20;
    group.layer.cornerCurve = kCACornerCurveContinuous;
    group.clipsToBounds = YES;
    for (UIView *row in rows) {
        if (row == rows.lastObject) break;
        /// The inset aligns the line with the labels on either side.
        UIView *line = [UIView new];
        line.userInteractionEnabled = NO;
        line.translatesAutoresizingMaskIntoConstraints = NO;
        line.backgroundColor = UIColor.separatorColor;
        [group addSubview:line];
        [NSLayoutConstraint activateConstraints:@[
            [line.leadingAnchor constraintEqualToAnchor:group.leadingAnchor constant:LWAudioInset],
            [line.trailingAnchor constraintEqualToAnchor:group.trailingAnchor constant:-LWAudioInset],
            [line.bottomAnchor constraintEqualToAnchor:row.bottomAnchor],
            [line.heightAnchor constraintEqualToConstant:0.5]
        ]];
    }
    return group;
}

UIImage *LWAudioSymbol(NSString *name, UIColor *color, UIFontTextStyle style) {
    /// Keep the symbol's layers and preferred text size in one configuration.
    UIImageSymbolConfiguration *size = [UIImageSymbolConfiguration configurationWithTextStyle:style];
    return [UIImage systemImageNamed:name withConfiguration:[size configurationByApplyingConfiguration:
        [UIImageSymbolConfiguration configurationWithHierarchicalColor:color]]];
}

UIButton *LWAudioButton(NSArray<UIView *> *content, CGFloat height, UIAction *action) {
    /// A native button handles keyboard activation and VoiceOver independently of its sibling preview.
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    [button addAction:action forControlEvents:UIControlEventPrimaryActionTriggered];
    /// Extra height centers single lines. Larger fonts and long translations may wrap.
    UIStackView *line = [[UIStackView alloc] initWithArrangedSubviews:content];
    line.alignment = UIStackViewAlignmentCenter;
    line.spacing = 8;
    line.userInteractionEnabled = NO;
    line.translatesAutoresizingMaskIntoConstraints = NO;
    [button addSubview:line];
    /// A button with only custom subviews needs a preferred height as well as a minimum.
    NSLayoutConstraint *preferred = [button.heightAnchor constraintEqualToConstant:height];
    preferred.priority = UILayoutPriorityDefaultLow;
    preferred.active = YES;
    [NSLayoutConstraint activateConstraints:@[
        [button.heightAnchor constraintGreaterThanOrEqualToConstant:height],
        [line.leadingAnchor constraintEqualToAnchor:button.leadingAnchor constant:LWAudioInset],
        [line.trailingAnchor constraintEqualToAnchor:button.trailingAnchor constant:-LWAudioInset],
        [line.topAnchor constraintGreaterThanOrEqualToAnchor:button.topAnchor constant:6],
        [line.bottomAnchor constraintLessThanOrEqualToAnchor:button.bottomAnchor constant:-6],
        [line.centerYAnchor constraintEqualToAnchor:button.centerYAnchor]
    ]];
    return button;
}

UIView *LWAudioPreviewRow(UIButton *button, LWAudioSettingsPreferences *preferences, LWAudioSettingsSound *sound, BOOL compact) {
    if (!preferences.canPreview) return button;
    /// The whole trailing area plays just this tone, including when selection is disabled.
    UIButton *play = [UIButton buttonWithType:UIButtonTypeSystem];
    play.accessibilityIdentifier = [@"preview." stringByAppendingString:sound.fileName];
    play.accessibilityLabel = [NSString localizedStringWithFormat:LWAudioText(@"Preview %@"), sound.name];
    [play setImage:LWAudioSymbol(@"play.circle", compact ? UIColor.secondaryLabelColor : UIColor.labelColor,
                                 compact ? UIFontTextStyleBody : UIFontTextStyleTitle2) forState:UIControlStateNormal];
    [play.widthAnchor constraintEqualToConstant:64].active = YES;
    [play addAction:[UIAction actionWithHandler:^(__kindof UIAction *action) {
        [preferences previewSound:sound];
    }] forControlEvents:UIControlEventPrimaryActionTriggered];
    return [[UIStackView alloc] initWithArrangedSubviews:@[button, play]];
}

/// All state belongs to this page's audience. The list shares its output with the parent.
@interface LWSoundSelectionViewController ()
/// Current store, read again after every selection.
@property (nonatomic, strong) LWAudioSettingsPreferences *preferences;
/// Followed or other podcasts, fixed at construction.
@property (nonatomic) LWAudioScope scope;
/// Available announcement modes, or `nil` for the sound list.
@property (nonatomic, copy, nullable) NSArray<NSNumber *> *modes;
/// Ordered controls whose selected traits follow persisted state.
@property (nonatomic, copy) NSArray<UIButton *> *choices;
/// The corresponding checkmarks stay in the layout when transparent.
@property (nonatomic, copy) NSArray<UIImageView *> *marks;
@end

@implementation LWSoundSelectionViewController

- (instancetype)initWithPreferences:(LWAudioSettingsPreferences *)preferences scope:(LWAudioScope)scope selection:(LWAudioSelection)selection {
    self = [super initWithNibName:nil bundle:nil];
    if (!self) return nil;
    _preferences = preferences;
    _scope = scope;
    if (selection == LWAudioSelectionMode) _modes = [preferences modesForScope:scope];
    self.title = _modes ? LWAudioText(scope == LWAudioScopeFollowed ? @"Followed Podcasts" : @"Other Podcasts")
                        : LWAudioText(@"Notification Sound");
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
    return self;
}

/// Build the bounded list once. Selection updates keep VoiceOver focus and scroll position.
- (void)viewDidLoad {
    [super viewDidLoad];
    /// Modes start lower than the longer list of sounds.
    UIStackView *page = LWAudioPage(self.view, self.modes ? 40 : 14);
    /// The page has a single group, with optional playback siblings.
    NSMutableArray<UIView *> *rows = [NSMutableArray array];
    /// Only the selection controls receive the selected accessibility trait.
    NSMutableArray<UIButton *> *choices = [NSMutableArray array];
    /// Reserve a consistent trailing slot for the selected indicator.
    NSMutableArray<UIImageView *> *marks = [NSMutableArray array];
    /// Both lists use the order supplied by preferences.
    NSUInteger count = self.modes ? self.modes.count : LWAudioSettingsSound.sounds.count;
    /// Buttons live as long as their controller and must not retain it.
    __weak LWSoundSelectionViewController *owner = self;
    for (NSUInteger index = 0; index < count; index++) {
        /// The mode list never exposes per-row previews.
        LWAudioSettingsSound *sound = self.modes ? nil : LWAudioSettingsSound.sounds[index];
        /// A tone's proper name is independent of the current language.
        UILabel *label = [UILabel new];
        label.text = sound ? sound.name : LWAudioModeTitle(self.modes[index].integerValue);
        label.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
        label.adjustsFontForContentSizeCategory = YES;
        label.numberOfLines = 0;
        /// Match the blue tone check and neutral announcement check.
        UIImageView *mark = [[UIImageView alloc] initWithImage:LWAudioSymbol(@"checkmark", sound ? UIColor.systemBlueColor : UIColor.labelColor, UIFontTextStyleBody)];
        mark.adjustsImageSizeForAccessibilityContentSizeCategory = YES;
        [mark setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
        [mark setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
        /// Choosing a row never starts the preview or dismisses the page.
        UIButton *choice = LWAudioButton(@[label, mark], sound ? 44 : 54, [UIAction actionWithHandler:^(__kindof UIAction *action) {
            [owner chooseIndex:index];
        }]);
        choice.accessibilityIdentifier = sound ? sound.fileName : self.modes[index].stringValue;
        choice.accessibilityLabel = label.text;
        [choices addObject:choice];
        [marks addObject:mark];
        [rows addObject:sound ? LWAudioPreviewRow(choice, self.preferences, sound, YES) : choice];
    }
    self.choices = choices;
    self.marks = marks;
    [page addArrangedSubview:LWAudioGroup(rows)];
    [self updateSelection];
}

/**
 Commits the requested item before showing its checkmark.
 @param index Valid row in this page's immutable list.
 */
- (void)chooseIndex:(NSUInteger)index {
    if (self.modes) [self.preferences setMode:self.modes[index].integerValue forScope:self.scope];
    else [self.preferences setSound:LWAudioSettingsSound.sounds[index] forScope:self.scope];
    [self updateSelection];
}

/// Read the stored value so a rejected choice cannot move the checkmark.
- (void)updateSelection {
    /// Both lists have exactly one persisted choice or a valid default.
    NSUInteger checked = self.modes ? [self.modes indexOfObject:@([self.preferences modeForScope:self.scope])]
                                    : [LWAudioSettingsSound.sounds indexOfObject:[self.preferences soundForScope:self.scope]];
    /// Read the shared mode only once for the entire list.
    BOOL enabled = self.modes != nil || [self.preferences modeForScope:self.scope] == LWAudioAnnouncementWithSound;
    for (NSUInteger index = 0; index < self.choices.count; index++) {
        /// Keep the label and checkmark in sync for assistive technology.
        UIButton *choice = self.choices[index];
        choice.enabled = enabled;
        if (choice.selected != (index == checked)) LWCrossfade(choice);
        choice.selected = index == checked;
        self.marks[index].alpha = choice.selected ? 1 : 0;
        choice.accessibilityTraits = UIAccessibilityTraitButton | (choice.selected ? UIAccessibilityTraitSelected : 0)
            | (choice.enabled ? 0 : UIAccessibilityTraitNotEnabled);
    }
}

/**
 Stop the dedicated preview when leaving the list.
 @param animated UIKit's navigation transition flag.
 */
- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [self.preferences stopPreview];
}
@end
