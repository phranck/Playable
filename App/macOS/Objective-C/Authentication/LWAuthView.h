//
//  Created by Frank Gregor on 31/03/2017.
//  Copyright © 2017 LAYERED. All rights reserved.
//

typedef NS_ENUM(NSInteger, LWAuthenticationType) {
    LWAuthenticationTypeLogin,
    LWAuthenticationTypeSignup,
    LWAuthenticationTypeForgotPassword
};

@interface LWAuthView : NSView

@property (nonatomic, assign) LWAuthenticationType authType;
@property (nonatomic, readonly) NSTextField *headline;
@property (nonatomic, readonly) NSTextField *headlineSubtext;
@property (nonatomic, readonly) NSTextField *username;
@property (nonatomic, readonly) NSSecureTextField *password;
@property (nonatomic, readonly) NSTextField *email;
@property (nonatomic, readonly) NSButton *actionButton;
@property (nonatomic, readonly) NSButton *switchButton;
@property (nonatomic, readonly) NSButton *cancelButton;
@property (nonatomic, readonly) NSButton *forgetPasswordButton;
@property (nonatomic, readonly) NSProgressIndicator *authProgress;

/// Whether the switch button leads back the way the reader came, which decides which way its mark points.
@property (nonatomic, assign) BOOL switchesBack;

@end
