//
//  Created by Frank Gregor on 01/03/2017.
//  Copyright © 2017 LAYERED. All rights reserved.
//

#import "LWUserManager.h"
#import "LWBackendSwitch.h"
#import "LWCatalogNotifications.h"
#import "Macros.h"

#if TARGET_OS_IOS
/// The part of Parse's current user storage that writes a restored guest back to disk.
@protocol LWCurrentUserStorage <NSObject>
/**
 Replaces the stored copy of the current user, including its provider in the keychain.
 @param user The unchanged current user.
 @return Parse's own task, which nobody has to wait for.
 */
- (id)saveCurrentObjectAsync:(PFObject *)user;
@end

/// Parse 6.1.1 keeps provider IDs outside PFObject fields. Only guest identity checks and a rejected signup use these SDK methods.
@interface PFUser (LWGuestIdentity)
/// Provider data stays in Parse and never enters preferences or notifications.
@property (nonatomic, readonly) NSMutableDictionary<NSString *, id> *authData;
/**
 Links the anonymous provider again after setting a username removed it.
 @param provider Data read before the username was set.
 */
- (void)restoreAnonymity:(id)provider;
/// Storage of the current user, or `nil` before Parse is configured.
+ (id<LWCurrentUserStorage>)currentUserController;
@end

/**
 Reads the anonymous provider ID only when the installed SDK exposes it.
 @param user Local automatic guest or the user returned by its save.
 @return The nonempty anonymous ID, or `nil` when continuity cannot be established.
 */
static NSString *LWAnonymousID(PFUser *user) {
    if (![PFAnonymousUtils isLinkedWithUser:user] || ![user respondsToSelector:@selector(authData)]) return nil;
    /// A removed link can be represented by NSNull until the next save.
    id provider = user.authData[@"anonymous"];
    id identifier = [provider isKindOfClass:NSDictionary.class] ? provider[@"id"] : nil;
    return [identifier isKindOfClass:NSString.class] && [identifier length] ? identifier : nil;
}
#endif

#if TARGET_OS_IOS
/// Field of the installation that the backend sends pushes to.
static NSString *const LWDeviceTokenKey = @"deviceToken";
#endif

@interface LWUserManager ()
@property id notificationObserver;
@property (nonatomic, readwrite, getter=isRecoveringSession) BOOL recoveringSession;
/// A login or a new guest invalidates an older retry, even after its callback reaches the main queue.
@property (nonatomic) NSUInteger recoveryGeneration;
#if TARGET_OS_IOS
/// The first entry owns Parse until its last callback. Account requests wait in submission order.
@property (nonatomic, strong) NSMutableArray<LWSessionOperation> *sessionOperations;
/// Only explicit installation updates need a write. Ordinary foreground preparation leaves push state alone.
@property (nonatomic, weak) PFUser *installationListener;
/// Token waiting for a confirmed save, empty to remove the stored one. Every installation save includes it.
@property (nonatomic, copy) NSString *unsavedDeviceToken;
/// Last value the backend confirmed in this launch. The local installation can be ahead of the backend.
@property (nonatomic, copy) NSString *savedDeviceToken;
/// Original guest while the save is pending and until observers adopt a confirmed replacement.
@property (nonatomic, weak) PFUser *localGuest;
/// Only the active instance is guaranteed to expose its linked providers. Clear the ID at completion.
@property (nonatomic, copy) NSString *pendingAnonymousID;
/// The result of the same anonymous save, cleared at every account boundary.
@property (nonatomic, weak) PFUser *savedGuest;
/// Deleted or expired listener that still needs local logout. Never expose it to favorites.
@property (nonatomic, weak) PFUser *retiredListener;
#endif
/// Keep the failure available to observers that attach after the notification.
@property (nullable, nonatomic, strong, readwrite) NSError *sessionRecoveryError;
@end

@implementation LWUserManager

LW_SINGLETON(sharedManager)

- (instancetype)initSingleton {
    self = [super init];
    if (!self) return nil;

    _notificationObserver = nil;
#if TARGET_OS_IOS
    _sessionOperations = NSMutableArray.new;
#endif

    return self;
}

