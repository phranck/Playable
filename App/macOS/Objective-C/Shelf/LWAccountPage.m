//
//  LWAccountPage.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWAccountPage.h"
#import "LWConstants.h"
#import "LWInputField.h"
#import "LWPillButton.h"
#import "LWSettingsFlow.h"
#import "LWSettingsText.h"
#import "LWShelfMotion.h"
#import "LWShelfWindow.h"
#import "LWUserManager+Avatar.h"
#import "Macros.h"
#import "NSColor+Shelf.h"
#import "NSString+Tools.h"

static const NSUInteger kShortestName = 2, kShortestPassword = 2;
static const CGFloat kAvatarEdge = 48, kSmallButton = 28;
/// A sign for waiting appears only where it takes longer than this, in seconds.
static const NSTimeInterval kPatience = 0.4;

/// What the page asks for.
typedef NS_ENUM(NSInteger, LWAccountTask) {
    /// The overview of a signed in listener, or the fields for signing in.
    LWAccountTaskNone,
    LWAccountTaskCreate,
    LWAccountTaskReset,
    LWAccountTaskDelete
};

@implementation LWAccountPage {
    LWUserManager *_users;
    LWTransferRow *_transfer;
    LWAccountTask _task;
    NSArray<LWInputField *> *_fields;
    NSArray<LWPillButton *> *_buttons;
    NSTextField *_message;
    NSProgressIndicator *_waiting;
    /// Counts what was asked of the server, so a late answer changes nothing.
    NSUInteger _request;
    BOOL _isBusy;
    /// Greets a new listener until they ask for something else or leave the page, because each visit makes a new one.
    LWSettingsRow *_welcome;
}

- (instancetype)initWithUsers:(LWUserManager *)users transfer:(LWTransferRow *)transfer {
    if (!(self = [super initWithTitle:LWSettingsText(@"Account")])) return nil;

    _users = users;
    _transfer = transfer;
    @weakify(self);
    transfer.didResize = ^{ @strongify(self); [self arrange]; };
    for (NSNotificationName name in @[LWLogInSuccessNotification, LWSignUpSuccessNotification, LWLogOutNotification]) {
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(listenerDidChange) name:name object:nil];
    }
    [self show:LWAccountTaskNone];
    return self;
}

/// Somebody signed in or out elsewhere. What this page does itself, it shows itself.
- (void)listenerDidChange {
    @weakify(self);
    dispatch_async(dispatch_get_main_queue(), ^{
        @strongify(self);
        if (self && !self->_isBusy) [self show:LWAccountTaskNone];
    });
}

// MARK: - What stands on the page

- (void)show:(LWAccountTask)task {
    _task = task;
    if (task != LWAccountTaskNone || !_users.userIsAuthenticated) _welcome = nil;
    _isBusy = NO;
    _request++;
    _message = LWSettingsLabel(@"", 13.5, NSFontWeightMedium, NSColor.shelfTextColor);
    _message.hidden = YES;
    _waiting = NSProgressIndicator.new;
    _waiting.style = NSProgressIndicatorStyleSpinning;
    _waiting.controlSize = NSControlSizeSmall;
    _waiting.frame = NSMakeRect(0, 0, 16, LWPillHeight);
    _waiting.accessibilityLabel = LWSettingsText(@"Please wait");
    _waiting.hidden = YES;
    _fields = @[];
    _buttons = @[];

    if (self.window) LWShelfDissolve(self.layer, LWShelfFadeTime);
    let rows = _users.userIsAuthenticated ? [self rowsOfListener] : [self rowsOfGuest];
    self.rows = _transfer && task == LWAccountTaskNone ? [rows arrayByAddingObject:_transfer] : rows;
}

- (void)show:(LWAccountTask)task focus:(BOOL)isFocused {
    [self show:task];
    if (isFocused && _fields.count) [_fields.firstObject focus];
    else [self.window makeFirstResponder:self.heading];
}

