#import "LWAboutViewController.h"
#import "LWAboutContent.h"
#import "LWSettingsUI.h"

/// About-specific text comes from the same class bundle as the Markdown documents.
#define LWAboutText(key, comment) NSLocalizedStringFromTableInBundle(key, @"About", [NSBundle bundleForClass:LWAboutContent.class], comment)

/// The two push destinations appear above the story in iPhone screen 35.
typedef NS_ENUM(NSInteger, LWAboutRow) {
    /// The first destination lists the author's other projects.
    LWAboutRowProjects,
    /// The second destination is also available directly from Settings.
    LWAboutRowAcknowledgments,
    /// Upper bound for the navigation section.
    LWAboutRowCount
};

/// The icon spans approximately 240 pixels in the threefold iPhone reference.
static const CGFloat LWIconSide = 80;
/// Round the unmasked bundle image to match the corners on screen 35.
static const CGFloat LWIconRadius = 18;
/// The identity lines form a compact group at the default text size.
static const CGFloat LWIdentitySpacing = 6;
/// Separate blocks of prose and leave the same inset around the identity.
static const CGFloat LWBlockSpacing = 16;
/// Screen 35 leaves a larger gap between the last row and the story heading.
static const CGFloat LWReadingInset = 40;
/// The reference gives each body line additional leading.
static const CGFloat LWStoryLeading = 3;

/// Returns the same localized label for the row and its pushed page.
static NSString *LWProjectsTitle(void) {
    return LWAboutText(@"Projects", @"Page listing other projects");
}

/// Both entry points use the same localized navigation title.
static NSString *LWCreditsTitle(void) {
    return LWSettingsText(@"Acknowledgments", @"Credits and licenses");
}

/**
 Creates a wrapping label that follows the listener's preferred text size.
 @param text Localized copy or verbatim license text.
 @param style System text style for the label's role.
 @param color Adaptive primary or secondary label color.
 @return A multiline label ready for a vertical stack.
 */
static UILabel *LWAboutLabel(NSString *text, UIFontTextStyle style, UIColor *color) {
    /// No line limit keeps the notices complete at accessibility sizes.
    UILabel *label = UILabel.new;
    label.numberOfLines = 0;
    label.font = [UIFont preferredFontForTextStyle:style];
    label.adjustsFontForContentSizeCategory = YES;
    label.textColor = color;
    label.text = text;
    return label;
}

/**
 Identifies document sections for VoiceOver's heading navigation.
 @param title Localized section name or library name.
 @return A secondary heading that wraps at large text sizes.
 */
static UILabel *LWAboutHeading(NSString *title) {
    /// Headings keep the body size and distinguish themselves by weight.
    UILabel *label = LWAboutLabel(title, UIFontTextStyleHeadline, UIColor.secondaryLabelColor);
    label.accessibilityTraits |= UIAccessibilityTraitHeader;
    return label;
}

/**
 Places a self-sizing stack outside the grouped rows, within the section's text margins.
 @param stack Vertical stack containing the identity or document.
 @param top Space above the first line or image, in points.
 @return A section header or footer that grows with its contents.
 */
static UIView *LWAboutSection(UIStackView *stack, CGFloat top) {
    /// A transparent section leaves the grouped background visible around the document.
    UITableViewHeaderFooterView *section = [[UITableViewHeaderFooterView alloc] initWithReuseIdentifier:nil];
    section.backgroundConfiguration = UIBackgroundConfiguration.clearConfiguration;
    section.isAccessibilityElement = NO;
    section.userInteractionEnabled = YES;
    stack.axis = UILayoutConstraintAxisVertical;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [section.contentView addSubview:stack];
    /// Use the table's directional margins for both portrait and landscape.
    UILayoutGuide *margins = section.contentView.layoutMarginsGuide;
    [NSLayoutConstraint activateConstraints:@[
        [stack.leadingAnchor constraintEqualToAnchor:margins.leadingAnchor],
        [stack.trailingAnchor constraintEqualToAnchor:margins.trailingAnchor],
        [stack.topAnchor constraintEqualToAnchor:section.contentView.topAnchor constant:top],
        [stack.bottomAnchor constraintEqualToAnchor:section.contentView.bottomAnchor constant:-LWBlockSpacing]
    ]];
    return section;
}

