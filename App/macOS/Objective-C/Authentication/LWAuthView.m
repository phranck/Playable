//
//  Created by Frank Gregor on 31/03/2017.
//  Copyright © 2017 LAYERED. All rights reserved.
//

#import "LWAuthView.h"
#import "NSImage+Playable.h"
#import "NSButton+Tools.h"
#import "NSTextField+Tools.h"

static const CGFloat kApplicationIconEdgeLength = 64.0;

// A login form is read, not worked in, so it stays the width of a comfortable line of text however wide
// the window behind it is. Stated as a constraint rather than as a frame, because a frame is a starting
// value that anything laying the view out may overrule, and this is not a starting value.
static const CGFloat kFormWidth = 400.0;

// What the two words on either side of the form point at. A symbol rather than an arrow typed into the
// title, so it follows the system's own drawing and reads the right way round in a right to left script.
static NSString *const kBackSymbolName = @"arrow.left";
static NSString *const kForwardSymbolName = @"arrow.right";

@interface LWAuthView ()
@property (nonatomic, strong) NSImageView *appIcon;
@property (nonatomic, strong) NSStackView *form;
@property (nonatomic, strong) NSStackView *footer;
@property (nonatomic, strong) NSStackView *links;
@end

@implementation LWAuthView

// MARK: - Setup

// Everything stands in one column, and the column is bound to the view's edges. The sizes come from
// the controls themselves: what a text field needs is what a text field knows, and the form grows with
// the sheet rather than being frozen at whatever size it happened to be built in.
- (void)setupUI {
    let applicationIcon = NSImage.applicationIcon;
    applicationIcon.size = NSMakeSize(kApplicationIconEdgeLength, kApplicationIconEdgeLength);

    _appIcon = [NSImageView imageViewWithImage:applicationIcon];
    _appIcon.translatesAutoresizingMaskIntoConstraints = NO;

    _headline = [self labelWithFont:[NSFont boldSystemFontOfSize:18.0] color:NSColor.labelColor];
    _headlineSubtext = [self labelWithFont:[NSFont systemFontOfSize:NSFont.systemFontSize]
                                     color:NSColor.secondaryLabelColor];
    _headlineSubtext.usesSingleLineMode = NO;
    _headlineSubtext.maximumNumberOfLines = 0;

    let rows = [NSMutableArray arrayWithArray:@[ _appIcon, _headline, _headlineSubtext ]];

    if (self.authType == LWAuthenticationTypeLogin || self.authType == LWAuthenticationTypeSignup) {
        _username = [self fieldWithPlaceholder:NSLocalizedString(@"Your Username", @"Username Textfield Placeholder String") secure:NO];
        _password = [self fieldWithPlaceholder:NSLocalizedString(@"Your Password", @"Password Textfield Placeholder String") secure:YES];
        [rows addObject:_username];
        [rows addObject:_password];
    }

    if (self.authType == LWAuthenticationTypeSignup || self.authType == LWAuthenticationTypeForgotPassword) {
        _email = [self fieldWithPlaceholder:NSLocalizedString(@"Your Email Address", @"Email Textfield Placeholder String") secure:NO];
        [rows addObject:_email];
    }

    _form = [NSStackView stackViewWithViews:rows];
    _form.orientation = NSUserInterfaceLayoutOrientationVertical;
    _form.alignment = NSLayoutAttributeCenterX;
    _form.spacing = kInnerEdgeMargin;
    _form.translatesAutoresizingMaskIntoConstraints = NO;

    // The column keeps its own height rather than growing into whatever is left. The view is laid out
    // by autoresizing from the navigation controller, so it arrives at a height of its own, and a stack
    // that gives way would push the buttons to the foot of it instead of under the fields.
    [_form setContentHuggingPriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationVertical];
    [self addSubview:_form];

    [_form setCustomSpacing:kInnerEdgeDoubleMargin afterView:_headlineSubtext];
    [_form setCustomSpacing:kInnerEdgeMargin afterView:_appIcon];

    [self setupFooter];
    [self setupConstraints];
    [self setupResponderChain];
}

// The row along the bottom: what cancels on the left, what carries on at the right, and the way out of
// this form beside them.
- (void)setupFooter {
    _cancelButton = [self buttonWithTitle:NSLocalizedString(@"Cancel", @"Button Label")];
    _cancelButton.keyEquivalent = @"\E";

    _actionButton = [self buttonWithTitle:[self actionButtonTitle]];
    _actionButton.keyEquivalent = @"\r";

    _switchButton = [self buttonWithTitle:@""];
    _switchButton.bezelStyle = NSBezelStyleAccessoryBarAction;

    _authProgress = NSProgressIndicator.new;
    _authProgress.translatesAutoresizingMaskIntoConstraints = NO;
    _authProgress.indeterminate = YES;
    _authProgress.style = NSProgressIndicatorStyleSpinning;
    _authProgress.displayedWhenStopped = NO;
    _authProgress.controlSize = NSControlSizeSmall;

    _footer = NSStackView.new;
    _footer.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    _footer.spacing = kInnerEdgeMargin;
    _footer.translatesAutoresizingMaskIntoConstraints = NO;
    [_footer addView:_cancelButton inGravity:NSStackViewGravityLeading];
    [_footer addView:_authProgress inGravity:NSStackViewGravityCenter];
    [_footer addView:_actionButton inGravity:NSStackViewGravityTrailing];
    [self addSubview:_footer];

    if (self.authType == LWAuthenticationTypeLogin) {
        _forgetPasswordButton = [self buttonWithTitle:NSLocalizedString(@"Forgot Password", @"Button Title")];
        _forgetPasswordButton.bezelStyle = NSBezelStyleAccessoryBarAction;
        [self showSymbolNamed:kBackSymbolName onButton:_forgetPasswordButton];
    }

    // A second row under the buttons, holding the ways out of this form. Empty for the sign-up and the
    // password reset, which have only the one.
    _links = NSStackView.new;
    _links.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    _links.translatesAutoresizingMaskIntoConstraints = NO;
    if (_forgetPasswordButton) {
        [_links addView:_forgetPasswordButton inGravity:NSStackViewGravityLeading];
    }
    [_links addView:_switchButton inGravity:NSStackViewGravityTrailing];
    [self addSubview:_links];
    let links = _links;

    // What carries on stands directly under what was filled in. The ways out of the form sit in the two
    // bottom corners, so whatever height the form is given lands between the two rows rather than
    // pushing the buttons away from the fields.
    [NSLayoutConstraint activateConstraints:@[
        [links.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:kOuterEdgeMargin],
        [links.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-kOuterEdgeMargin],
        [links.topAnchor constraintGreaterThanOrEqualToAnchor:_footer.bottomAnchor constant:kOuterEdgeMargin],
        [links.bottomAnchor constraintEqualToAnchor:self.bottomAnchor constant:-kOuterEdgeMargin]
    ]];
}

