//
//  Created by Frank Gregor on 23/03/2017.
//  Copyright © 2017 LAYERED. All rights reserved.
//

#import "LWUserInfoView.h"

#import "NSImage+Playable.h"
#import "NSTextField+Tools.h"

// One size for the picture and for the view that shows it. Two of them meant a 128 point image
// drawn into a 64 point view, so only its middle was ever visible.
static const CGFloat kAvatarEdgeLength = 64.0;

@interface LWUserInfoView ()
@property (nonatomic, strong) NSImageView *avatar;
@property (nonatomic, strong) NSButton *logoutButton;
@property (nonatomic, strong) NSButton *userDeleteButton;
@end

@implementation LWUserInfoView

- (instancetype)init {
    self = [super init];
    if (!self) return nil;

    [self setupUI];

    return self;
}

// MARK: - Setup

- (void)setupUI {
    let user = PFUser.currentUser;

    // A stack rather than a page of constraints. It gives every row its natural height, which is what
    // keeps the panel right when somebody turns the system's text size up.
    let details = [NSStackView stackViewWithViews:@[
        [self avatarViewForUser:user],
        [self fieldWithLabel:NSLocalizedString(@"Username", @"TextField Label") value:user.username],
        [self fieldWithLabel:NSLocalizedString(@"Email Address", @"TextField Label") value:user.email]
    ]];
    details.orientation = NSUserInterfaceLayoutOrientationVertical;
    details.alignment = NSLayoutAttributeCenterX;
    details.spacing = kOuterEdgeMargin / 2;
    details.translatesAutoresizingMaskIntoConstraints = NO;
    [self addSubview:details];

    // The avatar wants a little more air under it than the two rows of text want between them.
    [details setCustomSpacing:kOuterEdgeMargin afterView:details.views.firstObject];

    self.userDeleteButton = [self buttonWithTitle:NSLocalizedString(@"Delete Account", @"Button Title")
                                           action:@selector(handleUserDeleteButtonAction:)];
    self.logoutButton = [self buttonWithTitle:NSLocalizedString(@"Logout", @"Button Title")
                                       action:@selector(handleLogoutButtonAction:)];

    let actions = NSStackView.new;
    actions.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    actions.translatesAutoresizingMaskIntoConstraints = NO;
    [actions addView:self.userDeleteButton inGravity:NSStackViewGravityLeading];
    [actions addView:self.logoutButton inGravity:NSStackViewGravityTrailing];
    [self addSubview:actions];

    [NSLayoutConstraint activateConstraints:@[
        [details.topAnchor constraintEqualToAnchor:self.topAnchor constant:kOuterEdgeMargin],
        [details.centerXAnchor constraintEqualToAnchor:self.centerXAnchor],
        [details.leadingAnchor constraintGreaterThanOrEqualToAnchor:self.leadingAnchor constant:kOuterEdgeMargin],
        [details.trailingAnchor constraintLessThanOrEqualToAnchor:self.trailingAnchor constant:-kOuterEdgeMargin],

        [actions.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:kOuterEdgeMargin],
        [actions.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-kOuterEdgeMargin],
        [actions.bottomAnchor constraintEqualToAnchor:self.bottomAnchor constant:-kOuterEdgeMargin],
        [actions.topAnchor constraintGreaterThanOrEqualToAnchor:details.bottomAnchor constant:kOuterEdgeMargin]
    ]];
}

// This panel only ever opens for somebody who is signed in, so the picture says who rather than
// whether. Where there is none, the same symbol the title bar shows stands in its place.
- (NSImageView *)avatarViewForUser:(PFUser *)user {
    let placeholder = [NSImage hierarchicalSymbolNamed:@"person.circle"
                                             inkHeight:kAvatarEdgeLength
                                                 color:NSColor.secondaryLabelColor
                                           description:NSLocalizedString(@"Account", @"Toolbar avatar")];

    let avatar = [NSImageView imageViewWithImage:placeholder];
    avatar.translatesAutoresizingMaskIntoConstraints = NO;
    avatar.imageFrameStyle = NSImageFrameNone;
    avatar.imageScaling = NSImageScaleProportionallyUpOrDown;
    avatar.wantsLayer = YES;
    avatar.layer.cornerRadius = kAvatarEdgeLength / 2;
    avatar.layer.masksToBounds = YES;
    self.avatar = avatar;

    [NSLayoutConstraint activateConstraints:@[
        [avatar.widthAnchor constraintEqualToConstant:kAvatarEdgeLength],
        [avatar.heightAnchor constraintEqualToAnchor:avatar.widthAnchor]
    ]];

    if (user.email) {
        @weakify(self);
        [LWUserManager.sharedManager avatarImageForUser:user withPlaceholderImage:placeholder completion:^(NSImage *fetchedImage) {
            @strongify(self);
            self.avatar.image = fetchedImage;
        }];
    }

    return avatar;
}

// What a field is called sits above what it says, one held back and one at full strength. Both colours
// come from the system, so they follow the appearance rather than staying the same grey in both.
- (NSStackView *)fieldWithLabel:(NSString *)label value:(NSString *)value {
    let labelField = NSTextField.playableLabel;
    labelField.font = [NSFont systemFontOfSize:NSFont.smallSystemFontSize];
    labelField.textColor = NSColor.secondaryLabelColor;
    labelField.stringValue = label;
    labelField.alignment = NSTextAlignmentCenter;

    let valueField = NSTextField.playableLabel;
    valueField.font = [NSFont systemFontOfSize:NSFont.systemFontSize weight:NSFontWeightSemibold];
    valueField.textColor = NSColor.labelColor;
    valueField.stringValue = (value ?: @"");
    valueField.alignment = NSTextAlignmentCenter;
    valueField.lineBreakMode = NSLineBreakByTruncatingMiddle;

    let field = [NSStackView stackViewWithViews:@[ labelField, valueField ]];
    field.orientation = NSUserInterfaceLayoutOrientationVertical;
    field.alignment = NSLayoutAttributeCenterX;
    field.spacing = 0.0;

    return field;
}

- (NSButton *)buttonWithTitle:(NSString *)title action:(SEL)action {
    let button = [NSButton buttonWithTitle:title target:self action:action];
    button.translatesAutoresizingMaskIntoConstraints = NO;

    return button;
}

// MARK: - Actions

- (void)handleLogoutButtonAction:(NSButton *)sender {
    [self.delegate userInfoViewControllerWantsLogoutAction];
}

- (void)handleUserDeleteButtonAction:(NSButton *)sender {
    [self.delegate userInfoViewControllerWantsUserDeleteAction];
}

@end
