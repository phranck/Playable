#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// The service receives exactly one operation per request. Idle is local to the session.
typedef NS_ENUM(NSInteger, LWAccountOperation) {
    /// No request owns the session. This is the initial state.
    LWAccountIdle,
    /// Load the existing account and its own favorites.
    LWAccountLogin,
    /// Upgrade the current guest with unchanged favorites.
    LWAccountSignup,
    /// Send a recovery link without changing the identity.
    LWAccountReset,
    /// Revoke the current session, including after a successful deletion.
    LWAccountLogout,
    /// Delete only the confirmed account. Revocation is a separate step.
    LWAccountDelete,
    /// Finish saving the replacement guest, including its server identity.
    LWAccountSaveGuest
};

/// The adapter classifies transport failures separately from rejected form values.
typedef NS_ENUM(NSInteger, LWAccountResult) {
    /// The requested operation completed. This also represents no error initially.
    LWAccountSuccess,
    /// The username and password do not match an account.
    LWAccountInvalidCredentials,
    /// Registration requires another username.
    LWAccountUsernameTaken,
    /// Registration requires another email address.
    LWAccountEmailTaken,
    /// The reset address is unknown.
    LWAccountUnknownEmail,
    /// A connection failure says nothing about the submitted values.
    LWAccountNetworkFailure,
    /// The old identity is no longer usable.
    LWAccountSessionExpired,
    /// Any other failure, including a missing required response value.
    LWAccountFailure
};

/// Largest decoded edge of a profile image. The toolbar and the account page share this one size.
static const NSUInteger LWAccountAvatarPixels = 256;

/// An immutable profile identifies the account to which a confirmation belongs.
@interface LWAccountProfile : NSObject
/// Stable service identifier. A guest has no profile.
@property (nonatomic, copy, readonly) NSString *identifier;
/// Display name supplied by the account owner.
@property (nonatomic, copy, readonly) NSString *username;
/// Address displayed in the profile, never inferred from the login field.
@property (nonatomic, copy, readonly) NSString *email;
/// Address of the profile image. Without one, or if it has no image, the system placeholder stays.
@property (nonatomic, copy, readonly, nullable) NSURL *avatarURL;
/**
 Creates a profile after authentication, without storing credentials.
 @param identifier Nonempty identity from the service.
 @param username Account name as returned by the service.
 @param email Account address as returned by the service.
 @param avatarURL HTTPS address of the profile image, or `nil` without an email address.
 @returns A detached snapshot safe to retain across asynchronous updates.
 */
- (instancetype)initWithIdentifier:(NSString *)identifier username:(NSString *)username email:(NSString *)email avatarURL:(nullable NSURL *)avatarURL;
- (instancetype)init NS_UNAVAILABLE;
@end

/// An adapter must discard canceled requests before publishing any local session change.
@interface LWAccountRequest : NSObject
/// One nonidle operation for the entire lifetime of this request.
@property (nonatomic, readonly) LWAccountOperation operation;
/// Exact username for authentication, empty otherwise.
@property (nonatomic, copy, readonly) NSString *username;
/// Exact submitted password, empty for operations without credentials.
@property (nonatomic, copy, readonly) NSString *password;
/// Trimmed address for signup and reset, empty otherwise.
@property (nonatomic, copy, readonly) NSString *email;
/// Confirmed identity for logout or deletion, absent during guest operations.
@property (nonatomic, copy, readonly, nullable) NSString *accountID;
/// Only registration receives the guest's favorites. Other operations receive an empty set.
@property (nonatomic, copy, readonly) NSSet<NSString *> *guestFavorites;
/// Initially false. Check on the main queue before committing an asynchronous result.
@property (nonatomic, readonly, getter=isCancelled) BOOL cancelled;
/**
 Resolve a prepared login, or a registration about to be sent, exactly once on the main queue. A
 reversible dismissal delays this decision. Once accepted, the identity change continues through
 form dismissal. The password is cleared first.
 @param decision Receives `NO` on cancellation, including cancellation before preparation finishes.
 No SDK identity may change before this block receives `YES`.
 */
- (void)resolveIdentityWithDecision:(void (^)(BOOL accepted))decision;
@end

/**
 Delivers an operation result on the main queue. A canceled or repeated reply has no effect.
 @param result Classified result of this step only.
 @param profile Required for successful login and registration, otherwise `nil`.
 @param favorites Required for login and successful guest persistence, including an empty set.
 */
typedef void (^LWAccountReply)(LWAccountResult result, LWAccountProfile *_Nullable profile, NSSet<NSString *> *_Nullable favorites);

