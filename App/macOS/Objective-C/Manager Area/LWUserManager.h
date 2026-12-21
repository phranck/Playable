//
//  Created by Frank Gregor on 01/03/2017.
//  Copyright © 2017 LAYERED. All rights reserved.
//

typedef void (^LWSignUpSuccessHandler)(PFUser *user);
typedef void (^LWSignUpFailureHandler)(NSError *error);
typedef void (^LWLoginSuccessHandler)(PFUser *user);
typedef void (^LWLoginFailureHandler)(NSError *error);
typedef void (^LWDeleteAccountResultHandler)(Boolean deleteExecuted);
typedef void (^LWLogoutHandler)(NSError *error);
typedef void (^LWResetPasswordSuccessHandler)(void);
typedef void (^LWResetPasswordFailureHandler)(NSError *error);
typedef void (^LWAvatarImageHandler)(NSImage *fetchedImage);

@interface LWUserManager : NSObject

+ (instancetype)sharedManager;
- (void)startListening;
- (void)stopListening;

// MARK: - User Authentication

- (void)updateUserWithCompletion:(LWEmptyHandler)completion;
- (void)saveAnonymousUser;
- (void)signupInBackgroundWithUsername:(NSString *)username password:(NSString *)password email:(NSString *)email success:(LWSignUpSuccessHandler)success failure:(LWSignUpFailureHandler)failure;
- (void)loginInBackgroundWithUsername:(NSString *)username password:(NSString *)password success:(LWLoginSuccessHandler)success failure:(LWLoginFailureHandler)failure;
- (void)logOutInBackgroundWithCompletion:(LWLogoutHandler)completion;
- (void)resetPasswordForEmail:(NSString *)email success:(LWResetPasswordSuccessHandler)success failure:(LWResetPasswordFailureHandler)failure;
- (void)deleteAccountWithCompletion:(LWDeleteAccountResultHandler)completion;

/**
 Throws away the stored session when the server has stopped accepting it, and starts a fresh anonymous
 one in its place.

 A session the server rejects fails every single request, so without this the app sits there with no
 podcasts and no way back. It happens after the account is deleted elsewhere, after the session is
 revoked, and after the app is pointed at a different server from the one that issued it.

 Only the first caller does the work; the rest are told it is under way, because a rejected session
 makes every request in flight fail at once.

 @param error The error a Parse request came back with, or nil.
 @return YES when this was a rejected session, so the caller knows not to treat it as an ordinary
         failure and to expect LWUserSessionRecoveredNotification.
 */
- (BOOL)recoverFromInvalidSessionError:(NSError *)error;

// MARK: - User Content

- (void)avatarImageForUser:(PFUser *)inUser withPlaceholderImage:(NSImage *)placeholderImage completion:(LWAvatarImageHandler)completion;

@property (nonatomic, readonly) BOOL userIsAuthenticated;
@property (nonatomic, readonly) NSString *userEmail;

@end
