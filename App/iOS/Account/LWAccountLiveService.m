#import "LWAccountLiveService.h"
#import "LWBackendSwitch.h"
#import "PFUser+Playable.h"

/**
 Finalize a prepared login on the main queue. A rejection discards the token without installing it.
 @param accepted The form still owns the request and its dismissal is no longer pending.
 @param completion Called once after installation or discard, with the active account only on success.
 */
typedef void (^LWAccountIdentityDecision)(BOOL accepted, PFUserResultBlock completion);

/**
 Deliver a login result without modifying the current listener or installation.
 @param decision Required on success. Never retain the submitted password in this block.
 @param error Parse or transport failure before any change to the guest.
 */
typedef void (^LWAccountPrepared)(LWAccountIdentityDecision decision, NSError *error);

/**
 Interpret errors in the context of their operation. A rejected provisional token cannot expire the guest.
 @param error Parse or transport failure. A missing result without an error also fails.
 @param operation Step that failed.
 @returns The existing form classification, without exposing server text.
 */
static LWAccountResult LWAccountError(NSError *error, LWAccountOperation operation) {
    if ([error.domain isEqual:NSURLErrorDomain]) return LWAccountNetworkFailure;
    if (![error.domain isEqual:PFParseErrorDomain]) return LWAccountFailure;
    switch (error.code) {
        case kPFErrorConnectionFailed:
        case kPFErrorTimeout: return LWAccountNetworkFailure;
        case kPFErrorObjectNotFound:
            if (operation == LWAccountLogin) return LWAccountInvalidCredentials;
            if (operation == LWAccountReset) return LWAccountUnknownEmail;
            break;
        case kPFErrorUserWithEmailNotFound: return operation == LWAccountReset ? LWAccountUnknownEmail : LWAccountFailure;
        case kPFErrorUsernameTaken: return operation == LWAccountSignup ? LWAccountUsernameTaken : LWAccountFailure;
        case kPFErrorUserEmailTaken: return operation == LWAccountSignup ? LWAccountEmailTaken : LWAccountFailure;
        case kPFErrorInvalidSessionToken:
            if (operation == LWAccountDelete || operation == LWAccountLogout || operation == LWAccountSignup) return LWAccountSessionExpired;
            break;
        default: break;
    }
    return LWAccountFailure;
}

/**
 Detach display fields without retaining a session token.
 @param user Active listener, possibly anonymous or absent.
 @returns A profile only for a saved account.
 */
static LWAccountProfile *LWProfileForListener(PFUser *user) {
    if (!user.objectId.length || [PFAnonymousUtils isLinkedWithUser:user] || !user.username.length) return nil;
    return [[LWAccountProfile alloc] initWithIdentifier:user.objectId username:user.username email:user.email ?: @""
                                           avatarURL:[user avatarURLWithPixels:LWAccountAvatarPixels]];
}

/// The manager serializes writes. Immediate cleanup steps share their predecessor's queue entry.
@interface LWAccountLiveService () <NSURLSessionTaskDelegate>
/// Catalog session owner, injected once.
@property (nonatomic, strong) LWUserManager *users;
/// Includes pending taps that are absent from the last saved Parse object.
@property (nonatomic, strong) LWPodcastFavorites *selection;
/// The sheet owner retains the session, which itself retains this service.
@property (nonatomic, weak) LWAccountSession *session;
/// Exact owner of the last snapshot, including guests without an object ID.
@property (nonatomic, strong) PFUser *listener;
/// The operation's reply incorporates its own synchronous catalog publications.
@property (nonatomic) BOOL changingListener;
/// Only a synchronous follow-up may consume this release block. Initially absent.
@property (nonatomic, copy) dispatch_block_t continuation;
/// The one cleanup operation allowed to reuse the active entry.
@property (nonatomic) LWAccountOperation following;
/// Remote revocation errors survive successful local sign-out.
@property (nonatomic, strong, readwrite) NSError *revocationError;
@end

@implementation LWAccountLiveService
- (instancetype)initWithUsers:(LWUserManager *)users favorites:(LWPodcastFavorites *)favorites {
    self = [super init];
    if (!self) return nil;
    _users = users;
    _selection = favorites;
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(selectionChanged:) name:LWPodcastFavoritesDidChangeNotification object:favorites];
    return self;
}

