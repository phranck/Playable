#import "LWAccountSession.h"
#import "LWUserManager.h"

NS_ASSUME_NONNULL_BEGIN

@class LWPodcastFavorites;

/// One main queue adapter per shared account session, created after backend configuration.
@interface LWAccountLiveService : NSObject <LWAccountService>
/**
 Bind the same manager and selection as the catalog without creating another Parse client.
 @param users Owner of the serialized session.
 @param favorites Catalog selection owned by this manager.
 @returns An adapter with no outstanding requests.
 */
- (instancetype)initWithUsers:(LWUserManager *)users favorites:(LWPodcastFavorites *)favorites;
- (instancetype)init NS_UNAVAILABLE;
/// Returns the shared session for both entry points. The caller retains it across presentations.
- (LWAccountSession *)accountSession;
/// A local logout can succeed even when remote revocation fails. Cleared on the next account transition.
@property (nonatomic, readonly, nullable) NSError *revocationError;
@end

NS_ASSUME_NONNULL_END