- (void)startListening {
    if (self.notificationObserver) {
        LWLogError(@"This should never happen! %@ already is notification observer.", [self class]);
        return;
    }

    self.notificationObserver = [NSNotificationCenter.defaultCenter addObserverForName:LWUserUpdatedNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
        let nc = NSNotificationCenter.defaultCenter;

        [PFUser.currentUser fetchInBackgroundWithBlock:^(PFObject *object, NSError *error) {
            [nc postNotificationName:LWChannelSubscriptionUpdatedNotification object:nil];
            [nc postNotificationName:LWDidChangeChannelFilterCriteriaNotification object:nil];
        }];

        [PFInstallation.currentInstallation fetchInBackgroundWithBlock:nil];
    }];
}

// The manager is a singleton, so nothing ever deallocates it and the token has to be given back
// explicitly. LWApplicationDelegate calls this on termination.
- (void)stopListening {
    if (!self.notificationObserver) {
        return;
    }

    [NSNotificationCenter.defaultCenter removeObserver:self.notificationObserver];
    self.notificationObserver = nil;
}

// MARK: - Auth Management

- (void)updateUserWithCompletion:(LWEmptyHandler)completion {
    [PFUser.currentUser fetchInBackgroundWithBlock:^(PFObject *object, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [NSNotificationCenter.defaultCenter postNotificationName:LWUserUpdatedNotification object:nil];
            if (completion) {
                completion();
            }
        });
    }];

    [PFInstallation.currentInstallation fetchInBackground];
}

- (BOOL)configureBackend {
    let applicationId = LWBackendSwitch.applicationId;
    if (!applicationId) return NO;
    let clientKey = LWBackendSwitch.clientKey;
    let server = LWBackendSwitch.serverUrl;
    let url = [NSURL URLWithString:server ?: @""];
    if (!clientKey || !url.host.length || ![@[ @"https", @"http" ] containsObject:url.scheme.lowercaseString]) {
        return NO;
    }

    let configuration = [ParseClientConfiguration configurationWithBlock:^(id<ParseMutableClientConfiguration> config) {
        config.applicationId = applicationId;
        config.clientKey = clientKey;
        config.server = server;
    }];
    [Parse initializeWithConfiguration:configuration];
    if (!PFUser.currentUser) {
        [PFUser enableAutomaticUser];
    }
    return YES;
}

#if TARGET_OS_IOS
- (PFUser *)accountSessionUser {
    return PFUser.currentUser;
}
#endif

- (PFUser *)currentUser {
#if TARGET_OS_IOS
    /// A failed local logout cannot make a deleted account usable again.
    PFUser *listener = self.accountSessionUser;
    return listener == self.retiredListener ? nil : listener;
#else
    return PFUser.currentUser;
#endif
}

#if TARGET_OS_IOS
- (void)performSessionOperation:(LWSessionOperation)operation {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self performSessionOperation:operation]; });
        return;
    }
    [self.sessionOperations addObject:[operation copy]];
    if (self.sessionOperations.count == 1) [self startNextSessionOperation];
}

/// Parse can replace currentUser before calling back. Keep the queue occupied through synchronous notifications too.
- (void)startNextSessionOperation {
    /// A callback can submit another operation before releasing this one.
    LWSessionOperation operation = self.sessionOperations.firstObject;
    if (!operation) return;
    operation(^{
        [self.sessionOperations removeObjectAtIndex:0];
        [self startNextSessionOperation];
    });
}

#endif

- (void)prepareSessionWithCompletion:(LWSessionHandler)completion {
#if TARGET_OS_IOS
    [self performSessionOperation:^(dispatch_block_t done) {
        [self prepareCurrentListener:^(NSError *error) {
            completion(error);
            done();
        }];
    }];
#else
    [self prepareCurrentListener:completion];
#endif
}

/**
 Resolves the listener when the foreground request reaches the front of the queue.
 @param completion Receives the result before the next account request starts.
 */