- (LWAccountSession *)accountSession {
    /// Both entry points must retain the same state through a late logout or deletion callback.
    LWAccountSession *session = self.session;
    if (session) return session;
    [self.selection reload];
    self.listener = self.users.currentUser;
    session = [[LWAccountSession alloc] initWithService:self profile:LWProfileForListener(self.listener) favorites:self.selection.channelIDs];
    self.session = session;
    return session;
}

/**
 A confirmed instance of the same anonymous listener can keep its submission and pending choices.
 A changed profile invalidates a deletion confirmation even when the account ID stays the same.
 @param note Publication from the injected selection only.
 */
- (void)selectionChanged:(NSNotification *)note {
    if (!self.session || self.changingListener) return;
    /// A guest's first save can replace its instance before the callback.
    PFUser *current = self.users.currentUser;
    LWGuestContinuation continuity = [self.users continuationFromGuest:self.listener toUser:current];
    if (continuity == LWGuestContinuationPending) return;
    /// A retired listener remains available only for cleanup.
    if (!current && self.listener && self.listener == self.users.accountSessionUser) return;
    LWAccountProfile *profile = LWProfileForListener(current);
    LWAccountProfile *previous = self.session.profile;
    BOOL sameProfile = (!previous && !profile) || ([previous.identifier isEqual:profile.identifier] &&
        [previous.username isEqual:profile.username] && [previous.email isEqual:profile.email]);
    BOOL sameOwner = current == self.listener || continuity == LWGuestContinuationConfirmed;
    self.listener = current;
    if (!sameOwner || !sameProfile) {
        self.revocationError = nil;
        [self.session replaceProfile:profile favorites:self.selection.channelIDs];
        return;
    }
    [self.session refreshFavorites:self.selection.channelIDs];
    if (self.session.recovery == LWAccountSaveGuest && current.objectId.length && !profile && !self.users.sessionRecoveryError) {
        [self.session retryRecovery];
    }
}

/**
 Reject redirects so the credentials and token stay on the validated endpoint.
 @param session Ephemeral command transport.
 @param task Redirected task.
 @param response Redirect response.
 @param request Proposed request, always rejected.
 @param completionHandler Receives `nil` to stop the redirect.
 */
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task willPerformHTTPRedirection:(NSHTTPURLResponse *)response
        newRequest:(NSURLRequest *)request completionHandler:(void (^)(NSURLRequest *))completionHandler {
    completionHandler(nil);
}

/**
 Parse's normal login writes the SDK user before its callback. Keep a revocable session outside
 Parse until the form accepts it. Only the validated app configuration supplies the destination.
 @param credentials JSON login fields, or `nil` to discard a provisional token.
 @param token Only the provisional session to revoke, never the active guest's token.
 @param completion Main queue result. Never log the body or persist credentials.
 */
- (void)sendCredentials:(NSDictionary *)credentials revoke:(NSString *)token completion:(PFStringResultBlock)completion {
    /// Tests and simulator previews have no usable configuration.
    NSString *server = LWBackendSwitch.serverUrl;
    NSString *application = LWBackendSwitch.applicationId;
    NSString *key = LWBackendSwitch.clientKey;
    if (!server || !application || !key) { completion(nil, nil); return; }
    /// Match Parse's POST commands, keeping the password out of the URL.
    NSURL *url = [[NSURL URLWithString:server] URLByAppendingPathComponent:token ? @"logout" : @"login"];
    NSMutableURLRequest *command = [NSMutableURLRequest requestWithURL:url];
    command.HTTPMethod = @"POST";
    [command setValue:application forHTTPHeaderField:@"X-Parse-Application-Id"];
    [command setValue:key forHTTPHeaderField:@"X-Parse-Client-Key"];
    [command setValue:@"1" forHTTPHeaderField:@"X-Parse-Revocable-Session"];
    [command setValue:PFInstallation.currentInstallation.installationId forHTTPHeaderField:@"X-Parse-Installation-Id"];
    if (token) [command setValue:token forHTTPHeaderField:@"X-Parse-Session-Token"];
    else {
        [command setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
        command.HTTPBody = [NSJSONSerialization dataWithJSONObject:credentials options:0 error:nil];
        if (!command.HTTPBody) { completion(nil, nil); return; }
    }
    /// Each request has private storage and a finite delegate lifetime.
    NSURLSessionConfiguration *configuration = NSURLSessionConfiguration.ephemeralSessionConfiguration;
    configuration.URLCache = nil;
    configuration.HTTPCookieStorage = nil;
    configuration.URLCredentialStorage = nil;
    NSURLSession *transport = [NSURLSession sessionWithConfiguration:configuration delegate:self delegateQueue:NSOperationQueue.mainQueue];
    [[transport dataTaskWithRequest:command completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        /// Reject malformed responses before giving Parse an opportunity to replace the guest.
        id payload = data.length ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        NSDictionary *body = [payload isKindOfClass:NSDictionary.class] ? payload : nil;
        NSInteger status = [(NSHTTPURLResponse *)response statusCode];
        if (error || status / 100 != 2 || body[@"code"]) {
            NSNumber *code = [body[@"code"] isKindOfClass:NSNumber.class] ? body[@"code"] : nil;
            completion(nil, error ?: [NSError errorWithDomain:PFParseErrorDomain code:code.integerValue userInfo:nil]);
            return;
        }
        NSString *candidate = body[@"sessionToken"];
        completion([candidate isKindOfClass:NSString.class] ? candidate : nil, nil);
    }] resume];
    [transport finishTasksAndInvalidate];
}

