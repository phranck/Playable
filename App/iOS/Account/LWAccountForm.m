#import "LWAccountForm.h"
#import "../Catalog/LWArtworkLoader.h"
#import "../Catalog/LWCatalogViewController.h"

UIImage *LWAccountSymbol(NSString *name, UIColor *color) {
    return [UIImage systemImageNamed:name withConfiguration:[UIImageSymbolConfiguration configurationWithHierarchicalColor:color]];
}

/// The field group starts 48 pixels from both edges in the threefold reference.
static const CGFloat LWGroupMargin = 16;
/// The primary capsule starts 12 pixels inside the group at threefold scale.
static const CGFloat LWButtonInset = 4;
/// Each input row in the review occupies 162 pixels at threefold scale.
static const CGFloat LWRowHeight = 54;
/// Reserve one line for feedback so the primary action stays in place on failure.
static const CGFloat LWFeedbackHeight = 46;
/// The primary action spans 156 pixels at threefold scale.
static const CGFloat LWButtonHeight = 52;
/// Profile and app artwork use different bounds in the review.
static const CGFloat LWPortraitEdge = 86;
/// The app artwork brings its own rounded corners.
static const CGFloat LWIconEdge = 70;

/**
 Builds a wrapping Dynamic Type label. The stack supplies the available width.
 @param text Initial text, empty for the error slot.
 @param style Semantic system font for this role.
 @param color Adaptive foreground for the current appearance.
 @returns A centered, nontruncating label.
 */
static UILabel *LWAccountLabel(NSString *text, UIFontTextStyle style, UIColor *color) {
    /// A large content size expands the scrollable stack vertically.
    UILabel *label = UILabel.new;
    label.text = text;
    label.textAlignment = NSTextAlignmentCenter;
    label.numberOfLines = 0;
    label.font = [UIFont preferredFontForTextStyle:style];
    label.adjustsFontForContentSizeCategory = YES;
    label.textColor = color;
    return label;
}

/**
 Apply the same structure to fields and read-only profile rows.
 @param symbol System glyph identifying the row.
 @param content Editable field or a pair of labels.
 @param separated Whether another row precedes this one.
 @returns An inset row with a separator outside the text's layout bounds.
 */
static UIView *LWAccountRow(NSString *symbol, UIView *content, BOOL separated) {
    /// Reserve equal leading space for every symbol, regardless of its intrinsic width.
    UIImageView *icon = [[UIImageView alloc] initWithImage:LWAccountSymbol(symbol, UIColor.labelColor)];
    icon.contentMode = UIViewContentModeScaleAspectFit;
    icon.tintColor = UIColor.labelColor;
    icon.isAccessibilityElement = NO;
    [icon.widthAnchor constraintEqualToConstant:24].active = YES;
    /// The minimum height matches the mocks while larger text can increase it.
    UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[icon, content]];
    row.alignment = UIStackViewAlignmentCenter;
    row.spacing = 12;
    row.layoutMarginsRelativeArrangement = YES;
    row.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(10, 18, 10, 18);
    [row.heightAnchor constraintGreaterThanOrEqualToConstant:LWRowHeight].active = YES;
    if (separated) {
        /// Use the same inset as the group so the separator clears the rounded edge.
        UIView *line = UIView.new;
        line.translatesAutoresizingMaskIntoConstraints = NO;
        line.backgroundColor = UIColor.separatorColor;
        [row addSubview:line];
        [NSLayoutConstraint activateConstraints:@[
            [line.leadingAnchor constraintEqualToAnchor:row.leadingAnchor constant:LWGroupMargin],
            [line.trailingAnchor constraintEqualToAnchor:row.trailingAnchor constant:-LWGroupMargin],
            [line.topAnchor constraintEqualToAnchor:row.topAnchor],
            [line.heightAnchor constraintEqualToConstant:0.5]
        ]];
    }
    return row;
}

/**
 Show a value next to its name on a single line.
 @param name Localized row label.
 @param value Account value, never a password.
 @returns A horizontal pair with a flexible value column.
 */
