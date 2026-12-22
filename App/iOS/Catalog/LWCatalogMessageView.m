#import "LWCatalogMessageView.h"

/// Insets, vertical rhythm and button height follow mockups 32, 43 and 47.
static const CGFloat LWMessageMargin = 20;
/// Distance between the title and supporting text.
static const CGFloat LWMessageGap = 12;
/// Keep the recovery action visually separate from the explanation.
static const CGFloat LWActionGap = 44;
/// A full-width recovery button can grow beyond this height at larger sizes.
static const CGFloat LWActionHeight = 52;
/// The illustration is decorative. All information is repeated in the heading.
static const CGFloat LWMessageSymbolSize = 46;

@implementation LWCatalogMessageView

+ (NSString *)favoriteFailure {
    return NSLocalizedString(@"Couldn’t save favorites.", @"Pending choices remain visible until retry");
}

+ (UIButton *)retryButtonWithTarget:(id)target action:(SEL)action {
    /// VoiceOver reads the explanation and action as one control.
    UIButtonConfiguration *config = UIButtonConfiguration.plainButtonConfiguration;
    config.title = NSLocalizedString(@"Try Again", @"Retry catalog load");
    config.subtitle = self.favoriteFailure;
    config.subtitleLineBreakMode = NSLineBreakByWordWrapping;
    config.titleAlignment = UIButtonConfigurationTitleAlignmentCenter;
    /// A target action lets the caller retry even when the last favorite is gone.
    UIButton *retry = [UIButton buttonWithConfiguration:config primaryAction:nil];
    [retry addTarget:target action:action forControlEvents:UIControlEventTouchUpInside];
    return retry;
}