/**
 The SDK can switch users before delivering its callback. Only an accepted result reaches this method.
 @param token Provisional token, never the anonymous listener's token.
 @param completion Main queue callback after SDK installation.
 */
- (void)installToken:(NSString *)token completion:(PFUserResultBlock)completion {
    [PFUser becomeInBackground:token block:completion];
}

/**
 Authenticate without mutating the SDK. Only the decision block can install the returned token.
 @param request Active login attempt.
 @param prepared Main queue result, including missing tokens and rejected credentials.
 */
- (void)prepareLogin:(LWAccountRequest *)request prepared:(LWAccountPrepared)prepared {
    [self sendCredentials:@{@"username":request.username, @"password":request.password} revoke:nil completion:^(NSString *token, NSError *error) {
        if (!token.length || error) { prepared(nil, error); return; }
        prepared(^(BOOL accepted, PFUserResultBlock completion) {
            if (!accepted) {
                [self sendCredentials:nil revoke:token completion:^(NSString *unused, NSError *failure) { completion(nil, failure); }];
                return;
            }
            [self installToken:token completion:^(PFUser *user, NSError *failure) {
                if (!user) [self sendCredentials:nil revoke:token completion:^(NSString *unused, NSError *ignored) {}];
                completion(user, failure);
            }];
        }, nil);
    }];
}

/**
 A confirmed deletion or expired session loses access before revocation. Hand off synchronous
 cleanup to the same queue entry. If the owner has gone away, release it here.
 @param request Completed step.
 @param result Outcome of this step alone.
 @param reply The session can immediately submit the next cleanup step.
 @param done Releases the queue unless the next step has consumed it.
 */
- (void)finishRequest:(LWAccountRequest *)request result:(LWAccountResult)result reply:(LWAccountReply)reply done:(dispatch_block_t)done {
    if (request.cancelled) { done(); return; }
    /// An expired deletion never counts as confirmed removal.
    BOOL deleted = request.operation == LWAccountDelete && result == LWAccountSuccess;
    BOOL expired = result == LWAccountSessionExpired && request.operation != LWAccountSaveGuest;
    if (deleted || expired) {
        self.changingListener = YES;
        [self.users retireAccountListener:self.listener];
        self.changingListener = NO;
    }
    if (deleted || expired || (request.operation == LWAccountLogout && result == LWAccountSuccess)) {
        self.following = deleted ? LWAccountLogout : LWAccountSaveGuest;
        self.continuation = done;
        reply(result, nil, nil);
        if (!self.continuation) return;
        self.continuation = nil;
        self.following = LWAccountIdle;
    } else {
        reply(result, nil, request.operation == LWAccountSaveGuest ? self.selection.channelIDs : nil);
    }
    done();
}

/**
 Only the first prepared result can claim a decision. Cancellation releases the manager after
 discard, even if the request lost its owner while the sheet was disappearing.
 @param request Login bound to this guest.
 @param guest Confirmed current anonymous listener.
 @param reply Delivers the adopted account or the classified error.
 @param done Releases the single manager operation.
 */
