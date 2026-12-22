#import "LWAccountSession.h"
#import "LWUserManager.h"

NS_ASSUME_NONNULL_BEGIN

@class LWPodcastFavorites;

/**
 Finalize a prepared credential response on the main queue. A rejection must discard the preparation
 without installing an SDK identity. An accepted registration upgrades the exact guest in place.
 @param accepted The form still owns the request and its dismissal is no longer pending.
 @param completion Called once after installation or discard, with the active account only on success.
 */
typedef void (^LWAccountIdentityDecision)(BOOL accepted, PFUserResultBlock completion);

/**
 Deliver a reversible result without modifying the current listener or installation.
 @param decision Required on success. Never retain the submitted password in this block.
 @param error Parse or transport failure before any change to the anonymous listener.
 */
typedef void (^LWAccountPrepared)(LWAccountIdentityDecision _Nullable decision, NSError *_Nullable error);

/// The server must support preparing an upgrade without changing the existing anonymous account.
@protocol LWAccountRegistration <NSObject>
/**
 Reserve the registration for the confirmed guest. Only acceptance may convert the guest.
 @param request Credentials for this attempt only.
 @param guest Saved anonymous user. Its identity and provider must survive rejection or failure.
 @param favorites Current selection including unsaved edits.
 @param prepared Main queue callback, including on cancellation. Resolve uncertain commits before reporting failure.
 */
- (void)prepareRegistration:(LWAccountRequest *)request guest:(PFUser *)guest
                  favorites:(NSSet<NSString *> *)favorites prepared:(LWAccountPrepared)prepared;
@end

/// One main queue adapter per shared account session, created after backend configuration.
@interface LWAccountLiveService : NSObject <LWAccountService>
/**
 Bind the same manager and selection as the catalog without creating another Parse client.
 @param users Owner of the serialized session.
 @param favorites Catalog selection owned by this manager.
 @param registration Reversible guest upgrade provider. Without one, signup fails before changing the guest.
 @returns An adapter with no outstanding requests.
 */
- (instancetype)initWithUsers:(LWUserManager *)users favorites:(LWPodcastFavorites *)favorites
                 registration:(nullable id<LWAccountRegistration>)registration;
- (instancetype)init NS_UNAVAILABLE;
/// Returns the shared session for both entry points. The caller retains it across presentations.
- (LWAccountSession *)accountSession;
/// A local logout can succeed even when remote revocation fails. Cleared on the next account transition.
@property (nonatomic, readonly, nullable) NSError *revocationError;
@end

NS_ASSUME_NONNULL_END