- (instancetype)initWithMessage:(LWCatalogMessage)message target:(id)target action:(SEL)action {
    self = [super initWithFrame:CGRectZero];
    if (!self) return nil;
    self.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    /// A heading is always present, including next to an indeterminate indicator.
    UILabel *title = UILabel.new;
    title.font = [UIFont preferredFontForTextStyle:UIFontTextStyleTitle2];
    title.font = [UIFont fontWithDescriptor:[title.font.fontDescriptor fontDescriptorWithSymbolicTraits:UIFontDescriptorTraitBold] size:0];
    title.accessibilityTraits |= UIAccessibilityTraitHeader;
    /// The optional detail stays at body size to keep errors readable.
    UILabel *detail = UILabel.new;
    detail.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    detail.textColor = UIColor.secondaryLabelColor;
    for (UILabel *label in @[title, detail]) {
        label.textAlignment = NSTextAlignmentCenter;
        label.adjustsFontForContentSizeCategory = YES;
        label.numberOfLines = 0;
    }
    /// Loading alone uses a spinner. Other cases supply a symbol and action.
    NSString *symbol = nil;
    /// A full-width capsule uses foreground and background colors in reverse in both appearances.
    UIButtonConfiguration *button = UIButtonConfiguration.filledButtonConfiguration;
    button.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    button.baseBackgroundColor = UIColor.labelColor;
    button.baseForegroundColor = UIColor.systemBackgroundColor;
    button.titleLineBreakMode = NSLineBreakByWordWrapping;
    switch (message) {
        case LWCatalogMessageLoading:
            title.text = NSLocalizedString(@"Loading podcasts…", @"First catalog request");
            break;
        case LWCatalogMessageUnavailable:
            symbol = @"wifi.slash";
            title.text = NSLocalizedString(@"No Connection", @"Catalog unavailable");
            detail.text = NSLocalizedString(@"Couldn’t load podcasts.", @"First request failed");
            break;
        case LWCatalogMessageEmpty:
            symbol = @"square.grid.2x2";
            title.text = NSLocalizedString(@"No Podcasts", @"Empty catalog");
            break;
        case LWCatalogMessageNoFavorites:
            symbol = @"hand.thumbsup";
            title.text = NSLocalizedString(@"No Favorites Yet", @"Empty favorites tab");
            detail.text = NSLocalizedString(@"Tap the thumb to follow a podcast.", @"How to add favorites");
            button.title = NSLocalizedString(@"All Podcasts", @"Switch to the full catalog");
            break;
        case LWCatalogMessageNoResults:
            symbol = @"magnifyingglass";
            title.text = NSLocalizedString(@"No Results", @"No podcast matches the search");
            detail.text = NSLocalizedString(@"Try a different search term.", @"Empty search explanation");
            button.title = NSLocalizedString(@"Clear Search", @"Restore the full catalog");
            break;
        case LWCatalogMessageNoLive:
            symbol = @"dot.radiowaves.left.and.right";
            title.text = NSLocalizedString(@"No One Is Live Right Now", @"Empty live filter");
            detail.text = NSLocalizedString(@"Live shows appear here.", @"Empty live filter explanation");
            button.title = NSLocalizedString(@"All Podcasts", @"Switch to the full catalog");
            break;
    }
    /// The content extends past the frame when wrapping requires more height than is available.
    UIStackView *stack = UIStackView.new;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = LWMessageGap;
    [self addSubview:stack];
    if (symbol) {
        /// The symbol retains its intrinsic aspect ratio across the width of the stack.
        UIImageView *icon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:symbol withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:LWMessageSymbolSize]]];
        icon.contentMode = UIViewContentModeCenter;
        icon.tintColor = UIColor.tertiaryLabelColor;
        icon.isAccessibilityElement = NO;
        [stack addArrangedSubview:icon];
    } else {
        /// The loading indicator ends when the owner removes this view.
        UIActivityIndicatorView *spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleLarge];
        [spinner startAnimating];
        [stack addArrangedSubview:spinner];
    }
    [stack setCustomSpacing:2 * LWMessageGap afterView:stack.arrangedSubviews.firstObject];
    [stack addArrangedSubview:title];
    if (detail.text.length) [stack addArrangedSubview:detail];
    if (symbol) {
        if (!button.title) button.title = NSLocalizedString(@"Try Again", @"Retry catalog load");
        /// Only a usable action is added to the visual and accessibility hierarchy.
        UIButton *recovery = [UIButton buttonWithConfiguration:button primaryAction:nil];
        [recovery addTarget:target action:action forControlEvents:UIControlEventTouchUpInside];
        [recovery.heightAnchor constraintGreaterThanOrEqualToConstant:LWActionHeight].active = YES;
        [stack setCustomSpacing:LWActionGap afterView:stack.arrangedSubviews.lastObject];
        [stack addArrangedSubview:recovery];
    }
    /// Prefer a single viewport, but never compress the message or recovery action to fit.
    NSLayoutConstraint *fit = [self.contentLayoutGuide.heightAnchor constraintEqualToAnchor:self.frameLayoutGuide.heightAnchor];
    fit.priority = UILayoutPriorityDefaultLow;
    [NSLayoutConstraint activateConstraints:@[
        [self.contentLayoutGuide.widthAnchor constraintEqualToAnchor:self.frameLayoutGuide.widthAnchor],
        [self.contentLayoutGuide.heightAnchor constraintGreaterThanOrEqualToAnchor:self.frameLayoutGuide.heightAnchor], fit,
        [stack.leadingAnchor constraintEqualToAnchor:self.contentLayoutGuide.leadingAnchor constant:LWMessageMargin],
        [stack.trailingAnchor constraintEqualToAnchor:self.contentLayoutGuide.trailingAnchor constant:-LWMessageMargin],
        [stack.topAnchor constraintGreaterThanOrEqualToAnchor:self.contentLayoutGuide.topAnchor constant:LWMessageMargin],
        [stack.centerYAnchor constraintEqualToAnchor:self.contentLayoutGuide.centerYAnchor]
    ]];
    return self;
}

@end