- (void)prepareCurrentListener:(LWSessionHandler)completion {
    let user = self.currentUser;
    if (user.objectId.length) {
#if TARGET_OS_IOS
        if (user == self.installationListener) [self persistInstallationForListener:user];
#endif
        [user fetchInBackgroundWithBlock:^(PFObject *object, NSError *error) {
            // The previous listener's rejected token must never sign out the next one.
            completion(user == self.currentUser ? error : nil);
        }];
        return;
    }

    [self saveGuest:user completion:^(NSError *error) {
        if (user != self.currentUser) {
            completion(nil);
            return;
        }
        if (error && !user.objectId.length && ![self isInvalidSessionError:error]) {
            // No catalog request can retry this save. Publish the failure before the scene decides
            // whether to load, preserving the automatic guest and its pending changes.
            dispatch_async(dispatch_get_main_queue(), ^{
                if (user == self.currentUser) [self finishSessionRecoveryWithError:error];
                completion(user == self.currentUser ? error : nil);
            });
            return;
        }
        completion(error);
    }];
}

#if TARGET_OS_IOS
- (LWGuestContinuation)continuationFromGuest:(PFUser *)local toUser:(PFUser *)current {
    if (!local || local != self.localGuest || !current.objectId.length) return LWGuestContinuationNone;
    if (self.savedGuest == current && [PFAnonymousUtils isLinkedWithUser:current]) return LWGuestContinuationConfirmed;
    return [self.pendingAnonymousID isEqualToString:LWAnonymousID(current)] ? LWGuestContinuationPending : LWGuestContinuationNone;
}

/// Invalidate guest callbacks and any previous handoff before publishing a different listener.
- (void)invalidateGuestRecovery {
    self.recoveryGeneration++;
    self.retiredListener = nil;
    self.installationListener = nil;
    self.pendingAnonymousID = nil;
    self.localGuest = nil;
    self.savedGuest = nil;
    self.sessionRecoveryError = nil;
    self.recoveringSession = NO;
}
#endif

/**
 Accepts a replacement only after Parse confirms the same anonymous credentials.
 @param user Automatic guest waiting for a server ID.
 @param completion Receives the first save error, or `nil` after success or a superseding login.
 */
- (void)saveGuest:(PFUser *)user completion:(LWSessionHandler)completion {
    let missingGuest = [NSError errorWithDomain:PFParseErrorDomain code:kPFErrorInvalidSessionToken userInfo:nil];
    if (!user) {
        completion(missingGuest);
        return;
    }
#if TARGET_OS_IOS
    /// Keep the identity proof in this attempt only. The original instance can lose its session.
    self.pendingAnonymousID = user.objectId.length ? nil : LWAnonymousID(user);
    self.localGuest = self.pendingAnonymousID ? user : nil;
    self.savedGuest = nil;
    NSUInteger generation = self.recoveryGeneration;
#endif
    [user saveInBackgroundWithBlock:^(BOOL succeeded, NSError *error) {
#if TARGET_OS_IOS
        if (generation != self.recoveryGeneration) {
            completion(nil);
            return;
        }
        /// A lost creation response can make the retry return an existing guest on a new instance.
        PFUser *active = self.currentUser;
        if (active != user) {
            if (succeeded && !error && [self continuationFromGuest:user toUser:active] == LWGuestContinuationPending) {
                self.pendingAnonymousID = nil;
                self.savedGuest = active;
                if (self.installationListener == user) [self persistInstallationForListener:active];
            } else {
                [self invalidateGuestRecovery];
                [NSNotificationCenter.defaultCenter postNotificationName:LWChannelSubscriptionUpdatedNotification object:nil];
            }
            completion(nil);
            return;
        }
        self.pendingAnonymousID = nil;
        self.localGuest = nil;
        if (self.installationListener == user) {
            if (succeeded && !error && user.objectId.length) [self persistInstallationForListener:user];
            else if (!user.objectId.length) [self persistInstallationForListener:nil];
        }
#endif
        completion(succeeded && user.objectId.length ? nil : (error ?: missingGuest));
    }];
}

#if TARGET_OS_IOS
/// The detached test session supplies an in-memory installation without initializing Parse.
- (PFInstallation *)currentInstallation {
    return PFInstallation.currentInstallation;
}

/**
 Keeps pending listener edits out of the installation save. Parse resolves `_User` through its subclass registry.
 @param objectID The confirmed listener's nonempty server ID.
 @return A `PFUser` reference without listener data.
 */
- (PFUser *)installationUserReferenceWithID:(NSString *)objectID {
    return [PFUser objectWithoutDataWithObjectId:objectID];
}