- (LWPillButton *)button:(NSString *)title main:(BOOL)isMain action:(void (^)(LWAccountPage *page))action {
    let button = [[LWPillButton alloc] initWithTitle:title height:LWPillHeight];
    if (isMain) {
        button.fillColor = NSColor.shelfTextColor;
        button.letteringColor = NSColor.shelfPaperColor;
    }
    else button.weight = NSFontWeightRegular;
    @weakify(self);
    button.action = ^{
        @strongify(self);
        if (self) action(self);
    };
    _buttons = [_buttons arrayByAddingObject:button];
    return button;
}

- (LWPillButton *)cancelButton {
    return [self button:LWSettingsText(@"Cancel") main:NO action:^(LWAccountPage *page) { [page show:LWAccountTaskNone focus:NO]; }];
}

- (LWInputField *)field:(NSString *)name kind:(LWInputKind)kind submit:(void (^)(LWAccountPage *page))submit {
    let field = [[LWInputField alloc] initWithName:name kind:kind];
    @weakify(self);
    field.submit = ^{
        @strongify(self);
        if (self) submit(self);
    };
    _fields = [_fields arrayByAddingObject:field];
    return field;
}

/// The fields, the message below them, the buttons and the sign for waiting.
- (LWSettingsFlow *)flowWithButtons:(NSArray<LWPillButton *> *)buttons {
    let items = [NSMutableArray<NSView *> arrayWithArray:_fields];
    [items addObject:_message];
    [items addObjectsFromArray:buttons];
    [items addObject:_waiting];
    return [[LWSettingsFlow alloc] initWithItems:items];
}

- (NSArray<LWSettingsRow *> *)rowsOfGuest {
    let username = LWSettingsText(@"Username"), email = LWSettingsText(@"Email address"), password = LWSettingsText(@"Password");
    if (_task == LWAccountTaskReset) {
        void (^send)(LWAccountPage *) = ^(LWAccountPage *page) { [page resetPassword]; };
        [self field:email kind:LWInputKindEmail submit:send];
        let flow = [self flowWithButtons:@[[self button:LWSettingsText(@"Send link") main:YES action:send], [self cancelButton]]];
        return @[[[LWSettingsRow alloc] initWithTitle:LWSettingsText(@"Reset the password")
                                                 note:LWSettingsText(@"You get an email with a link for a new one.") control:flow]];
    }
    if (_task == LWAccountTaskCreate) {
        void (^create)(LWAccountPage *) = ^(LWAccountPage *page) { [page createAccount]; };
        [self field:username kind:LWInputKindUsername submit:create];
        [self field:email kind:LWInputKindEmail submit:create];
        [self field:password kind:LWInputKindNewPassword submit:create];
        let flow = [self flowWithButtons:@[[self button:LWSettingsText(@"Create account") main:YES action:create], [self cancelButton]]];
        return @[[[LWSettingsRow alloc] initWithTitle:LWSettingsText(@"Create an account")
                                                 note:LWSettingsText(@"What you have subscribed to stays.") control:flow]];
    }

    void (^signIn)(LWAccountPage *) = ^(LWAccountPage *page) { [page signIn]; };
    [self field:username kind:LWInputKindUsername submit:signIn];
    [self field:password kind:LWInputKindPassword submit:signIn];
    let flow = [self flowWithButtons:@[
        [self button:LWSettingsText(@"Sign in") main:YES action:signIn],
        [self button:LWSettingsText(@"Forgot password?") main:NO action:^(LWAccountPage *page) { [page show:LWAccountTaskReset focus:YES]; }]
    ]];
    let create = [self button:LWSettingsText(@"Create account") main:NO action:^(LWAccountPage *page) { [page show:LWAccountTaskCreate focus:YES]; }];
    return @[
        [[LWSettingsRow alloc] initWithTitle:LWSettingsText(@"Sign in") note:LWSettingsText(@"Then your subscriptions are the same on Mac and iPhone.") control:flow],
        [[LWSettingsRow alloc] initWithTitle:LWSettingsText(@"No account yet?") note:nil control:create]
    ];
}

