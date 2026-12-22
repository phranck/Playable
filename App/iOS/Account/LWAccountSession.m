#import "LWAccountSession.h"

NSNotificationName const LWAccountSessionDidChange = @"LWAccountSessionDidChange";

/// The Mac login and signup forms require at least two characters in each credential.
static const NSUInteger LWMinimumCredentialLength = 2;

/**
 Trim only the address before sending it, as in the Mac account forms.
 @param input Email address as entered.
 @returns The submitted value without surrounding spaces or line breaks.
 */
static NSString *LWAccountTrim(NSString *input) {
    return [input stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
}

BOOL LWAccountCanSubmit(LWAccountOperation operation, NSString *username, NSString *password, NSString *email) {
    if (operation != LWAccountReset) {
        if (operation != LWAccountLogin && operation != LWAccountSignup) return NO;
        if (username.length < LWMinimumCredentialLength || password.length < LWMinimumCredentialLength) return NO;
        if (operation == LWAccountLogin) return YES;
    }
    /// Match `NSString+Tools` while the Mac category remains outside the iPhone target.
    static NSPredicate *address;
    /// The immutable predicate is shared by edits and final submission.
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        address = [NSPredicate predicateWithFormat:@"SELF MATCHES %@",
                   @"^[A-Z0-9a-z\\._%+-]+@([A-Za-z0-9-]+\\.)+[A-Za-z]{2,4}$"];
    });
    return [address evaluateWithObject:email];
}

@implementation LWAccountProfile
- (instancetype)initWithIdentifier:(NSString *)identifier username:(NSString *)username email:(NSString *)email avatarData:(NSData *)avatarData {
    self = [super init];
    if (!self) return nil;
    _identifier = identifier.copy;
    _username = username.copy;
    _email = email.copy;
    _avatarData = avatarData.copy;
    return self;
}
@end

/// Only the session assembles requests and invalidates their results.
@interface LWAccountRequest ()
@property (nonatomic, readwrite) LWAccountOperation operation;
@property (nonatomic, copy, readwrite) NSString *username;
@property (nonatomic, copy, readwrite) NSString *password;
@property (nonatomic, copy, readwrite) NSString *email;
@property (nonatomic, copy, readwrite, nullable) NSString *accountID;
@property (nonatomic, copy, readwrite) NSSet<NSString *> *guestFavorites;
@property (nonatomic, readwrite, getter=isCancelled) BOOL cancelled;
/// Only credential submissions can wait for a reversible dismissal. Initially `NO`.
@property (nonatomic) BOOL defersReply;
/// First response awaiting a decision, initially absent. It never retains the request.
@property (nonatomic, copy, nullable) dispatch_block_t deferredReply;
/// A prepared identity awaits the same dismissal decision as a buffered form reply.
@property (nonatomic, copy, nullable) void (^identityDecision)(BOOL accepted);
/// Once accepted, Parse can change its current user at any point before the callback.
@property (nonatomic) BOOL installingIdentity;
/// Discard credentials and any held result even if the service retains this token.
- (void)cancel;
@end
@implementation LWAccountRequest
- (void)cancel {
    self.cancelled = YES;
    self.password = @"";
    self.deferredReply = nil;
    /// Detach before the adapter releases its queue entry and starts another operation.
    void (^decision)(BOOL) = self.identityDecision;
    self.identityDecision = nil;
    if (decision) decision(NO);
}

- (void)resolveIdentityWithDecision:(void (^)(BOOL))decision {
    if (self.installingIdentity || self.identityDecision) return;
    self.password = @"";
    if (self.cancelled || (self.operation != LWAccountLogin && self.operation != LWAccountSignup)) {
        decision(NO);
    } else if (self.defersReply) {
        self.identityDecision = decision;
    } else {
        self.installingIdentity = YES;
        decision(YES);
    }
}
@end

/// The request object doubles as a unique token even when two submissions have identical values.
@interface LWAccountSession ()
@property (nonatomic, strong, readwrite, nullable) LWAccountProfile *profile;
@property (nonatomic, copy, readwrite) NSSet<NSString *> *favorites;
@property (nonatomic, readwrite) LWAccountOperation recovery;
@property (nonatomic, readwrite) LWAccountOperation completed;
@property (nonatomic, readwrite) LWAccountResult result;
/// Injected once. No production service is selected implicitly.
@property (nonatomic, strong) id<LWAccountService> service;
/// The only request allowed to commit. Initially absent.
@property (nonatomic, strong, nullable) LWAccountRequest *request;
/// A guest save after expiration does not imply the original operation succeeded.
@property (nonatomic) LWAccountOperation interrupted;
/// Retain only the identifier while revoking a deleted account.
@property (nonatomic, copy, nullable) NSString *deletedID;
@end