/**
 Saves the installation independently of guest recovery. A failed guest save still clears the old
 account and channels. The same guest retains the association request until it receives an ID.
 @param listener Confirmed active listener, or `nil` to persist only the local logout.
 */
- (void)persistInstallationForListener:(PFUser *)listener {
    if (listener && (listener != self.currentUser || !listener.objectId.length)) return;
    PFInstallation *installation = self.currentInstallation;
    if (listener) {
        self.installationListener = installation ? nil : listener;
        installation[kUserKeyPath] = [self installationUserReferenceWithID:listener.objectId];
    }
    NSString *token = self.unsavedDeviceToken;
    if (token) installation[LWDeviceTokenKey] = token;
    [self subscribeInstallation:installation];
    [installation saveInBackgroundWithBlock:^(BOOL succeeded, NSError *error) {
        /// A newer token can have replaced this one while the save was running.
        if (succeeded && !error && token && [token isEqualToString:self.unsavedDeviceToken]) {
            self.savedDeviceToken = token;
            self.unsavedDeviceToken = nil;
        }
        // Retry only for the same listener on the next foreground transition.
        if ((!succeeded || error) && listener && listener == self.currentUser) self.installationListener = listener;
    }];
}

/**
 Requests silent pushes exactly while the device has a token. The channel concerns all podcasts, so it is the
 same for every listener. Other channels stay as they are.
 @param installation Installation about to be saved.
 */
- (void)subscribeInstallation:(PFInstallation *)installation {
    NSMutableArray<NSString *> *channels = [installation.channels ?: @[] mutableCopy];
    BOOL wanted = [installation[LWDeviceTokenKey] length] > 0;
    if ([channels containsObject:LWParseRealtimeNotifications] == wanted) return;
    if (wanted) [channels addObject:LWParseRealtimeNotifications];
    else [channels removeObject:LWParseRealtimeNotifications];
    installation.channels = channels;
}

- (void)storeDeviceToken:(NSString *)token {
    [self performSessionOperation:^(dispatch_block_t done) {
        [self saveDeviceToken:token];
        done();
    }];
}

/**
 Saves a token together with the listener, because the backend finds the followers' devices through the listener.
 @param token Hexadecimal token, or `nil` to remove it.
 */
- (void)saveDeviceToken:(NSString *)token {
    /// Parse Server 4.5 rejects a deleted token as an invalid query. It accepts an empty one and never sends to it.
    NSString *value = token ?: @"";
    if ([value isEqualToString:self.savedDeviceToken]) return;
    if (!token && !self.currentInstallation[LWDeviceTokenKey]) {
        self.unsavedDeviceToken = nil;
        return;
    }
    self.savedDeviceToken = nil;
    self.unsavedDeviceToken = value;
    PFUser *listener = self.currentUser;
    BOOL confirmed = listener.objectId.length > 0;
    /// A guest without an ID is attached after its first save.
    if (listener && !confirmed) self.installationListener = listener;
    [self persistInstallationForListener:confirmed ? listener : nil];
}

/**
 Publishes the local logout immediately. The next guest can receive push subscriptions after its first save.
 @param guest The new local guest whose first save may need a retry.
 */
- (void)publishLogoutWithGuest:(PFUser *)guest {
    self.installationListener = guest;
    [NSNotificationCenter.defaultCenter postNotificationName:LWLogOutNotification object:nil];
    /// Clear both fields together so a failed guest save cannot leave the old user attached.
    PFInstallation *installation = self.currentInstallation;
    installation.channels = @[];
    [installation removeObjectForKey:kUserKeyPath];
    if (!guest) [self persistInstallationForListener:nil];
}

- (BOOL)adoptAccount:(PFUser *)user registration:(BOOL)registration {
    if (!user.objectId.length || user != self.currentUser || [PFAnonymousUtils isLinkedWithUser:user]) return NO;
    [self invalidateGuestRecovery];
    if (!registration) self.currentInstallation.channels = @[];
    [self persistInstallationForListener:user];
    /// Both the catalog and the account form read the new listener before the queue advances.
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center postNotificationName:registration ? LWSignUpSuccessNotification : LWLogInSuccessNotification object:user];
    if (registration) [center postNotificationName:LWChannelSubscriptionUpdatedNotification object:nil];
    return YES;
}