/// Returns the installed app's localized identity, including its staging name and icon.
static LWAboutContent *LWInstalledIdentity(void) {
    NSBundle *app = NSBundle.mainBundle;
    /// Localized keys override only the matching entries from the built property list.
    NSMutableDictionary *info = app.infoDictionary.mutableCopy ?: NSMutableDictionary.new;
    if (app.localizedInfoDictionary) [info addEntriesFromDictionary:app.localizedInfoDictionary];
    return [[LWAboutContent alloc] initWithInfo:info];
}

/// Both secondary pages open external destinations. Only the software list has a heading and notices.
@interface LWAboutLinksViewController : UITableViewController
/// The same ordered links supply both the visible labels and the actions.
@property (nonatomic, copy) NSArray<LWAboutLink *> *links;
/// The projects list starts immediately with its first row.
@property (nonatomic, copy) NSString *heading;
@end

@implementation LWAboutLinksViewController

/**
 Prepares one destination without opening a browser or loading the view.
 @param title Localized navigation title.
 @param heading Optional localized section title for software credits.
 @param links Ordered project or library destinations.
 @return A new inset list for a push on the current stack.
 */
- (instancetype)initWithTitle:(NSString *)title heading:(NSString *)heading links:(NSArray<LWAboutLink *> *)links {
    self = [super initWithStyle:UITableViewStyleInsetGrouped];
    if (self) {
        self.title = title;
        _heading = [heading copy];
        _links = [links copy];
    }
    return self;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return self.links.count;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    return self.heading;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    /// Only library links supply a short license in the value position.
    LWAboutLink *link = self.links[indexPath.row];
    /// The external arrow distinguishes these links from the two internal pushes.
    UITableViewCell *cell = LWSettingsCell(link.name, link.license, nil);
    /// The accessibility link trait already conveys the arrow's meaning.
    UIImageView *arrow = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"arrow.up.right"]];
    arrow.tintColor = UIColor.secondaryLabelColor;
    arrow.isAccessibilityElement = NO;
    cell.accessoryView = arrow;
    cell.accessibilityTraits |= UIAccessibilityTraitLink;
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:LWMotionForView(tableView) != LWViewMotionNone];
    [UIApplication.sharedApplication openURL:self.links[indexPath.row].URL options:@{} completionHandler:nil];
}

- (UIView *)tableView:(UITableView *)tableView viewForFooterInSection:(NSInteger)section {
    /// Keep the original legal text available even when the device is offline.
    UIStackView *notices = UIStackView.new;
    notices.spacing = LWBlockSpacing;
    for (LWAboutLink *link in self.links) {
        if (!link.notice.length) continue;
        [notices addArrangedSubview:LWAboutHeading(link.name)];
        [notices addArrangedSubview:LWAboutLabel(link.notice, UIFontTextStyleBody, UIColor.labelColor)];
    }
    return notices.arrangedSubviews.count ? LWAboutSection(notices, LWReadingInset) : nil;
}

@end

@implementation LWAboutViewController

- (instancetype)init {
    self = [super initWithStyle:UITableViewStyleInsetGrouped];
    if (self) {
        self.title = LWSettingsText(@"About Playable", @"App information");
        self.navigationItem.backButtonDisplayMode = UINavigationItemBackButtonDisplayModeMinimal;
    }
    return self;
}

+ (UIImage *)appIcon {
    /// The primary icon is packaged by the active target's asset compiler.
    NSString *name = LWInstalledIdentity().iconName;
    return name.length ? [UIImage imageNamed:name inBundle:NSBundle.mainBundle withConfiguration:nil] : nil;
}

+ (UITableViewController *)acknowledgmentsViewController {
    /// The class bundle contains the original legal resources in the app and hostless tests.
    NSBundle *bundle = [NSBundle bundleForClass:LWAboutContent.class];
    return [[LWAboutLinksViewController alloc] initWithTitle:LWCreditsTitle() heading:LWAboutText(@"Software", @"Included libraries")
                                                     links:[LWAboutContent acknowledgmentsInBundle:bundle]];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return LWAboutRowCount;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    /// Both destinations use the same disclosure and minimum height as Settings.
    BOOL projects = indexPath.row == LWAboutRowProjects;
    /// Only the destination title and its leading symbol differ between these rows.
    UITableViewCell *cell = LWSettingsCell(projects ? LWProjectsTitle() : LWCreditsTitle(), nil, projects ? @"square.stack" : @"heart");
    cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    /// Follow the same Reduce Motion policy as the root of the sheet.
    LWViewMotion motion = LWMotionForView(tableView);
    [tableView deselectRowAtIndexPath:indexPath animated:motion != LWViewMotionNone];
    /// Build just the selected page, keeping the sheet's current navigation controller.
    UIViewController *page = indexPath.row == LWAboutRowAcknowledgments ? [LWAboutViewController acknowledgmentsViewController]
        : [[LWAboutLinksViewController alloc] initWithTitle:LWProjectsTitle() heading:nil
                                                     links:[LWAboutContent projectsInBundle:[NSBundle bundleForClass:LWAboutContent.class]]];
    if (motion == LWViewMotionFade) LWCrossfade(self.navigationController.view);
    [self.navigationController pushViewController:page animated:motion == LWViewMotionMove];
}

