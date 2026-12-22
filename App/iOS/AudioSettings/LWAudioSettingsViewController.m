#import "LWAudioSettingsViewController.h"
#import "LWSoundSelectionViewController.h"
#import "LWCatalogViewController.h"

/// The two volume choices share the same order in compact and accessibility layouts.
static NSArray<NSString *> *LWVolumeTitles(void) {
    return @[LWAudioText(@"Global"), LWAudioText(@"Per Podcast")];
}

/**
 Builds a wrapping Dynamic Type label for a group or control.
 @param text Localized copy or an untranslated sound name.
 @param style Preferred style for the current text size.
 @param color Semantic foreground for this label's role.
 @returns A label which grows vertically when space is limited.
 */
static UILabel *LWAudioLabel(NSString *text, UIFontTextStyle style, UIColor *color) {
    /// Keep long mode names and the explanatory paragraph readable in both appearances.
    UILabel *label = [UILabel new];
    label.text = text;
    label.font = [UIFont preferredFontForTextStyle:style];
    label.textColor = color;
    label.numberOfLines = 0;
    label.adjustsFontForContentSizeCategory = YES;
    return label;
}

/**
 Aligns headers and explanatory text with the labels inside the rounded groups.
 @param label Text to inset, retaining the label as the accessibility element.
 @returns A layout wrapper with directional margins.
 */
static UIStackView *LWInsetAudioLabel(UILabel *label) {
    /// A stack forwards changes in the label's fitting height to the surrounding page.
    UIStackView *wrapper = [[UIStackView alloc] initWithArrangedSubviews:@[label]];
    wrapper.layoutMarginsRelativeArrangement = YES;
    wrapper.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(0, 16, 0, 16);
    return wrapper;
}

/**
 Gives each group a separate spoken heading and keeps its rows together.
 @param title Localized section heading.
 @param controls Volume selector or notification rows.
 @returns The heading and controls in reading order.
 */
static UIStackView *LWAudioSection(NSString *title, UIView *controls) {
    /// Headers use secondary emphasis without reducing the text size.
    UILabel *heading = LWAudioLabel(title, UIFontTextStyleHeadline, UIColor.secondaryLabelColor);
    heading.accessibilityTraits |= UIAccessibilityTraitHeader;
    /// The heading stays outside the group background.
    UIStackView *section = [[UIStackView alloc] initWithArrangedSubviews:@[LWInsetAudioLabel(heading), controls]];
    section.axis = UILayoutConstraintAxisVertical;
    section.spacing = 12;
    return section;
}

/**
 Protects the trailing symbol from compression as the adjacent label wraps.
 @param color Normal, secondary or disabled foreground.
 @returns A hierarchical indicator for a pushed selection list.
 */
static UIImageView *LWAudioDisclosure(UIColor *color) {
    /// Dynamic Type scales the symbol with the associated action.
    UIImageView *indicator = [[UIImageView alloc] initWithImage:LWAudioSymbol(@"chevron.up.chevron.down", color, UIFontTextStyleSubheadline)];
    indicator.adjustsImageSizeForAccessibilityContentSizeCategory = YES;
    [indicator setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [indicator setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    return indicator;
}

/// The root never owns a player, session, or speaker connection.
@interface LWAudioSettingsViewController ()
/// Shared by the root and every page it pushes.
@property (nonatomic, strong) LWAudioSettingsPreferences *preferences;
/// Stable scrolling content allows a return from a list without losing scroll position.
@property (nonatomic, strong) UIStackView *page;
/// The explanation changes immediately when the storage policy changes.
@property (nonatomic, strong) UILabel *explanation;
/// The last rendered content size determines when the volume layout needs rebuilding.
@property (nonatomic, copy) UIContentSizeCategory textSize;
@end

@implementation LWAudioSettingsViewController

- (instancetype)initWithDefaults:(NSUserDefaults *)defaults preview:(id<LWAudioSettingsPreview>)preview {
    self = [super initWithNibName:nil bundle:nil];
    if (!self) return nil;
    _preferences = [[LWAudioSettingsPreferences alloc] initWithDefaults:defaults preview:preview];
    self.title = LWAudioText(@"Audio");
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
    self.navigationItem.backButtonDisplayMode = UINavigationItemBackButtonDisplayModeMinimal;
    return self;
}

/// Create the scroll view once. The parent supplies the surrounding navigation bar.
- (void)viewDidLoad {
    [super viewDidLoad];
    self.page = LWAudioPage(self.view, 24);
    [self renderSettings];
}

/**
 Reflect selections made on the pushed page before the navigation transition starts.
 @param animated UIKit's navigation transition flag.
 */
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self renderSettings];
}