- (void)retireAccountListener:(PFUser *)listener {
    if (!listener || listener != self.currentUser) return;
    [self invalidateGuestRecovery];
    self.retiredListener = listener;
    [self publishLogoutWithGuest:nil];
}

- (void)endAccountSession:(PFUser *)listener completion:(PFUserResultBlock)completion {
    if (!listener || listener != self.accountSessionUser) {
        completion(nil, nil);
        return;
    }
    /// Retirement has already detached push subscriptions and notified favorites.
    BOOL retired = listener == self.retiredListener;
    [self resetAutomaticUser:^(NSError *error) {
        /// Parse can report failed revocation after successfully replacing the local session.
        PFUser *guest = self.currentUser;
        if (!guest || guest == listener || guest.objectId.length || ![PFAnonymousUtils isLinkedWithUser:guest]) {
            completion(nil, error);
            return;
        }
        [self invalidateGuestRecovery];
        if (retired) {
            self.installationListener = guest;
            [NSNotificationCenter.defaultCenter postNotificationName:LWChannelSubscriptionUpdatedNotification object:nil];
        } else {
            [self publishLogoutWithGuest:guest];
        }
        completion(guest, error);
    }];
}

- (void)persistAccountGuest:(PFUser *)guest completion:(PFUserResultBlock)completion {
    if (!guest || guest != self.currentUser || ![PFAnonymousUtils isLinkedWithUser:guest]) {
        completion(nil, nil);
        return;
    }
    if (guest.objectId.length) {
        completion(guest, nil);
        return;
    }
    self.recoveringSession = YES;
    self.installationListener = guest;
    /// A foreign replacement invalidates the recovery and owns its own notifications.
    NSUInteger generation = self.recoveryGeneration;
    [self saveGuest:guest completion:^(NSError *error) {
        PFUser *active = self.currentUser;
        if (generation != self.recoveryGeneration ||
            (guest != active && [self continuationFromGuest:guest toUser:active] != LWGuestContinuationConfirmed)) {
            completion(nil, nil);
            return;
        }
        [self finishSessionRecoveryWithError:error];
        completion(!error && active.objectId.length ? active : nil, error);
    }];
}
#endif

- (void)saveAnonymousUser {
#if TARGET_OS_IOS
    [self performSessionOperation:^(dispatch_block_t done) {
        /// An earlier account request may have replaced the guest while this call was waiting.
        PFUser *guest = self.currentUser;
        if (![PFAnonymousUtils isLinkedWithUser:guest]) {
            done();
            return;
        }
        self.installationListener = guest;
        [self saveGuest:guest completion:^(NSError *error) { done(); }];
    }];
#else
    let currentUser = PFUser.currentUser;
    let installation = PFInstallation.currentInstallation;

    if ([PFAnonymousUtils isLinkedWithUser:currentUser]) {
        [currentUser saveInBackgroundWithBlock:^(BOOL succeeded, NSError *error) {
            if (succeeded) {
                installation[kUserKeyPath] = currentUser;
                [installation saveInBackgroundWithBlock:^(BOOL succeeded, NSError *error) {
                    if (succeeded) {
                        LWLogInfo(@"anonymous user successfully saved: %@", currentUser);
                    }
                }];
            }
            else {
                LWLogError(@"could not save currentUser: %@ (%@)", currentUser, error.localizedDescription);
            }
        }];
    }
#endif
}

/**
 Upgrades the guest through the ordinary Parse signup. Setting the username removes the anonymous provider.
 @param guest Current user, resolved after all earlier session operations.
 @param username Requested account name.
 @param password Account password.
 @param email Address for account recovery.
 @param completion Receives the same instance after success, otherwise only the error.
 */
- (void)registerGuest:(PFUser *)guest username:(NSString *)username password:(NSString *)password email:(NSString *)email completion:(PFUserResultBlock)completion {
#if TARGET_OS_IOS
    /// Read the provider before the username removes it.
    BOOL anonymous = [PFAnonymousUtils isLinkedWithUser:guest] && [guest respondsToSelector:@selector(authData)];
    id provider = anonymous ? guest.authData[@"anonymous"] : nil;
#endif
    guest.username = [username copy];
    guest.password = [password copy];
    guest.email = [email copy];
    [guest signUpInBackgroundWithBlock:^(BOOL succeeded, NSError *error) {
#if TARGET_OS_IOS
        if (!succeeded) [self restoreGuest:guest provider:provider];
#endif
        completion(succeeded ? guest : nil, error);
    }];
}