static UIStackView *LWProfileValue(NSString *name, NSString *value) {
    /// The name keeps its natural width and leaves the rest of the row to the value.
    UILabel *title = LWAccountLabel(name, UIFontTextStyleBody, UIColor.labelColor);
    title.textAlignment = NSTextAlignmentNatural;
    [title setContentHuggingPriority:UILayoutPriorityDefaultHigh forAxis:UILayoutConstraintAxisHorizontal];
    /// A long address loses its middle, so its beginning and domain stay readable. VoiceOver reads all of it.
    UILabel *detail = LWAccountLabel(value, UIFontTextStyleBody, UIColor.secondaryLabelColor);
    detail.textAlignment = NSTextAlignmentRight;
    detail.numberOfLines = 1;
    detail.lineBreakMode = NSLineBreakByTruncatingMiddle;
    [detail setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
    /// Spacing keeps the two columns distinct even with a long email address.
    UIStackView *pair = [[UIStackView alloc] initWithArrangedSubviews:@[title, detail]];
    pair.spacing = 8;
    pair.alignment = UIStackViewAlignmentCenter;
    return pair;
}

/**
 Configure the keyboard and password manager for the field's role.
 @param title Localized placeholder and permanent VoiceOver name.
 @param type Username, password, new password or email.
 @returns An empty text field that preserves the user's spelling and case.
 */
static UITextField *LWAccountField(NSString *title, UITextContentType type) {
    /// The field remains the same object during validation and retry.
    UITextField *field = UITextField.new;
    field.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    field.adjustsFontForContentSizeCategory = YES;
    field.textContentType = type;
    field.secureTextEntry = [type isEqual:UITextContentTypePassword] || [type isEqual:UITextContentTypeNewPassword];
    field.keyboardType = [type isEqual:UITextContentTypeEmailAddress] ? UIKeyboardTypeEmailAddress : UIKeyboardTypeDefault;
    field.autocapitalizationType = UITextAutocapitalizationTypeNone;
    field.autocorrectionType = UITextAutocorrectionTypeNo;
    field.spellCheckingType = UITextSpellCheckingTypeNo;
    field.accessibilityLabel = title;
    field.attributedPlaceholder = [[NSAttributedString alloc] initWithString:title attributes:@{NSForegroundColorAttributeName:UIColor.labelColor}];
    [field setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
    return field;
}

/**
 Create a text action with a minimum touch target and room for larger labels.
 @param title Localized initial title.
 @param primary Select the filled capsule for the main action or a plain link otherwise.
 @returns An unbound button that the controller connects to its target.
 */
static UIButton *LWAccountButton(NSString *title, BOOL primary) {
    /// A configuration keeps progress and title together at every text size.
    UIButtonConfiguration *config = primary ? UIButtonConfiguration.filledButtonConfiguration : UIButtonConfiguration.plainButtonConfiguration;
    config.title = title;
    config.titleLineBreakMode = NSLineBreakByWordWrapping;
    config.titleAlignment = UIButtonConfigurationTitleAlignmentCenter;
    config.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    config.baseForegroundColor = primary ? UIColor.systemBackgroundColor : UIColor.labelColor;
    config.baseBackgroundColor = primary ? UIColor.labelColor : UIColor.clearColor;
    config.imagePadding = 12;
    config.titleTextAttributesTransformer = ^NSDictionary *(NSDictionary *attributes) {
        /// Both navigation links and the primary action use the same headline weight.
        NSMutableDictionary *styled = attributes.mutableCopy;
        styled[NSFontAttributeName] = [UIFont preferredFontForTextStyle:UIFontTextStyleHeadline];
        return styled;
    };
    /// Keep a full-size target even if the label fits on a single short line.
    UIButton *button = [UIButton buttonWithConfiguration:config primaryAction:nil];
    button.titleLabel.adjustsFontForContentSizeCategory = YES;
    [button.heightAnchor constraintGreaterThanOrEqualToConstant:LWButtonHeight].active = YES;
    return button;
}

/// The feedback slot remains mounted so an error never replaces a text field.
@interface LWAccountForm ()
/// Idle title restored after a retry or progress indicator.
@property (nonatomic, copy) NSString *actionTitle;
/// Local image or fallback, bound to this page's immutable identity.
@property (nonatomic, strong) UIImageView *portrait;
@end

@implementation LWAccountForm
- (instancetype)initWithOperation:(LWAccountOperation)operation profile:(LWAccountProfile *)profile appIcon:(UIImage *)appIcon {
    self = [super initWithFrame:CGRectZero];
    if (!self) return nil;
    _operation = operation;
    _profile = profile;
    self.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    self.keyboardDismissMode = UIScrollViewKeyboardDismissModeInteractive;
    /// All elements share the same scrolling surface when the keyboard reduces the viewport.
    UIStackView *column = UIStackView.new;
    column.translatesAutoresizingMaskIntoConstraints = NO;
    column.axis = UILayoutConstraintAxisVertical;
    [self addSubview:column];
    [self addHeaderTo:column appIcon:appIcon];
    [column addArrangedSubview:self.fieldGroup];
    _feedback = LWAccountLabel(@"", UIFontTextStyleHeadline, UIColor.systemRedColor);
    [_feedback.heightAnchor constraintGreaterThanOrEqualToConstant:LWFeedbackHeight].active = YES;
    [column addArrangedSubview:_feedback];
    [self addActionsTo:column];
    [NSLayoutConstraint activateConstraints:@[
        [column.leadingAnchor constraintEqualToAnchor:self.contentLayoutGuide.leadingAnchor constant:LWGroupMargin],
        [column.trailingAnchor constraintEqualToAnchor:self.contentLayoutGuide.trailingAnchor constant:-LWGroupMargin],
        [column.widthAnchor constraintEqualToAnchor:self.frameLayoutGuide.widthAnchor constant:-2 * LWGroupMargin],
        [column.topAnchor constraintEqualToAnchor:self.contentLayoutGuide.topAnchor constant:profile ? 60 : 34],
        [column.bottomAnchor constraintEqualToAnchor:self.contentLayoutGuide.bottomAnchor constant:-LWGroupMargin]
    ]];
    return self;
}

/**
 Build the app or profile heading once for this page.
 @param column Vertical content stack.
 @param appIcon App artwork supplied by the presenter for the credential forms.
 */
- (void)addHeaderTo:(UIStackView *)column appIcon:(UIImage *)appIcon {
    /// An empty container centers the artwork without stretching it to the width of the stack.
    UIView *holder = UIView.new;
    _portrait = [[UIImageView alloc] initWithImage:self.profile ? LWAccountSymbol(@"person.circle", UIColor.secondaryLabelColor) : appIcon];
    _portrait.translatesAutoresizingMaskIntoConstraints = NO;
    _portrait.contentMode = self.profile ? UIViewContentModeScaleAspectFit : UIViewContentModeScaleAspectFill;
    _portrait.tintColor = UIColor.secondaryLabelColor;
    _portrait.clipsToBounds = YES;
    /// The app artwork already has the corners of this iOS version.
    _portrait.layer.cornerRadius = self.profile ? LWPortraitEdge / 2 : 0;
    _portrait.layer.cornerCurve = kCACornerCurveContinuous;
    [holder addSubview:_portrait];
    [NSLayoutConstraint activateConstraints:@[
        [_portrait.centerXAnchor constraintEqualToAnchor:holder.centerXAnchor],
        [_portrait.widthAnchor constraintEqualToConstant:self.profile ? LWPortraitEdge : LWIconEdge],
        [_portrait.heightAnchor constraintEqualToAnchor:_portrait.widthAnchor],
        [_portrait.topAnchor constraintEqualToAnchor:holder.topAnchor],
        [_portrait.bottomAnchor constraintEqualToAnchor:holder.bottomAnchor]
    ]];
    [column addArrangedSubview:holder];
    [column setCustomSpacing:24 afterView:holder];
    [self loadPortrait];
    /// Profile pages show the account name and omit the explanation.
    NSString *heading = self.profile.username;
    /// Only guest forms require instructions.
    NSString *hint = nil;
    switch (self.operation) {
        case LWAccountLogin:
            heading = LWAccountText(@"Sign In", @"Login title and button");
            hint = LWAccountText(@"Sign in with your username.", @"Login hint");
            break;
        case LWAccountSignup:
            heading = LWAccountText(@"Sign Up", @"Registration title and button");
            hint = LWAccountText(@"Create your Playable account.", @"Registration hint");
            break;
        case LWAccountReset:
            heading = LWAccountText(@"Reset Password", @"Password recovery title");
            hint = LWAccountText(@"We’ll email you a link.", @"Password recovery hint");
            break;
        default: break;
    }
    self.actionTitle = self.profile ? LWAccountText(@"Sign Out", @"Profile action") : heading;
    if (self.operation == LWAccountReset) self.actionTitle = LWAccountText(@"Send Link", @"Request a password reset email");
    /// Wrap the title on smaller screens and when Dynamic Type increases.
    UILabel *title = LWAccountLabel(heading, UIFontTextStyleTitle1, UIColor.labelColor);
    title.font = [UIFontMetrics.defaultMetrics scaledFontForFont:[UIFont boldSystemFontOfSize:25]];
    title.accessibilityTraits |= UIAccessibilityTraitHeader;
    [column addArrangedSubview:title];
    [column setCustomSpacing:hint ? 10 : 42 afterView:title];
    if (hint) {
        /// Explanatory copy keeps body size and uses secondary contrast.
        UILabel *instructions = LWAccountLabel(hint, UIFontTextStyleBody, UIColor.secondaryLabelColor);
        [column addArrangedSubview:instructions];
        [column setCustomSpacing:27 afterView:instructions];
    }
}

/// Keep the symbol until the image arrives, and for an account without one.
- (void)loadPortrait {
    if (!self.profile.avatarURL) return;
    /// Opening the page is a new attempt. Counting down stays clear of the catalog's revisions.
    static NSUInteger attempt = NSUIntegerMax;
    /// The page can close before the image arrives.
    __weak UIImageView *portrait = self.portrait;
    [LWArtworkLoader.shared loadURL:self.profile.avatarURL pixels:LWAccountAvatarPixels revision:attempt-- prefetch:NO completion:^(UIImage *photo) {
        if (!photo || !portrait) return;
        LWCrossfade(portrait);
        portrait.contentMode = UIViewContentModeScaleAspectFill;
        portrait.image = photo;
    }];
}

/**
 Establishes keyboard traversal order for the selected form.
 @returns A rounded group containing the editable fields or profile rows.
 */
- (UIStackView *)fieldGroup {
    /// The same rounded container encloses both read-only and editable content.
    UIStackView *group = UIStackView.new;
    group.axis = UILayoutConstraintAxisVertical;
    group.backgroundColor = UIColor.secondarySystemGroupedBackgroundColor;
    group.layer.cornerRadius = 20;
    group.layer.cornerCurve = kCACornerCurveContinuous;
    /// All forms use the same localized username label.
    NSString *name = LWAccountText(@"Username", @"Login name");
    /// Collect only fields that exist so the last Return key submits the correct form.
    NSMutableArray<UITextField *> *inputs = NSMutableArray.new;
    if (self.profile) {
        [group addArrangedSubview:LWAccountRow(@"person", LWProfileValue(name, self.profile.username), NO)];
        [group addArrangedSubview:LWAccountRow(@"envelope", LWProfileValue(LWAccountText(@"Email", @"Profile address"), self.profile.email), YES)];
    } else {
        if (self.operation != LWAccountReset) {
            _username = LWAccountField(name, UITextContentTypeUsername);
            _password = LWAccountField(LWAccountText(@"Password", @"Secure credential"), self.operation == LWAccountSignup ? UITextContentTypeNewPassword : UITextContentTypePassword);
            [inputs addObjectsFromArray:@[_username, _password]];
            [group addArrangedSubview:LWAccountRow(@"person", _username, NO)];
            [group addArrangedSubview:LWAccountRow(@"lock", _password, YES)];
        }
        if (self.operation != LWAccountLogin) {
            _email = LWAccountField(LWAccountText(@"Email Address", @"Address for registration or password reset"), UITextContentTypeEmailAddress);
            [inputs addObject:_email];
            [group addArrangedSubview:LWAccountRow(@"envelope", _email, _username != nil)];
        }
    }
    _fields = inputs.copy;
    for (UITextField *field in _fields) field.returnKeyType = field == _fields.lastObject ? UIReturnKeyGo : UIReturnKeyNext;
    return group;
}

/**
 Arrange the submit button and the links for this page.
 @param column Scrollable vertical stack containing the field group.
 */
- (void)addActionsTo:(UIStackView *)column {
    _primary = LWAccountButton(self.actionTitle, YES);
    /// Keep the capsule inset independently of the field group.
    UIStackView *wrapper = [[UIStackView alloc] initWithArrangedSubviews:@[_primary]];
    wrapper.layoutMarginsRelativeArrangement = YES;
    wrapper.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(0, LWButtonInset, 0, LWButtonInset);
    [column addArrangedSubview:wrapper];
    [column setCustomSpacing:self.profile ? 38 : 24 afterView:wrapper];
    /// Both child forms provide the same way back to login.
    NSString *link = LWAccountText(@"Back to Sign In", @"Return to login");
    if (self.operation == LWAccountLogin) {
        _forgotPassword = LWAccountButton(LWAccountText(@"Forgot Password?", @"Open password recovery"), NO);
        [column addArrangedSubview:_forgotPassword];
        [column setCustomSpacing:8 afterView:_forgotPassword];
        link = LWAccountText(@"Sign Up", @"Registration title and button");
    }
    _secondary = LWAccountButton(self.profile ? LWAccountText(@"Delete Account", @"Destructive profile action") : link, NO);
    if (self.profile) {
        /// The destructive action remains separate from ordinary logout.
        UIButtonConfiguration *config = _secondary.configuration;
        config.baseForegroundColor = UIColor.systemRedColor;
        _secondary.configuration = config;
    }
    [column addArrangedSubview:_secondary];
}

- (void)updateWithSession:(LWAccountSession *)session message:(NSString *)message {
    /// Recovery can resume only the failed step, even if a stale field still contains credentials.
    BOOL recovery = session.recovery != LWAccountIdle || session.pending == LWAccountSaveGuest || (!session.profile && session.pending == LWAccountLogout);
    /// A request freezes the fields, but navigation away from a guest form remains available.
    BOOL busy = session.pending != LWAccountIdle;
    /// Only the destructive button shows progress during deletion.
    BOOL deleting = session.pending == LWAccountDelete;
    /// Validation and keyboard submission share the same predicate.
    BOOL enabled = !busy && (recovery || self.profile || LWAccountCanSubmit(self.operation, self.username.text ?: @"", self.password.text ?: @"", self.email.text ?: @""));
    /// Only the login mockup replaces the primary title during submission.
    NSString *title = self.actionTitle;
    if (recovery) title = session.recovery ? LWAccountText(@"Try Again", @"Retry account cleanup") : LWAccountText(@"Sign Out", @"Profile action");
    if (session.pending == LWAccountLogin) title = LWAccountText(@"Signing In…", @"Login in progress");
    if (self.primary.enabled != enabled || self.primary.configuration.showsActivityIndicator != (busy && !deleting) ||
        self.secondary.configuration.showsActivityIndicator != deleting || ![self.feedback.text isEqualToString:message ?: @""] ||
        ![self.primary.configuration.title isEqualToString:title]) LWCrossfade(self);
    self.feedback.text = message ?: @"";
    for (UITextField *field in self.fields) field.enabled = !busy && !recovery;
    self.secondary.enabled = !recovery && (!self.profile || !busy);
    self.forgotPassword.enabled = !recovery;
    self.primary.enabled = enabled;
    /// Replace the configuration as a unit so the indicator never persists after failure.
    UIButtonConfiguration *primary = self.primary.configuration;
    primary.title = title;
    primary.showsActivityIndicator = busy && !deleting;
    self.primary.configuration = primary;
    /// Deletion is a separate action even while its result is outstanding.
    UIButtonConfiguration *secondary = self.secondary.configuration;
    secondary.showsActivityIndicator = deleting;
    self.secondary.configuration = secondary;
}
@end