/**
 A preview never continues under a different page, even within the same navigation stack.
 @param animated UIKit's navigation transition flag.
 */
- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [self.preferences stopPreview];
}

/// Reflow the volume selector when a text size change makes segment titles too large.
- (void)viewWillLayoutSubviews {
    [super viewWillLayoutSubviews];
    if (![self.textSize isEqualToString:self.traitCollection.preferredContentSizeCategory]) [self renderSettings];
}

/// Both scope summaries and the volume selector read their current values from one domain.
- (void)renderSettings {
    self.textSize = self.traitCollection.preferredContentSizeCategory;
    for (UIView *section in self.page.arrangedSubviews) [section removeFromSuperview];
    /// Place the explanation after the selector in VoiceOver reading order.
    UIStackView *volume = LWAudioSection(LWAudioText(@"Save Volume Level"), [self volumeControl]);
    self.explanation = LWAudioLabel([self volumeDescription], UIFontTextStyleBody, UIColor.secondaryLabelColor);
    [volume addArrangedSubview:LWInsetAudioLabel(self.explanation)];
    [self.page addArrangedSubview:volume];
    [self.page addArrangedSubview:[self sectionForScope:LWAudioScopeFollowed]];
    [self.page addArrangedSubview:[self sectionForScope:LWAudioScopeOther]];
}

/// @returns The effect of changing podcasts under the currently selected policy.
- (NSString *)volumeDescription {
    return self.preferences.volumeMode == LWPlayerVolumeLevelPersistenceBehaviourGlobal
        ? LWAudioText(@"The same volume applies to all podcasts.")
        : LWAudioText(@"When you switch podcasts, the last saved volume for that podcast is restored.");
}

/// @returns Two single-line segments or wrapping rows for accessibility text sizes.
- (UIView *)volumeControl {
    if (UIContentSizeCategoryIsAccessibilityCategory(self.textSize)) {
        return LWAudioGroup(@[[self volumeChoice:LWPlayerVolumeLevelPersistenceBehaviourGlobal],
                              [self volumeChoice:LWPlayerVolumeLevelPersistenceBehaviourPerChannel]]);
    }
    /// The indices match the shared playback enumeration.
    UISegmentedControl *segments = [[UISegmentedControl alloc] initWithItems:LWVolumeTitles()];
    segments.selectedSegmentIndex = self.preferences.volumeMode;
    [segments.heightAnchor constraintGreaterThanOrEqualToConstant:46].active = YES;
    [segments setTitleTextAttributes:@{NSFontAttributeName: [UIFont preferredFontForTextStyle:UIFontTextStyleBody]} forState:UIControlStateNormal];
    [segments setTitleTextAttributes:@{NSFontAttributeName: [UIFont preferredFontForTextStyle:UIFontTextStyleHeadline]} forState:UIControlStateSelected];
    [segments addTarget:self action:@selector(changeVolume:) forControlEvents:UIControlEventValueChanged];
    return segments;
}

/**
 Changes only where the player remembers a level. The segment animates its own selection.
 @param sender Global or per-podcast segment that changed.
 */
- (void)changeVolume:(UISegmentedControl *)sender {
    self.preferences.volumeMode = sender.selectedSegmentIndex;
    LWCrossfade(self.explanation);
    self.explanation.text = [self volumeDescription];
}

/**
 Avoids truncating the two segment titles at accessibility sizes.
 @param mode One of the shared playback policies.
 @returns A wrapping choice with a visible and spoken selection state.
 */