- (void)authenticate:(LWAccountRequest *)request guest:(PFUser *)guest reply:(LWAccountReply)reply done:(dispatch_block_t)done {
    __block BOOL received = NO;
    [self prepareLogin:request prepared:^(LWAccountIdentityDecision decision, NSError *error) {
        if (received) return;
        received = YES;
        if (!decision || error) {
            if (guest != self.users.currentUser) [self.selection reload];
            [self finishRequest:request result:LWAccountError(error, LWAccountLogin) reply:reply done:done];
            return;
        }
        [request resolveIdentityWithDecision:^(BOOL accepted) {
            /// A replacement while the gesture is pending must discard the provisional login.
            BOOL install = accepted && guest == self.users.currentUser && [PFAnonymousUtils isLinkedWithUser:guest];
            /// Keep the session alive only after acceptance. A held decision must remain cancelable.
            LWAccountSession *committingSession = install ? self.session : nil;
            self.changingListener = install;
            /// A repeated completion must never release the next operation's queue entry.
            __block BOOL resolved = NO;
            decision(install, ^(PFUser *account, NSError *failure) {
                (void)committingSession;
                if (resolved) return;
                resolved = YES;
                if (!install) {
                    if (self.listener != self.users.currentUser) [self.selection reload];
                    if (!request.cancelled) reply(LWAccountFailure, nil, nil);
                    done();
                    return;
                }
                /// The live manager verifies the SDK instance before changing the installation.
                LWAccountProfile *profile = LWProfileForListener(account);
                BOOL adopted = !request.cancelled && !failure && profile && [self.users adoptAccount:account registration:NO];
                self.changingListener = NO;
                if (adopted) {
                    self.listener = account;
                    self.revocationError = nil;
                    reply(LWAccountSuccess, profile, self.selection.channelIDs);
                    done();
                } else {
                    if (!request.cancelled && guest != self.users.currentUser) [self.selection reload];
                    [self finishRequest:request result:LWAccountError(failure, LWAccountLogin) reply:reply done:done];
                }
            });
        }];
    }];
}

/**
 Closing the form can only prevent a signup that has not been sent. Afterwards the result belongs to
 the shared session, with or without a visible form.
 @param request Signup bound to this guest.
 @param guest Current anonymous listener, upgraded in place.
 @param reply Delivers the registered account or the classified error.
 @param done Releases the single manager operation.
 */
- (void)registerGuest:(PFUser *)guest request:(LWAccountRequest *)request reply:(LWAccountReply)reply done:(dispatch_block_t)done {
    /// Accepting the request clears its password.
    NSString *password = request.password;
    [request resolveIdentityWithDecision:^(BOOL accepted) {
        if (!accepted || guest != self.users.currentUser) {
            if (accepted) {
                [self.selection reload];
                reply(LWAccountFailure, nil, nil);
            }
            done();
            return;
        }
        LWAccountSession *session = self.session;
        /// The guest carries the submitted name before the server has answered. It is not a profile yet.
        self.changingListener = YES;
        [self.users registerGuest:guest username:request.username password:password email:request.email completion:^(PFUser *account, NSError *error) {
            LWAccountProfile *profile = LWProfileForListener(account);
            BOOL adopted = profile && [self.users adoptAccount:account registration:YES];
            self.changingListener = NO;
            /// Include choices made while the signup was in flight.
            [session refreshFavorites:self.selection.channelIDs];
            if (adopted) {
                self.revocationError = nil;
                reply(LWAccountSuccess, profile, self.selection.channelIDs);
                done();
                return;
            }
            if (guest != self.users.currentUser) [self.selection reload];
            [self finishRequest:request result:LWAccountError(error, LWAccountSignup) reply:reply done:done];
        }];
    }];
}

/**
 Expiration can enter guest persistence with a rejected account still in Parse. A replacement
 from another login must never be logged out.
 @param request Logout or guest save.
 @param owner Exact listener selected inside the manager queue.
 @param reply Main queue completion for the requested step.
 @param done Releases the queue after the final callback.
 */