#if TARGET_OS_IOS
/**
 Parse 6.1.1 saves a guest with a server ID instead of signing it up, and a failed save keeps the
 submitted fields but not the provider. The next favorite would send them, and a retry would fail locally.
 @param guest The rejected guest, still inside its session operation.
 @param provider Anonymous data from before the attempt, or `nil` if there was none.
 */
- (void)restoreGuest:(PFUser *)guest provider:(id)provider {
    for (NSString *key in @[@"username", @"password", @"email"]) [guest revertObjectForKey:key];
    if (!provider || ![guest respondsToSelector:@selector(restoreAnonymity:)]) return;
    [guest restoreAnonymity:provider];
    /// Parse has already stored the guest without its provider. A relaunch would show it as an account.
    if (guest.objectId.length && guest == self.currentUser && [PFUser respondsToSelector:@selector(currentUserController)]) {
        [[PFUser currentUserController] saveCurrentObjectAsync:guest];
    }
}
#endif

- (void)signupInBackgroundWithUsername:(NSString *)username password:(NSString *)password email:(NSString *)email success:(LWSignUpSuccessHandler)success failure:(LWSignUpFailureHandler)failure {
    let nc = NSNotificationCenter.defaultCenter;

    /// Notify the account form and the catalog about the same registration result.
    PFUserResultBlock result = ^(PFUser *user, NSError *error) {
        if (user) {
#if TARGET_OS_IOS
            [self invalidateGuestRecovery];
            [self persistInstallationForListener:user];
#endif
            if (success) {
                success(user);
            }
            [nc postNotificationName:LWSignUpSuccessNotification object:user];
            [nc postNotificationName:LWChannelSubscriptionUpdatedNotification object:nil];
        }
        else {
            if (failure) {
                failure(error);
            }
            [nc postNotificationName:LWSignUpFailureNotification object:error];
        }
    };
    /// Setting username removes the anonymous provider. Defer even this mutation until the guest is ready.
    void (^registerGuest)(PFUser *, dispatch_block_t) = ^(PFUser *user, dispatch_block_t done) {
        [self registerGuest:user username:username password:password email:email completion:^(PFUser *account, NSError *error) {
            result(account, error);
            done();
        }];
    };
#if TARGET_OS_IOS
    /// An intervening login or logout must never receive credentials intended for the previous guest.
    NSUInteger generation = self.recoveryGeneration;
    [self performSessionOperation:^(dispatch_block_t done) {
        /// A confirmed retry may have replaced the instance without changing the guest.
        PFUser *guest = self.currentUser;
        if (!guest || generation != self.recoveryGeneration) {
            result(nil, [NSError errorWithDomain:PFParseErrorDomain code:kPFErrorOperationForbidden userInfo:nil]);
            done();
            return;
        }
        registerGuest(guest, done);
    }];
#else
    registerGuest(PFUser.currentUser, ^{});
#endif
}

#if TARGET_OS_IOS
/**
 Starts the Parse login only after the preceding guest save has delivered its callback.
 @param username Account name from the sign-in form.
 @param password Password from the same submission.
 @param completion Receives Parse's active listener or the login error on the main queue.
 */
- (void)authenticateUsername:(NSString *)username password:(NSString *)password completion:(PFUserResultBlock)completion {
    [PFUser logInWithUsernameInBackground:username password:password block:completion];
}
#endif

