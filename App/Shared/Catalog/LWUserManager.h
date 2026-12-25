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


#if TARGET_OS_IOS
/**
 A Parse operation that can write the current listener back to disk.
 @param done Call once on the main queue after the last SDK callback, including on failure.
 */
typedef void (^LWSessionOperation)(dispatch_block_t done);

/// Parse can publish a replacement instance before delivering the automatic guest's save callback.
typedef NS_ENUM(NSInteger, LWGuestContinuation) {
    /// A different listener must start with its own selection.
    LWGuestContinuationNone,
    /// The anonymous ID matches, but the save has not confirmed the replacement yet.
    LWGuestContinuationPending,
    /// The same guest has a server ID and can receive its pending choices.
    LWGuestContinuationConfirmed
};
#endif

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
#if TARGET_OS_IOS
/**
 Serializes writes to the current Parse user with guest creation and account changes on the main queue.
 The legacy login, signup and logout methods enter this queue themselves. The account form uses
 the steps below inside one operation. Check the intended listener
 at entry and never wait for another queued operation inside this block.
 @param operation Starts when the previous SDK operation has delivered its final callback.
 */
- (void)performSessionOperation:(LWSessionOperation)operation;
/// Removes a token that an earlier test version stored on the backend. Pushes come from iCloud and need none there.
- (void)removeDeviceToken;

/**
 Send the ordinary Parse signup for the current guest within the caller's queue entry. It cannot be
 canceled. A failure restores the guest, so another attempt and its favorites keep working.
 @param guest The current user, normally anonymous.
 @param username Requested account name.
 @param password Account password.
 @param email Address for account recovery.
 @param completion Receives the same user on success. Publish it with `adoptAccount:registration:`.
 */
- (void)registerGuest:(PFUser *)guest username:(NSString *)username password:(NSString *)password email:(NSString *)email completion:(PFUserResultBlock)completion;
/**
 Publish an accepted SDK identity inside the current operation and associate its installation.
 @param user The confirmed, active account.
 @param registration `YES` preserves the guest's choices. Login starts with the account's own list.
 @returns `NO` if the callback no longer identifies the current listener.
 */
- (BOOL)adoptAccount:(PFUser *)user registration:(BOOL)registration;
/**
 Remove access to a deleted or expired listener immediately, even when local logout needs retry.
 @param listener The exact owner of the rejected session or confirmed deletion, inside the queue.
 */
- (void)retireAccountListener:(PFUser *)listener;
/**
 End only this session within the caller's queue entry. The replacement guest is saved separately.
 @param listener Exact SDK identity to revoke.
 @param completion Receives the new local guest and any remote revocation error, or no guest on failure.
 */
- (void)endAccountSession:(PFUser *)listener completion:(PFUserResultBlock)completion;
/**
 Save the replacement guest within the caller's queue entry, including retries of its first save.
 @param guest Local guest expected at the start of this step.
 @param completion Receives only a confirmed guest with a server ID or the persistence failure.
 */
- (void)persistAccountGuest:(PFUser *)guest completion:(PFUserResultBlock)completion;
#endif
/// Explicitly saves an anonymous listener and associates its installation. Startup uses `prepareSessionWithCompletion:`.
- (void)saveAnonymousUser;
/**
 Registers the active guest in place. On iPhone, the guest may receive a new instance before signup starts.
 @param username Requested account name.
 @param password Account password.
 @param email Address for account recovery.
 @param success Receives the registered listener with the guest's favorites.
 @param failure Receives Parse's registration error.
 */
- (void)signupInBackgroundWithUsername:(NSString *)username password:(NSString *)password email:(NSString *)email success:(LWSignUpSuccessHandler)success failure:(LWSignUpFailureHandler)failure;
/**
 Signs in to an existing account. On iPhone, observe `LWLogInSuccessNotification` to reload its own favorites.
 @param username Existing account name.
 @param password Account password.
 @param success Receives the signed-in listener on the main queue.
 @param failure Receives Parse's login error.
 */
- (void)loginInBackgroundWithUsername:(NSString *)username password:(NSString *)password success:(LWLoginSuccessHandler)success failure:(LWLoginFailureHandler)failure;
/**
 A local logout starts a guest even if revoking the old token fails, so ask `userIsAuthenticated` for the outcome.
 Observe `LWLogOutNotification` for immediate local removal of the old favorites. The completion
 can arrive while the guest is still saving. Observe the session recovery notifications for that result.
 @param completion Receives the original Parse logout error, including a failed revocation.
 */
- (void)logOutInBackgroundWithCompletion:(LWLogoutHandler)completion;
- (void)resetPasswordForEmail:(NSString *)email success:(LWResetPasswordSuccessHandler)success failure:(LWResetPasswordFailureHandler)failure;
/**
 Deletes the account and signs out. A failed logout is logged only, because the account no longer exists by then.
 @param completion Receives `YES` as soon as the account is deleted and the logout has ended, `NO` if it still exists.
 */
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


#if TARGET_OS_IOS
/**
 Checks whether an automatic guest save connects two listener instances.
 @param local The original guest without a server ID.
 @param current The current listener, which can change before the save callback arrives.
 @return Only a confirmed continuation permits transferring pending favorite choices.
 */
- (LWGuestContinuation)continuationFromGuest:(nullable PFUser *)local toUser:(nullable PFUser *)current;
#endif

/// The exact SDK owner, including a removed account available only for cleanup. On iPhone, read within the queue.
@property (nullable, nonatomic, readonly) PFUser *accountSessionUser;
/// The user whose subscriptions the catalog currently shows, including an automatic guest.
@property (nullable, nonatomic, readonly) PFUser *currentUser;
@property (nonatomic, readonly) BOOL userIsAuthenticated;
@property (nullable, nonatomic, readonly) NSString *userEmail;

@end

NS_ASSUME_NONNULL_END
