//
//  Created by Frank Gregor on 01/03/2017.
//  Copyright © 2017 LAYERED. All rights reserved.
//

#import "LWUserManager.h"
#import "LWBackendSwitch.h"
#import "LWCatalogNotifications.h"
#import "Macros.h"

@interface LWUserManager ()
@property id notificationObserver;
@property (nonatomic, readwrite, getter=isRecoveringSession) BOOL recoveringSession;
/// Keep the failure available to observers that attach after the notification.
@property (nullable, nonatomic, strong, readwrite) NSError *sessionRecoveryError;
@end

@implementation LWUserManager

LW_SINGLETON(sharedManager)

- (instancetype)initSingleton {
    self = [super init];
    if (!self) return nil;

    _notificationObserver = nil;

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

- (PFUser *)currentUser {
    return PFUser.currentUser;
}

- (void)prepareSessionWithCompletion:(LWSessionHandler)completion {
    let user = self.currentUser;
    if (user.objectId.length) {
        [user fetchInBackgroundWithBlock:^(PFObject *object, NSError *error) {
            completion(error);
        }];
        return;
    }

    [self saveGuest:user completion:^(NSError *error) {
        if (error && !user.objectId.length && ![self isInvalidSessionError:error]) {
            // No catalog request can retry this save. Publish the failure before the scene decides
            // whether to load, preserving the automatic guest and its pending changes.
            dispatch_async(dispatch_get_main_queue(), ^{
                [self finishSessionRecoveryWithError:error];
                completion(error);
            });
            return;
        }
        completion(error);
    }];
}

// A fresh automatic user has no server identity until the first save succeeds.
- (void)saveGuest:(PFUser *)user completion:(LWSessionHandler)completion {
    let missingGuest = [NSError errorWithDomain:PFParseErrorDomain code:kPFErrorInvalidSessionToken userInfo:nil];
    if (!user) {
        completion(missingGuest);
        return;
    }
    [user saveInBackgroundWithBlock:^(BOOL succeeded, NSError *error) {
        completion(succeeded && user.objectId.length ? nil : (error ?: missingGuest));
    }];
}

- (void)saveAnonymousUser {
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
}

- (void)signupInBackgroundWithUsername:(NSString *)username password:(NSString *)password email:(NSString *)email success:(LWSignUpSuccessHandler)success failure:(LWSignUpFailureHandler)failure {
    let nc = NSNotificationCenter.defaultCenter;

    let user = PFUser.currentUser;
    user.username = [username copy];
    user.password = [password copy];
    user.email    = [email copy];

    [user signUpInBackgroundWithBlock:^(BOOL succeeded, NSError *error) {
        if (succeeded) {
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
    }];
}

- (void)loginInBackgroundWithUsername:(NSString *)username password:(NSString *)password success:(LWLoginSuccessHandler)success failure:(LWLoginFailureHandler)failure {
    let nc = NSNotificationCenter.defaultCenter;

    [PFUser logInWithUsernameInBackground:username password:password block:^(PFUser *currentUser, NSError *error) {
        if (currentUser) {
            let installation = PFInstallation.currentInstallation;
            installation[kUserKeyPath] = currentUser;
            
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
    }];
}

- (void)logOutInBackgroundWithCompletion:(PFUserLogoutResultBlock)completion {
    [PFUser logOutInBackgroundWithBlock:^(NSError *error) {
        if (!error) {
            if (PFUser.currentUser == nil) {
                [PFUser enableAutomaticUser];
            }

            PFInstallation.currentInstallation.channels = NSArray.new;
            [self saveAnonymousUser];

            [NSNotificationCenter.defaultCenter postNotificationName:LWLogOutNotification object:nil];

            if (completion) {
                completion(nil);
            }
        }
        else {
            if (completion) {
                completion(error);
            }
        }
    }];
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

    /// Observers can read the final state or retry immediately when the notification arrives.
    LWSessionHandler finish = ^(NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self finishSessionRecoveryWithError:error];
        });
    };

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
        [PFUser enableAutomaticUser];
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
        [self saveGuest:guest completion:completion];
    }];
}

// MARK: - User Content


- (BOOL)userIsAuthenticated {
    return PFUser.currentUser.email != nil && PFUser.currentUser.isAuthenticated;
}

- (NSString *)userEmail {
    return PFUser.currentUser.email;
}

@end