@implementation LWAccountSession
- (instancetype)initWithService:(id<LWAccountService>)service profile:(LWAccountProfile *)profile favorites:(NSSet<NSString *> *)favorites {
    self = [super init];
    if (!self) return nil;
    _service = service;
    _profile = profile;
    _favorites = favorites.copy;
    return self;
}

/// Release credentials even when an adapter retains a canceled token.
- (void)dealloc {
    [_request cancel];
}

- (LWAccountOperation)pending { return self.request.operation; }

/// Publish one coherent snapshot to observers of this session alone.
- (void)publish {
    [NSNotificationCenter.defaultCenter postNotificationName:LWAccountSessionDidChange object:self];
}

/// Detach the token before notifying the form so an immediate retry owns its own reply.
- (void)invalidate {
    /// Cancellation can release a queued identity change synchronously.
    LWAccountRequest *outgoing = self.request;
    self.request = nil;
    self.completed = LWAccountIdle;
    self.result = LWAccountSuccess;
    [outgoing cancel];
}

- (void)replaceProfile:(LWAccountProfile *)profile favorites:(NSSet<NSString *> *)favorites {
    [self invalidate];
    self.recovery = LWAccountIdle;
    self.deletedID = nil;
    self.interrupted = LWAccountIdle;
    self.profile = profile;
    self.favorites = favorites;
    [self publish];
}

- (void)refreshFavorites:(NSSet<NSString *> *)favorites {
    self.favorites = favorites;
}

- (void)deferFormReply:(BOOL)deferred {
    /// A replacement request cannot inherit this decision or the first response.
    LWAccountRequest *request = self.request;
    if (request.operation != LWAccountLogin && request.operation != LWAccountSignup && request.operation != LWAccountReset) return;
    if (request.installingIdentity) return;
    request.defersReply = deferred;
    if (!deferred && request.identityDecision) {
        /// The prepared result is consumed before any SDK operation can start.
        void (^decision)(BOOL) = request.identityDecision;
        request.identityDecision = nil;
        [request resolveIdentityWithDecision:decision];
        return;
    }
    if (deferred || !request.deferredReply) return;
    /// Detach before delivery because synchronous observers can start another operation.
    dispatch_block_t deliver = request.deferredReply;
    request.deferredReply = nil;
    deliver();
}

- (BOOL)deletionFailedDueToExpiration {
    return self.completed == LWAccountDelete && self.result == LWAccountSessionExpired;
}

- (void)leaveForm {
    /// Both the expiration and the guest save can arrive while the sheet is disappearing.
    if (self.deletionFailedDueToExpiration) return;
    [self discardGuestForm];
}

- (void)discardGuestForm {
    /// A profile has no credentials to abandon. Its last failure belongs to the session across presentations.
    if (self.request.installingIdentity) return;
    if (self.profile || self.pending == LWAccountLogout || self.pending == LWAccountSaveGuest || self.recovery) return;
    /// Dismissal during synchronous notification must not erase a result for later observers.
    if (!self.request && self.result == LWAccountSuccess) return;
    [self invalidate];
    [self publish];
}

- (void)submit:(LWAccountOperation)operation username:(NSString *)username password:(NSString *)password email:(NSString *)email {
    if (self.profile || self.pending || self.recovery || !LWAccountCanSubmit(operation, username, password, email)) return;
    [self start:operation username:operation == LWAccountReset ? @"" : username
        password:operation == LWAccountReset ? @"" : password email:operation == LWAccountLogin ? @"" : LWAccountTrim(email)];
}

- (void)logout {
    if (self.profile && !self.pending && !self.recovery) [self startStep:LWAccountLogout];
}

- (void)deleteConfirmedProfile:(LWAccountProfile *)profile {
    if (profile && self.profile == profile && !self.pending && !self.recovery) [self startStep:LWAccountDelete];
}

- (void)retryRecovery {
    if (self.recovery && !self.pending) [self startStep:self.recovery];
}