- (NSArray<LWSettingsRow *> *)rowsOfListener {
    let name = _users.userEmail ?: _users.currentUser.username ?: @"";
    let title = [NSString stringWithFormat:LWSettingsText(@"Signed in as %@"), name];
    let username = _users.currentUser.username;
    var note = LWSettingsText(@"Your subscriptions are the same on Mac and iPhone.");
    // Signing in asks for the username, and nothing else tells it.
    if (username.length && ![username isEqualToString:name]) {
        note = [@[[NSString stringWithFormat:LWSettingsText(@"Your username is %@. You sign in with it."), username], note] componentsJoinedByString:@" "];
    }
    if (_task == LWAccountTaskDelete) {
        void (^delete)(LWAccountPage *) = ^(LWAccountPage *page) { [page deleteAccount]; };
        [self field:LWSettingsText(@"Password") kind:LWInputKindPassword submit:delete];
        let flow = [self flowWithButtons:@[[self button:LWSettingsText(@"Delete for good") main:YES action:delete], [self cancelButton]]];
        return @[
            [[LWSettingsRow alloc] initWithTitle:title note:note accessory:[self avatar] control:nil],
            [[LWSettingsRow alloc] initWithTitle:LWSettingsText(@"Delete the account")
                                            note:LWSettingsText(@"Your subscriptions go with it. Nobody can bring them back.") control:flow]
        ];
    }

    let flow = [self flowWithButtons:@[
        [self button:LWSettingsText(@"Sign out") main:NO action:^(LWAccountPage *page) { [page signOut]; }],
        [self button:LWSettingsText(@"Change password") main:NO action:^(LWAccountPage *page) { [page changePassword]; }]
    ]];
    let delete = [[LWPillButton alloc] initWithTitle:LWSettingsText(@"Delete …") height:kSmallButton];
    delete.accessibilityLabel = LWSettingsText(@"Delete the account");
    delete.weight = NSFontWeightRegular;
    @weakify(self);
    delete.action = ^{
        @strongify(self);
        [self show:LWAccountTaskDelete focus:YES];
    };
    _buttons = [_buttons arrayByAddingObject:delete];
    let rows = @[
        [[LWSettingsRow alloc] initWithTitle:title note:note accessory:[self avatar] control:flow],
        [[LWSettingsRow alloc] initWithTitle:LWSettingsText(@"Delete the account") note:nil accessory:delete control:nil]
    ];
    return _welcome ? [@[_welcome] arrayByAddingObjectsFromArray:rows] : rows;
}

/// The picture of the listener, or a sign for a person until it is there.
- (NSImageView *)avatar {
    let sign = [[NSImage imageWithSystemSymbolName:@"person.crop.circle.fill" accessibilityDescription:nil]
        imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPointSize:kAvatarEdge - 8 weight:NSFontWeightRegular]];
    let view = [NSImageView imageViewWithImage:sign];
    view.frame = NSMakeRect(0, 0, kAvatarEdge, kAvatarEdge);
    view.imageScaling = NSImageScaleProportionallyUpOrDown;
    view.contentTintColor = NSColor.shelfSecondaryTextColor;
    view.wantsLayer = YES;
    view.layer.cornerRadius = kAvatarEdge / 2;
    view.layer.masksToBounds = YES;
    view.accessibilityElement = NO;
    let placeholder = [[NSImage alloc] initWithSize:view.frame.size];
    @weakify(view);
    [_users avatarImageForUser:_users.currentUser withPlaceholderImage:placeholder completion:^(NSImage *image) {
        dispatch_async(dispatch_get_main_queue(), ^{
            @strongify(view);
            // The placeholder comes back first and is empty.
            if (image && image != placeholder) view.image = image;
        });
    }];
    return view;
}

// MARK: - Messages