- (void)cleanUp:(LWAccountRequest *)request owner:(PFUser *)owner reply:(LWAccountReply)reply done:(dispatch_block_t)done {
    self.changingListener = YES;
    if (request.operation == LWAccountLogout || !self.users.currentUser) {
        [self.users endAccountSession:owner completion:^(PFUser *guest, NSError *error) {
            self.changingListener = NO;
            self.revocationError = error;
            if (guest) self.listener = guest;
            else if (owner != self.users.accountSessionUser) [self.selection reload];
            if (guest && request.operation == LWAccountSaveGuest) {
                [self cleanUp:request owner:guest reply:reply done:done];
                return;
            }
            [self finishRequest:request result:guest ? LWAccountSuccess : LWAccountError(error, request.operation) reply:reply done:done];
        }];
    } else {
        [self.users persistAccountGuest:owner completion:^(PFUser *guest, NSError *error) {
            self.changingListener = NO;
            if (guest) self.listener = guest;
            else if (owner != self.users.accountSessionUser) [self.selection reload];
            [self finishRequest:request result:guest ? LWAccountSuccess : LWAccountError(error, request.operation) reply:reply done:done];
        }];
    }
}

/**
 Validate identity again after earlier session writes, including a guest's first save.
 @param request Session token for a single operation.
 @param owner Listener at submission time, before waiting for the queue.
 @param reply Main queue completion for this step.
 @param done Release only after the last callback or a canceled queued request.
 */
- (void)runRequest:(LWAccountRequest *)request owner:(PFUser *)owner reply:(LWAccountReply)reply done:(dispatch_block_t)done {
    if (request.cancelled) { done(); return; }
    /// Parse may replace an unsaved guest with the confirmed instance during an earlier retry.
    PFUser *current = self.users.accountSessionUser;
    if (!current || (owner != current && [self.users continuationFromGuest:owner toUser:current] != LWGuestContinuationConfirmed) ||
        (request.accountID && ![request.accountID isEqual:current.objectId])) {
        [self.selection reload];
        if (!request.cancelled) reply(LWAccountFailure, nil, nil);
        done();
        return;
    }
    self.listener = current;
    switch (request.operation) {
        case LWAccountLogin:
        case LWAccountSignup:
            if (![PFAnonymousUtils isLinkedWithUser:current] || current != self.users.currentUser) break;
            if (request.operation == LWAccountSignup) [self registerGuest:current request:request reply:reply done:done];
            else [self authenticate:request guest:current reply:reply done:done];
            return;
        case LWAccountReset: {
            [self.users resetPasswordForEmail:request.email success:^{
                reply(LWAccountSuccess, nil, nil);
                done();
            } failure:^(NSError *error) {
                reply(LWAccountError(error, LWAccountReset), nil, nil);
                done();
            }];
            return;
        }
        case LWAccountDelete: {
            if (!request.accountID || current != self.users.currentUser || [PFAnonymousUtils isLinkedWithUser:current]) break;
            /// A profile refresh cannot cancel a deletion that has already reached Parse.
            self.changingListener = YES;
            [current deleteInBackgroundWithBlock:^(BOOL succeeded, NSError *error) {
                self.changingListener = NO;
                if (current != self.users.currentUser || !succeeded || error) [self.selection reload];
                [self finishRequest:request result:succeeded && !error ? LWAccountSuccess : LWAccountError(error, LWAccountDelete) reply:reply done:done];
            }];
            return;
        }
        case LWAccountLogout:
        case LWAccountSaveGuest:
            [self cleanUp:request owner:current reply:reply done:done];
            return;
        case LWAccountIdle: break;
    }
    reply(LWAccountFailure, nil, nil);
    done();
}

- (void)performRequest:(LWAccountRequest *)request reply:(LWAccountReply)reply {
    /// A later account cannot inherit a destructive request.
    PFUser *owner = self.listener;
    if (self.continuation && request.operation == self.following) {
        dispatch_block_t done = self.continuation;
        self.continuation = nil;
        self.following = LWAccountIdle;
        [self runRequest:request owner:owner reply:reply done:done];
        return;
    }
    [self.users performSessionOperation:^(dispatch_block_t done) {
        /// An irreversible profile operation owns its cleanup through the final callback.
        BOOL cleanup = request.operation == LWAccountDelete || request.operation == LWAccountLogout || request.operation == LWAccountSaveGuest;
        LWAccountSession *activeSession = cleanup ? self.session : nil;
        [self runRequest:request owner:owner reply:reply done:^{
            (void)activeSession;
            done();
        }];
    }];
}
@end