/**
 Start a step that must never receive credentials.
 @param operation Deletion, revocation or guest persistence.
 */
- (void)startStep:(LWAccountOperation)operation {
    [self start:operation username:@"" password:@"" email:@""];
}

/**
 Install the token before publishing progress or invoking a synchronous adapter.
 @param operation The accepted form or session step.
 @param username Exact username when required, empty otherwise.
 @param password Exact password when required, empty otherwise.
 @param email Normalized address when required, empty otherwise.
 */
- (void)start:(LWAccountOperation)operation username:(NSString *)username password:(NSString *)password email:(NSString *)email {
    /// Only signup receives a snapshot of the guest's pending subscriptions.
    LWAccountRequest *request = LWAccountRequest.new;
    request.operation = operation;
    request.username = username;
    request.password = password;
    request.email = email;
    request.accountID = self.profile.identifier ?: self.deletedID;
    request.guestFavorites = operation == LWAccountSignup ? self.favorites : NSSet.set;
    self.request = request;
    self.completed = LWAccountIdle;
    self.result = LWAccountSuccess;
    [self publish];
    if (self.request != request) return;
    /// A retained callback must not keep an abandoned sheet or session alive.
    __weak typeof(self) weakSelf = self;
    [self.service performRequest:request reply:^(LWAccountResult result, LWAccountProfile *profile, NSSet<NSString *> *favorites) {
        if (weakSelf.request != request || request.deferredReply) return;
        request.password = @"";
        /// The service may reuse a mutable set while the sheet is still moving.
        NSSet<NSString *> *snapshot = favorites.copy;
        /// Only the active token can deliver. Cancellation and replacement discard its block.
        dispatch_block_t deliver = ^{
            /// Hold the session through synchronous follow-up operations.
            LWAccountSession *session = weakSelf;
            session.request = nil;
            [session finish:operation result:result profile:profile favorites:snapshot];
        };
        if (request.defersReply) request.deferredReply = deliver;
        else deliver();
    }];
}

/**
 Only complete identities may replace the visible account. Once removed, its favorites must
 stay unavailable even when the subsequent revocation or guest save needs another attempt.
 @param operation The step whose token was consumed.
 @param result Classified service response.
 @param profile New authenticated identity, if any.
 @param favorites Complete list for an existing account or saved guest.
 */
- (void)finish:(LWAccountOperation)operation result:(LWAccountResult)result profile:(LWAccountProfile *)profile favorites:(NSSet<NSString *> *)favorites {
    if (result == LWAccountSuccess) {
        if ((operation == LWAccountLogin || operation == LWAccountSignup) && !profile.identifier.length) result = LWAccountFailure;
        if ((operation == LWAccountLogin || operation == LWAccountSaveGuest) && !favorites) result = LWAccountFailure;
    }
    if (result == LWAccountSessionExpired && operation != LWAccountSaveGuest) {
        /// An expired token achieves revocation, but never proves deletion or authentication.
        self.interrupted = operation == LWAccountLogout ? LWAccountIdle : operation;
        [self prepareGuest];
        return;
    }
    if (result == LWAccountSuccess) {
        self.recovery = LWAccountIdle;
        switch (operation) {
            case LWAccountSignup:
            case LWAccountLogin:
                self.profile = profile;
                if (operation == LWAccountLogin) self.favorites = favorites;
                break;
            case LWAccountDelete:
                self.deletedID = self.profile.identifier;
                self.profile = nil;
                self.favorites = NSSet.set;
                [self startStep:LWAccountLogout];
                return;
            case LWAccountLogout:
                [self prepareGuest];
                return;
            case LWAccountSaveGuest:
                self.favorites = favorites;
                if (self.interrupted) {
                    operation = self.interrupted;
                    result = LWAccountSessionExpired;
                    self.interrupted = LWAccountIdle;
                }
                break;
            case LWAccountReset:
            case LWAccountIdle:
                break;
        }
    } else if (operation == LWAccountSaveGuest || (operation == LWAccountLogout && self.deletedID)) {
        self.recovery = operation;
    }
    self.completed = operation;
    self.result = result;
    [self publish];
}

/// A revoked token cannot be reused. The adapter must confirm persistence before success.
- (void)prepareGuest {
    self.deletedID = nil;
    self.profile = nil;
    self.favorites = NSSet.set;
    self.recovery = LWAccountIdle;
    [self startStep:LWAccountSaveGuest];
}
@end