- (UIButton *)volumeChoice:(LWPlayerVolumeLevelPersistenceBehaviour)mode {
    /// Reuse the segment title so the choice stays recognizable at any text size.
    UILabel *label = LWAudioLabel(LWVolumeTitles()[mode], UIFontTextStyleBody, UIColor.labelColor);
    /// Only the current policy is checked.
    UIImageView *mark = [[UIImageView alloc] initWithImage:LWAudioSymbol(@"checkmark", UIColor.labelColor, UIFontTextStyleBody)];
    mark.hidden = mode != self.preferences.volumeMode;
    [mark setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    /// The page owns this action through its button.
    __weak LWAudioSettingsViewController *owner = self;
    /// A dissolve keeps the change local even with Reduce Motion enabled.
    UIButton *choice = LWAudioButton(@[label, mark], 54, [UIAction actionWithHandler:^(__kindof UIAction *action) {
        owner.preferences.volumeMode = mode;
        LWCrossfade(owner.page);
        [owner renderSettings];
    }]);
    choice.accessibilityLabel = label.text;
    choice.selected = !mark.hidden;
    return choice;
}

/**
 Keeps the tone visible when silent while disabling just the selection action.
 @param scope Audience that owns both rows.
 @returns The mode and tone summary with an optional independent preview.
 */
- (UIView *)sectionForScope:(LWAudioScope)scope {
    /// Only the other audience permits suppressing a notification entirely.
    LWAudioAnnouncement mode = [self.preferences modeForScope:scope];
    /// The scope heading also distinguishes two identical choices for VoiceOver.
    NSString *title = LWAudioText(scope == LWAudioScopeFollowed ? @"Podcasts You Follow" : @"Every Other Podcast");
    /// Use the same description that receives the checkmark in the mode list.
    UILabel *message = LWAudioLabel(LWAudioModeTitle(mode), UIFontTextStyleBody, UIColor.labelColor);
    /// The page owns both actions through the section.
    __weak LWAudioSettingsViewController *owner = self;
    /// The first row always opens a list of supported modes.
    UIButton *modes = LWAudioButton(@[message, LWAudioDisclosure(UIColor.secondaryLabelColor)], 54,
        [UIAction actionWithHandler:^(__kindof UIAction *action) { [owner show:LWAudioSelectionMode scope:scope]; }]);
    modes.accessibilityIdentifier = scope == LWAudioScopeFollowed ? @"followed.mode" : @"other.mode";
    modes.accessibilityLabel = title;
    modes.accessibilityValue = message.text;
    /// The name stays visible in the disabled state to preserve the saved choice.
    LWAudioSettingsSound *sound = [self.preferences soundForScope:scope];
    /// Dim only the value and indicator, as the preview can still be active.
    UIColor *color = mode == LWAudioAnnouncementWithSound ? UIColor.labelColor : UIColor.tertiaryLabelColor;
    /// The left label expands to keep the value aligned to the trailing indicator.
    UILabel *label = LWAudioLabel(LWAudioText(@"Sound"), UIFontTextStyleBody, UIColor.labelColor);
    [label setContentHuggingPriority:UILayoutPriorityDefaultLow - 1 forAxis:UILayoutConstraintAxisHorizontal];
    /// Long text can wrap on either side at large accessibility sizes.
    UILabel *value = LWAudioLabel(sound.name, UIFontTextStyleBody, color);
    [value setContentCompressionResistancePriority:UILayoutPriorityDefaultHigh + 1 forAxis:UILayoutConstraintAxisHorizontal];
    value.textAlignment = NSTextAlignmentRight;
    /// A disabled button cannot navigate or silently overwrite the tone.
    UIButton *sounds = LWAudioButton(@[label, value, LWAudioDisclosure(color)], 54,
        [UIAction actionWithHandler:^(__kindof UIAction *action) { [owner show:LWAudioSelectionSound scope:scope]; }]);
    sounds.accessibilityIdentifier = scope == LWAudioScopeFollowed ? @"followed.sound" : @"other.sound";
    sounds.enabled = mode == LWAudioAnnouncementWithSound;
    sounds.accessibilityLabel = label.text;
    sounds.accessibilityValue = sound.name;
    return LWAudioSection(title, LWAudioGroup(@[modes, LWAudioPreviewRow(sounds, self.preferences, sound, NO)]));
}

/**
 Pushes a selection page on the caller's stack. No independent modal or toolbar is installed.
 @param selection The mode or tone list requested by the row.
 @param scope Audience whose settings the next page edits.
 */
- (void)show:(LWAudioSelection)selection scope:(LWAudioScope)scope {
    if (selection == LWAudioSelectionSound && [self.preferences modeForScope:scope] != LWAudioAnnouncementWithSound) return;
    /// Keep the system's back gesture and animated accessibility transitions.
    LWSoundSelectionViewController *list = [[LWSoundSelectionViewController alloc] initWithPreferences:self.preferences scope:scope selection:selection];
    /// Reduce Motion dissolves the navigation surface. Detached views update synchronously.
    LWViewMotion motion = LWMotionForView(self.view);
    if (motion == LWViewMotionFade) LWCrossfade(self.navigationController.view);
    [self.navigationController pushViewController:list animated:motion == LWViewMotionMove];
}
@end