- (void)say:(NSString *)message {
    _message.stringValue = message;
    _message.hidden = message.length == 0;
    [self arrange];
    if (!message.length) return;

    [self scrollMessageIntoView];
    LWShelfAnnounce(message, self);
}

- (void)scrollMessageIntoView { [_message scrollRectToVisible:NSInsetRect(_message.bounds, 0, -LWPillHeightLarge)]; }

/// Says what is missing and puts the cursor there.
- (void)say:(NSString *)message about:(LWInputKind)kind {
    [self say:message];
    for (LWInputField *field in _fields) if (field.kind == kind) [field focus];
}

/// The sentence for a failure that has the same meaning everywhere.
- (NSString *)sentenceForError:(NSError *)error {
    let isOffline = [error.domain isEqualToString:NSURLErrorDomain] || ([error.domain isEqualToString:PFParseErrorDomain] && error.code == kPFErrorConnectionFailed);
    return isOffline ? LWSettingsText(@"Playable cannot reach the server. Check your internet connection.")
                     : LWSettingsText(@"That did not work. Try again in a moment.");
}

- (void)fail:(NSError *)error sentences:(NSDictionary<NSNumber *, NSString *> *)sentences {
    [self setBusy:NO];
    let known = [error.domain isEqualToString:PFParseErrorDomain] ? sentences[@(error.code)] : nil;
    [self say:known ?: [self sentenceForError:error]];
}

// MARK: - Asking the server

- (void)setBusy:(BOOL)isBusy {
    _isBusy = isBusy;
    for (LWInputField *field in _fields) field.enabled = !isBusy;
    for (LWPillButton *button in _buttons) button.enabled = !isBusy;
    if (!isBusy) {
        [_waiting stopAnimation:nil];
        _waiting.hidden = YES;
        [self arrange];
        return;
    }

    [self.window makeFirstResponder:self.heading];
    [self say:@""];
    let request = _request;
    @weakify(self);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kPatience * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        @strongify(self);
        if (!self || !self->_isBusy || self->_request != request) return;

        self->_waiting.hidden = NO;
        [self->_waiting startAnimation:nil];
        [self arrange];
    });
}

/// Starts a request and answers with a check whether its answer still belongs to what the page shows.
- (BOOL (^)(void))begin {
    let request = ++_request;
    [self setBusy:YES];
    @weakify(self);
    return ^BOOL {
        @strongify(self);
        return self && self->_request == request;
    };
}