- (void)setupConstraints {
    [NSLayoutConstraint activateConstraints:@[
        [self.widthAnchor constraintEqualToConstant:kFormWidth],

        [self.form.topAnchor constraintEqualToAnchor:self.topAnchor constant:kOuterEdgeMargin],
        [self.form.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:kOuterEdgeMargin],
        [self.form.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-kOuterEdgeMargin],

        [self.appIcon.widthAnchor constraintEqualToConstant:kApplicationIconEdgeLength],
        [self.appIcon.heightAnchor constraintEqualToAnchor:self.appIcon.widthAnchor],

        [self.footer.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:kOuterEdgeMargin],
        [self.footer.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-kOuterEdgeMargin],
        [self.footer.topAnchor constraintEqualToAnchor:self.form.bottomAnchor constant:kInnerEdgeDoubleMargin]
    ]];

    // The fields and the headline take the whole width the column offers; the icon keeps its own size.
    for (NSView *row in self.form.views) {
        if (row == self.appIcon) {
            continue;
        }

        [[row.widthAnchor constraintEqualToAnchor:self.form.widthAnchor] setActive:YES];
    }
}

- (void)setupResponderChain {
    self.username.nextKeyView     = self.password;
    self.password.nextKeyView     = self.email;
    self.email.nextKeyView        = self.cancelButton;
    self.cancelButton.nextKeyView = self.actionButton;
    self.actionButton.nextKeyView = self.username;
}

// MARK: - Custom Accessors

- (void)setAuthType:(LWAuthenticationType)authType {
    _authType = authType;
    [self setupUI];
}

// Which way the switch button leads decides both its mark and which corner it stands in: what goes back
// sits on the left and points left, what carries on sits on the right and points right. The caller sets
// a title and says which it is, rather than typing an arrow into the title.
- (void)setSwitchesBack:(BOOL)switchesBack {
    _switchesBack = switchesBack;

    [self showSymbolNamed:(switchesBack ? kBackSymbolName : kForwardSymbolName) onButton:self.switchButton];

    if (!self.links) {
        return;
    }

    [self.links removeView:self.switchButton];
    [self.links addView:self.switchButton
              inGravity:(switchesBack ? NSStackViewGravityLeading : NSStackViewGravityTrailing)];
}

// MARK: - Helper

// Left as a template, with no colour baked in. A button tints a template image with the colour its own
// state calls for and dims it when it is disabled, which a symbol carrying its own colours cannot do.
- (void)showSymbolNamed:(NSString *)symbolName onButton:(NSButton *)button {
    let symbol = [NSImage imageWithSystemSymbolName:symbolName accessibilityDescription:button.title];
    let configuration = [NSImageSymbolConfiguration configurationWithPointSize:NSFont.smallSystemFontSize
                                                                       weight:NSFontWeightSemibold];

    button.image = [symbol imageWithSymbolConfiguration:configuration] ?: symbol;
    button.imagePosition = ([symbolName isEqualToString:kBackSymbolName]
                            ? NSImageLeading
                            : NSImageTrailing);
}

- (NSString *)actionButtonTitle {
    switch (self.authType) {
        case LWAuthenticationTypeLogin:          return NSLocalizedString(@"Login", @"Button Title");
        case LWAuthenticationTypeSignup:         return NSLocalizedString(@"Signup", @"Button Title");
        case LWAuthenticationTypeForgotPassword: return NSLocalizedString(@"Reset", @"Button Title");
    }
}

- (NSTextField *)labelWithFont:(NSFont *)font color:(NSColor *)color {
    let label = NSTextField.playableLabel;
    label.font = font;
    label.textColor = color;
    label.alignment = NSTextAlignmentCenter;

    return label;
}

- (__kindof NSTextField *)fieldWithPlaceholder:(NSString *)placeholder secure:(BOOL)secure {
    let field = (secure ? NSSecureTextField.new : NSTextField.new);
    field.translatesAutoresizingMaskIntoConstraints = NO;
    field.font = [NSFont systemFontOfSize:NSFont.systemFontSize];
    field.bezelStyle = NSTextFieldRoundedBezel;
    field.textColor = NSColor.controlTextColor;
    field.placeholderString = placeholder;

    return field;
}

- (NSButton *)buttonWithTitle:(NSString *)buttonTitle {
    let button = [NSButton buttonWithTitle:buttonTitle actionHandler:nil];
    button.translatesAutoresizingMaskIntoConstraints = NO;
    button.controlSize = NSControlSizeRegular;

    return button;
}

@end
