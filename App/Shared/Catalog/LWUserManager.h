//
//  Created by Frank Gregor on 01/03/2017.
//  Copyright © 2017 LAYERED. All rights reserved.
//

@import ParseCore;
#import "LWChannelManager.h"

NS_ASSUME_NONNULL_BEGIN

typedef void (^LWSignUpSuccessHandler)(PFUser *user);
typedef void (^LWSignUpFailureHandler)(NSError *error);
typedef void (^LWLoginSuccessHandler)(PFUser *user);
typedef void (^LWLoginFailureHandler)(NSError *error);
typedef void (^LWDeleteAccountResultHandler)(Boolean deleteExecuted);
typedef void (^LWSessionHandler)(NSError *_Nullable error);
typedef LWSessionHandler LWLogoutHandler;
typedef void (^LWResetPasswordSuccessHandler)(void);
typedef void (^LWResetPasswordFailureHandler)(NSError *error);


@interface LWUserManager : NSObject

+ (instancetype)sharedManager;
- (void)startListening;
- (void)stopListening;

// MARK: - User Authentication

- (void)updateUserWithCompletion:(LWEmptyHandler)completion;
/// Initializes Parse once at launch. Returns NO if the bundle has no usable configuration.
- (BOOL)configureBackend;
/**
 Saves a new guest or refreshes subscriptions for a saved user. A failed first save without a
 server ID sets `sessionRecoveryError` and posts `LWUserSessionRecoveryFailedNotification`.
 A rejected token still requires `recoverFromInvalidSessionError:`.
 @param completion Receives the request error or `nil`. A subscription refresh failure alone
 leaves the saved guest available to load the public catalog.
 */
- (void)prepareSessionWithCompletion:(LWSessionHandler)completion;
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
         failure. Recovery posts LWUserSessionRecoveredNotification or LWUserSessionRecoveryFailedNotification.
 */
- (BOOL)recoverFromInvalidSessionError:(nullable NSError *)error;

/// The latest first save or recovery failure, or `nil` before failure and after recovery. Read on the main queue.
@property (nullable, nonatomic, readonly) NSError *sessionRecoveryError;

/// `YES` while replacing a rejected session or retrying a guest save. Initially `NO`.
@property (nonatomic, readonly, getter=isRecoveringSession) BOOL recoveringSession;

/**
 Retries a failed first save or recovery on the main queue. An unsaved guest keeps its local data.
 Repeated taps during recovery and calls without a failure do nothing. The result arrives through
 `LWUserSessionRecoveredNotification` or `LWUserSessionRecoveryFailedNotification` on the main queue.
 */
- (void)retrySessionRecovery;

// MARK: - User Content


/// The user whose subscriptions the catalog currently shows, including an automatic guest.
@property (nullable, nonatomic, readonly) PFUser *currentUser;
@property (nonatomic, readonly) BOOL userIsAuthenticated;
@property (nullable, nonatomic, readonly) NSString *userEmail;

@end

NS_ASSUME_NONNULL_END