- (NSString *)textOf:(LWInputKind)kind {
    for (LWInputField *field in _fields) {
        if (field.kind != kind) continue;
        // A password may begin or end with a space.
        let isSecret = kind == LWInputKindPassword || kind == LWInputKindNewPassword;
        return isSecret ? field.text : [field.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    }
    return @"";
}

- (void)signIn {
    if (_isBusy) return;

    let username = [self textOf:LWInputKindUsername], password = [self textOf:LWInputKindPassword];
    if (!username.length) return [self say:LWSettingsText(@"Enter your username.") about:LWInputKindUsername];
    if (!password.length) return [self say:LWSettingsText(@"Enter your password.") about:LWInputKindPassword];

    let isCurrent = [self begin];
    [_users loginInBackgroundWithUsername:username password:password success:^(PFUser *user) {
        if (isCurrent()) [self show:LWAccountTaskNone focus:NO];
    } failure:^(NSError *error) {
        if (isCurrent()) [self fail:error sentences:@{@(kPFErrorObjectNotFound): LWSettingsText(@"The username or the password is wrong.")}];
    }];
}

- (void)createAccount {
    if (_isBusy) return;

    let username = [self textOf:LWInputKindUsername], email = [self textOf:LWInputKindEmail], password = [self textOf:LWInputKindNewPassword];
    if (username.length < kShortestName) return [self say:LWSettingsText(@"The username needs at least 2 characters.") about:LWInputKindUsername];
    if (!email.isValidEmailAddress) return [self say:LWSettingsText(@"This is not a valid email address.") about:LWInputKindEmail];
    if (password.length < kShortestPassword) return [self say:LWSettingsText(@"The password needs at least 2 characters.") about:LWInputKindNewPassword];

    let isCurrent = [self begin];
    [_users signupInBackgroundWithUsername:username password:password email:email success:^(PFUser *user) {
        if (isCurrent()) [self welcome:username email:email];
    } failure:^(NSError *error) {
        if (!isCurrent()) return;
        [self fail:error sentences:@{
            @(kPFErrorUsernameTaken): LWSettingsText(@"This username is taken."),
            @(kPFErrorUserEmailTaken): LWSettingsText(@"There is already an account with this email address."),
            @(kPFErrorInvalidEmailAddress): LWSettingsText(@"This is not a valid email address.")
        }];
    }];
}

/// Says that a confirmation is on its way, because nobody looks for an email they do not know of.
- (void)welcome:(NSString *)username email:(NSString *)email {
    let title = [NSString stringWithFormat:LWSettingsText(@"Welcome, %@!"), username];
    let note = [NSString stringWithFormat:LWSettingsText(@"Your account is ready. To confirm your address, we have sent an email to %@."), email];
    _welcome = [[LWSettingsRow alloc] initWithTitle:title note:note control:nil];
    [self show:LWAccountTaskNone focus:NO];
    LWShelfAnnounce([@[title, note] componentsJoinedByString:@" "], self);
}

- (void)resetPassword {
    if (_isBusy) return;

    let email = [self textOf:LWInputKindEmail];
    if (!email.isValidEmailAddress) return [self say:LWSettingsText(@"This is not a valid email address.") about:LWInputKindEmail];
    [self sendLinkTo:email];
}

- (void)changePassword { if (!_isBusy && _users.userEmail) [self sendLinkTo:_users.userEmail]; }

- (void)sendLinkTo:(NSString *)email {
    let isCurrent = [self begin];
    [_users resetPasswordForEmail:email success:^{
        if (!isCurrent()) return;
        [self setBusy:NO];
        [self say:[NSString stringWithFormat:LWSettingsText(@"The email with the link is on its way to %@."), email]];
    } failure:^(NSError *error) {
        if (!isCurrent()) return;
        [self fail:error sentences:@{
            @(kPFErrorUserWithEmailNotFound): LWSettingsText(@"There is no account with this email address."),
            @(kPFErrorInvalidEmailAddress): LWSettingsText(@"This is not a valid email address.")
        }];
    }];
}

- (void)signOut {
    if (_isBusy) return;

    let isCurrent = [self begin];
    [_users logOutInBackgroundWithCompletion:^(NSError *error) {
        if (!isCurrent()) return;
        // The Mac can be signed out although the server did not answer. Then there is nothing left to try again.
        if (self->_users.userIsAuthenticated) [self fail:error sentences:@{}];
        else [self show:LWAccountTaskNone focus:NO];
    }];
}

/// Signing in again proves the password, because the server deletes without asking for it.
- (void)deleteAccount {
    if (_isBusy) return;

    let password = [self textOf:LWInputKindPassword];
    if (!password.length) return [self say:LWSettingsText(@"Enter your password.") about:LWInputKindPassword];

    let users = _users;
    let isCurrent = [self begin];
    [users loginInBackgroundWithUsername:users.currentUser.username ?: @"" password:password success:^(PFUser *user) {
        // Closing the settings does not take the order back. This block keeps the page until the server has answered.
        if (!isCurrent()) return;
        [users deleteAccountWithCompletion:^(Boolean isDeleted) {
            if (!isCurrent()) return;
            if (isDeleted) [self show:LWAccountTaskNone focus:NO];
            else [self fail:[NSError errorWithDomain:PFParseErrorDomain code:kPFErrorInternalServer userInfo:nil] sentences:@{}];
        }];
    } failure:^(NSError *error) {
        if (isCurrent()) [self fail:error sentences:@{@(kPFErrorObjectNotFound): LWSettingsText(@"The password is wrong.")}];
    }];
}

@end