- (UIView *)tableView:(UITableView *)tableView viewForHeaderInSection:(NSInteger)section {
    /// Resolve version and build each time the page is constructed.
    LWAboutContent *identity = LWInstalledIdentity();
    /// Center the icon without stretching it across the available label width.
    UIStackView *stack = UIStackView.new;
    stack.alignment = UIStackViewAlignmentCenter;
    stack.spacing = LWIdentitySpacing;
    UIImage *image = LWAboutViewController.appIcon;
    if (image) {
        /// The name immediately below already identifies the icon to VoiceOver.
        UIImageView *icon = [[UIImageView alloc] initWithImage:image];
        icon.isAccessibilityElement = NO;
        icon.layer.cornerCurve = kCACornerCurveContinuous;
        icon.layer.cornerRadius = LWIconRadius;
        icon.clipsToBounds = YES;
        [icon.widthAnchor constraintEqualToConstant:LWIconSide].active = YES;
        [icon.heightAnchor constraintEqualToConstant:LWIconSide].active = YES;
        [stack addArrangedSubview:icon];
        [stack setCustomSpacing:LWBlockSpacing afterView:icon];
    }
    /// The app name is the only title in the identity block.
    UILabel *name = LWAboutLabel(identity.name, UIFontTextStyleTitle1, UIColor.labelColor);
    /// Keep the preferred title font if its family has no bold variant.
    UIFontDescriptor *bold = [name.font.fontDescriptor fontDescriptorWithSymbolicTraits:UIFontDescriptorTraitBold];
    if (bold) name.font = [UIFont fontWithDescriptor:bold size:0];
    [stack addArrangedSubview:name];
    [stack addArrangedSubview:LWAboutLabel(@"LAYERED", UIFontTextStyleHeadline, UIColor.secondaryLabelColor)];
    if (identity.version.length) [stack addArrangedSubview:LWAboutLabel(identity.version, UIFontTextStyleBody, UIColor.secondaryLabelColor)];
    [stack addArrangedSubview:LWAboutLabel(identity.copyright, UIFontTextStyleBody, UIColor.secondaryLabelColor)];
    for (UIView *line in stack.arrangedSubviews) {
        if ([line isKindOfClass:UILabel.class]) ((UILabel *)line).textAlignment = NSTextAlignmentCenter;
    }
    return LWAboutSection(stack, LWBlockSpacing);
}

- (UIView *)tableView:(UITableView *)tableView viewForFooterInSection:(NSInteger)section {
    /// The outer list owns scrolling. The text view owns selection and inline links.
    UITextView *story = UITextView.new;
    story.backgroundColor = UIColor.clearColor;
    story.editable = NO;
    story.selectable = YES;
    story.scrollEnabled = NO;
    story.textContainerInset = UIEdgeInsetsZero;
    story.textContainer.lineFragmentPadding = 0;
    /// Apply typography without replacing the Markdown link attributes.
    NSMutableAttributedString *text = [[LWAboutContent storyInBundle:[NSBundle bundleForClass:LWAboutContent.class]] mutableCopy];
    /// Extra leading keeps the long paragraphs readable at phone widths.
    NSMutableParagraphStyle *paragraph = NSMutableParagraphStyle.new;
    paragraph.lineSpacing = LWStoryLeading;
    [text addAttribute:NSParagraphStyleAttributeName value:paragraph range:NSMakeRange(0, text.length)];
    story.attributedText = text;
    story.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    story.adjustsFontForContentSizeCategory = YES;
    story.textColor = UIColor.labelColor;
    /// The story remains on the About page, below the two navigation rows.
    UIStackView *stack = UIStackView.new;
    stack.spacing = LWBlockSpacing;
    [stack addArrangedSubview:LWAboutHeading(LWAboutText(@"The Story of Podlive", @"Heading above the full story"))];
    [stack addArrangedSubview:story];
    return LWAboutSection(stack, LWReadingInset);
}

@end