- (void)loginInBackgroundWithUsername:(NSString *)username password:(NSString *)password success:(LWLoginSuccessHandler)success failure:(LWLoginFailureHandler)failure {
    let nc = NSNotificationCenter.defaultCenter;

    /// Publish the new listener before releasing any pending favorite writes.
    PFUserResultBlock result = ^(PFUser *currentUser, NSError *error) {
        if (currentUser) {
#if TARGET_OS_IOS
            [self invalidateGuestRecovery];
            [self persistInstallationForListener:currentUser];
#else
            let installation = PFInstallation.currentInstallation;
            installation[kUserKeyPath] = currentUser;
#endif
            if (success) {
                success(currentUser);
            }
            [nc postNotificationName:LWLogInSuccessNotification object:currentUser];
        }
        else {
            if (failure) {
                failure(error);
            }
            [nc postNotificationName:LWLogInFailureNotification object:error];
        }
    };
#if TARGET_OS_IOS
    [self performSessionOperation:^(dispatch_block_t done) {
        [self authenticateUsername:username password:password completion:^(PFUser *user, NSError *error) {
            result(user, error);
            done();
        }];
    }];
#else
    [PFUser logInWithUsernameInBackground:username password:password block:result];
#endif
}

#if TARGET_OS_IOS
/**
 Publishes the local logout and starts the new guest within the same session operation.
 @param guest The automatic guest Parse exposes after the local logout.
 @param signedOut Releases the account form before the guest needs a network response.
 @param done Releases the session once Parse finishes saving the guest.
 */
- (void)startGuestAfterLogout:(PFUser *)guest signedOut:(dispatch_block_t)signedOut completion:(dispatch_block_t)done {
    [self invalidateGuestRecovery];
    self.recoveringSession = YES;
    [self publishLogoutWithGuest:guest];
    signedOut();
    [self saveGuest:guest completion:^(NSError *guestError) {
        if (self.isRecoveringSession) [self finishSessionRecoveryWithError:guestError];
        done();
    }];
}
#endif

- (void)logOutInBackgroundWithCompletion:(PFUserLogoutResultBlock)completion {
#if TARGET_OS_IOS
    [self performSessionOperation:^(dispatch_block_t done) {
        /// Local sign-out and remote revocation finish independently in Parse.
        PFUser *previous = self.currentUser;
        [self resetAutomaticUser:^(NSError *error) {
            /// An account still present after failure must retain its subscriptions.
            PFUser *guest = self.currentUser;
            if (!guest || (guest != previous && !guest.objectId.length && [PFAnonymousUtils isLinkedWithUser:guest])) {
                [self startGuestAfterLogout:guest signedOut:^{
                    if (completion) completion(error);
                } completion:done];
                return;
            }
            if (completion) completion(error);
            done();
        }];
    }];
#else
    [PFUser logOutInBackgroundWithBlock:^(NSError *error) {
        if (!error) {
            if (!PFUser.currentUser) [PFUser enableAutomaticUser];
            PFInstallation.currentInstallation.channels = NSArray.new;
            [self saveAnonymousUser];
            [NSNotificationCenter.defaultCenter postNotificationName:LWLogOutNotification object:nil];
        }
        if (completion) completion(error);
    }];
#endif
}

- (void)resetPasswordForEmail:(NSString *)email success:(LWResetPasswordSuccessHandler)success failure:(LWResetPasswordFailureHandler)failure {
    NSParameterAssert(email != nil);

    [PFUser requestPasswordResetForEmailInBackground:email block:^(BOOL succeeded, NSError *error) {
        if (succeeded) {
            if (success) {
                success();
            }
        }
        else {
            if (failure) {
                failure(error);
            }
        }
    }];
}

// -delete is the synchronous deleter and the caller runs this on the main queue, so the interface
// would sit still for the length of the round trip.
- (void)deleteAccountWithCompletion:(LWDeleteAccountResultHandler)completion {
    [PFUser.currentUser deleteInBackgroundWithBlock:^(BOOL succeeded, NSError *error) {
        if (!succeeded) {
            LWLogError(@"could not delete the current user: %@", error.localizedDescription);
            if (completion) {
                completion(NO);
            }
            return;
        }

        [self logOutInBackgroundWithCompletion:^(NSError *logOutError) {
            if (completion) {
                completion(logOutError == nil);
            }
        }];
    }];
}

// MARK: - Session Recovery

/**
 Distinguishes a rejected token from a failed first save that can reuse the same guest.
 @param error The request failure, or `nil` after success.
 @return `YES` only for Parse's invalid session token error.
 */
