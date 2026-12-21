//
//  Created by Frank Gregor on 01/03/2017.
//  Copyright © 2017 LAYERED. All rights reserved.
//

#import "LWUserManager.h"
#import "NSString+Tools.h"
#import "LWImageCache.h"

@interface LWUserManager ()
@property id notificationObserver;
@property (nonatomic, assign, getter=isRecoveringSession) BOOL recoveringSession;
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

- (BOOL)recoverFromInvalidSessionError:(NSError *)error {
    if (![error.domain isEqualToString:PFParseErrorDomain] || error.code != kPFErrorInvalidSessionToken) {
        return NO;
    }

    @synchronized (self) {
        if (self.isRecoveringSession) {
            return YES;
        }

        self.recoveringSession = YES;
    }

    LWLogError(@"the server no longer accepts the stored session, starting a fresh anonymous one");

    // -logOutInBackground clears the rejected token from the local store. The anonymous user that
    // replaces it is saved straight away, because everything waiting on this needs a session it can
    // actually use.
    [PFUser logOutInBackgroundWithBlock:^(NSError *logOutError) {
        [PFUser enableAutomaticUser];

        [PFUser.currentUser saveInBackgroundWithBlock:^(BOOL succeeded, NSError *saveError) {
            if (!succeeded) {
                LWLogError(@"could not start a fresh session: %@", saveError.localizedDescription);
            }

            self.recoveringSession = NO;

            dispatch_async(dispatch_get_main_queue(), ^{
                [NSNotificationCenter.defaultCenter postNotificationName:LWUserSessionRecoveredNotification object:nil];
            });
        }];
    }];

    return YES;
}

// MARK: - User Content

// Info's found here: https://docs.gravatar.com/api/avatars/images/
- (void)avatarImageForUser:(PFUser *)inUser withPlaceholderImage:(NSImage *)placeholderImage completion:(LWAvatarImageHandler)completion {
    let avatarSize = 96.0;
    if (inUser.email) {
        // Gravatar keys avatars by the SHA256 of the lower-cased email and resolves the same account
        // whether addressed by its MD5 or SHA256 hash, so existing avatars keep working.
        let imageURLString = [NSString stringWithFormat:@"https://www.gravatar.com/avatar/%@?s=%@&d=404", [inUser.email.lowercaseString sha256HEX], @(avatarSize)];
        [NSImage loadFromURL:[NSURL URLWithString:imageURLString]
            placeholderImage:placeholderImage
             prefetchHandler:^(NSImage *cachedImage) {
                 if (completion) {
                     cachedImage.size = placeholderImage.size;
                     completion(cachedImage);
                 }
             }
             fetchCompletion:^(NSImage *fetchedImage, BOOL isCached) {
                 if (completion) {
                     fetchedImage.size = placeholderImage.size;
                     completion(fetchedImage);
                 }
             }];
    }
}

- (BOOL)userIsAuthenticated {
    return PFUser.currentUser.email != nil && PFUser.currentUser.isAuthenticated;
}

- (NSString *)userEmail {
    return PFUser.currentUser.email;
}

@end