/// Isolates all external effects. The session owns sequencing and identity publication.
@protocol LWAccountService <NSObject>
/**
 Perform one operation without modifying the guest on failed registration. Report deletion
 separately from logout. Guest persistence succeeds only after a saved identity exists.
 @param request Immutable inputs and a cancellation flag. Never log or persist the password.
 @param reply Main queue completion for this operation. Synchronous replies are supported.
 */
- (void)performRequest:(LWAccountRequest *)request reply:(LWAccountReply)reply;
@end

/// Posted on the main queue with the session as object after each state transition.
FOUNDATION_EXPORT NSNotificationName const LWAccountSessionDidChange;

/// Shared form rules for button state, keyboard submission and service dispatch.
/**
 Validates the fields for a single form without altering credentials.
 @param operation Login, signup or reset. Other operations are invalid here.
 @param username Input name, ignored for reset.
 @param password Unmodified password, ignored for reset.
 @param email Input address, ignored for login.
 @returns Whether this form can be submitted when the session is idle.
 */
FOUNDATION_EXPORT BOOL LWAccountCanSubmit(LWAccountOperation operation, NSString *username, NSString *password, NSString *email);

/// A main queue session shared by account entry points. It never consults global user state.
@interface LWAccountSession : NSObject
/// Current profile or `nil` for guests and revoked identities.
@property (nonatomic, strong, readonly, nullable) LWAccountProfile *profile;
/// Favorites belonging only to the current identity. Empty while replacing it.
@property (nonatomic, copy, readonly) NSSet<NSString *> *favorites;
/// Active step, initially `LWAccountIdle`. Only one request can run at a time.
@property (nonatomic, readonly) LWAccountOperation pending;
/// A failed cleanup step, initially `LWAccountIdle`. Retry never repeats deletion.
@property (nonatomic, readonly) LWAccountOperation recovery;
/// Last operation to finish, or `LWAccountIdle` on cancellation or external replacement.
@property (nonatomic, readonly) LWAccountOperation completed;
/// Last outcome. Starting another operation clears it. Leaving a form preserves committed success.
@property (nonatomic, readonly) LWAccountResult result;
/// Initially `NO`. A saved guest cannot confirm a deletion interrupted by session expiration.
@property (nonatomic, readonly) BOOL deletionFailedDueToExpiration;
/**
 Creates a session without initiating any work.
 @param service The sole owner of transport and persistence.
 @param profile An authenticated snapshot or `nil` for a guest.
 @param favorites Current subscriptions for that identity.
 @returns A session ready for either entry point.
 */
- (instancetype)initWithService:(id<LWAccountService>)service profile:(nullable LWAccountProfile *)profile favorites:(NSSet<NSString *> *)favorites;
- (instancetype)init NS_UNAVAILABLE;
/**
 Invalidates in-flight replies when the session owner supplies another identity.
 @param profile The replacement profile, or `nil` for a prepared guest.
 @param favorites The replacement identity's complete list, without merging.
 */
- (void)replaceProfile:(nullable LWAccountProfile *)profile favorites:(NSSet<NSString *> *)favorites;
/**
 Update the same listener's selection without replaying a confirmation or canceling an edit.
 @param favorites Complete selection including any pending changes in the shared catalog.
 */
- (void)refreshFavorites:(NSSet<NSString *> *)favorites;
/**
 Starts one valid form request. Duplicate, invalid and out-of-context submissions do nothing.
 @param operation Login, signup or reset.
 @param username Untrimmed name or empty for reset.
 @param password Exact password or empty for reset.
 @param email Untrimmed email or empty for login.
 */
- (void)submit:(LWAccountOperation)operation username:(NSString *)username password:(NSString *)password email:(NSString *)email;
/**
 Hold the current credential request's first reply while leaving the form is still reversible.
 Profile operations and guest persistence continue immediately.
 @param deferred `YES` to wait for a decision, `NO` to deliver any held reply synchronously.
 */
- (void)deferFormReply:(BOOL)deferred;
/// Cancel credential requests on dismissal, except an accepted login or a sent signup, and preserve profile failures for the next presentation.
- (void)leaveForm;
/// Cancel credential requests and clear guest form errors on navigation. Pending cleanup continues.
- (void)discardGuestForm;
/// Revoke an authenticated identity and wait for guest persistence before reporting completion.
- (void)logout;
/**
 Starts deletion only when the confirmation still belongs to the displayed account.
 @param profile Exact snapshot retained when opening the confirmation.
 */
- (void)deleteConfirmedProfile:(LWAccountProfile *)profile;
/// Resume the failed cleanup step. Repeated taps during that step have no effect.
- (void)retryRecovery;
@end

NS_ASSUME_NONNULL_END