- (BOOL)isInvalidSessionError:(NSError *)error {
    return [error.domain isEqualToString:PFParseErrorDomain] && error.code == kPFErrorInvalidSessionToken;
}

- (BOOL)recoverFromInvalidSessionError:(NSError *)error {
    if (![self isInvalidSessionError:error]) return NO;

    [self beginSessionRecoveryRetry:NO];
    return YES;
}

- (void)retrySessionRecovery {
    [self beginSessionRecoveryRetry:YES];
}

/**
 Serializes replacement and retry so concurrent failures share one result.
 @param retry `YES` requires a previous failure and preserves an unsaved guest.
 `NO` starts recovery after a rejected token. Both paths publish the result on the main queue.
 */
- (void)beginSessionRecoveryRetry:(BOOL)retry {
    @synchronized (self) {
        if (self.isRecoveringSession || (retry && !self.sessionRecoveryError)) return;
        self.recoveringSession = YES;
    }

    /// A later login or logout owns the recovery status after a listener change.
    NSUInteger generation = self.recoveryGeneration;
#if TARGET_OS_IOS
    [self performSessionOperation:^(dispatch_block_t done) {
        if (generation != self.recoveryGeneration) {
            done();
            return;
        }
        [self recoverSessionRetry:retry completion:^(NSError *error) {
            if (generation != self.recoveryGeneration) {
                done();
                return;
            }
            dispatch_async(dispatch_get_main_queue(), ^{
                [self finishSessionRecoveryWithError:error];
                done();
            });
        }];
    }];
#else
    [self recoverSessionRetry:retry completion:^(NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (generation != self.recoveryGeneration) return;
            [self finishSessionRecoveryWithError:error];
        });
    }];
#endif
}

/**
 Resolves the guest after earlier account requests finish.
 @param retry Reuse a guest whose first save failed.
 @param finish Receives the result of the retry or full session replacement.
 */
- (void)recoverSessionRetry:(BOOL)retry completion:(LWSessionHandler)finish {
    /// A failed logout can leave the rejected identity in place. Only retry a save for a fresh guest.
    let guest = retry ? self.currentUser : nil;
    if (guest && !guest.objectId.length) {
        [self saveGuest:guest completion:finish];
    } else {
        [self replaceSessionWithCompletion:finish];
    }
}

/**
 Updates the retry state before notifying observers on the main queue.
 @param error The first save or recovery failure, or `nil` when recovery obtains a server ID.
 */
- (void)finishSessionRecoveryWithError:(NSError *)error {
    @synchronized (self) {
        self.sessionRecoveryError = error;
        self.recoveringSession = NO;
    }
    let name = error ? LWUserSessionRecoveryFailedNotification : LWUserSessionRecoveredNotification;
    [NSNotificationCenter.defaultCenter postNotificationName:name object:error];
}

- (void)resetAutomaticUser:(LWSessionHandler)completion {
    [PFUser logOutInBackgroundWithBlock:^(NSError *error) {
#if TARGET_OS_IOS
        if (!self.currentUser) [PFUser enableAutomaticUser];
#else
        [PFUser enableAutomaticUser];
#endif
        completion(error);
    }];
}

- (void)replaceSessionWithCompletion:(LWSessionHandler)completion {
    [self resetAutomaticUser:^(NSError *logOutError) {
        // Parse can report the rejected token again while revoking it. Only a new guest may replace it.
        let guest = self.currentUser;
        if (guest.objectId || !guest) {
            completion(logOutError ?: [NSError errorWithDomain:PFParseErrorDomain code:kPFErrorInvalidSessionToken userInfo:nil]);
            return;
        }
#if TARGET_OS_IOS
        [self publishLogoutWithGuest:guest];
#endif
        [self saveGuest:guest completion:completion];
    }];
}

// MARK: - User Content


- (BOOL)userIsAuthenticated {
#if TARGET_OS_IOS
    /// Both fields must come from the same visible listener.
    PFUser *listener = self.currentUser;
    return listener.email != nil && listener.isAuthenticated;
#else
    return PFUser.currentUser.email != nil && PFUser.currentUser.isAuthenticated;
#endif
}

- (NSString *)userEmail {
#if TARGET_OS_IOS
    return self.currentUser.email;
#else
    return PFUser.currentUser.email;
#endif
}

@end
