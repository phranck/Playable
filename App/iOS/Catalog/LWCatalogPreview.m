#import "LWCatalogViewController.h"

// Device test bundles also compile the detached fixtures. Device apps never include XCTest.
#if DEBUG && (TARGET_OS_SIMULATOR || __has_include(<XCTest/XCTest.h>))
#import "LWChannel+Convenience.h"
#import "LWChannelManager.h"
#import "LWUserManager.h"
#import "PFUser+Playable.h"

/// The same in-memory initialization and publication path used by the shared catalog tests.
@interface LWChannelManager (Preview)
/// Creates a separate catalog without opening a subscription.
- (instancetype)initSingleton;
/// Publishes local objects or a simulated connection failure without executing a query.
- (void)takeFetchedObjects:(nullable NSArray *)objects error:(nullable NSError *)error;
@end

/// The preview must not read the persisted Parse user, even if a session already exists.
@interface LWUserManager (Preview)
/// Creates an isolated session owner without configuring Parse.
- (instancetype)initSingleton;
@end

/// Preview changes use Parse's in-memory field operations without sending anything to a backend.
@interface LWPreviewGuest : PFUser
@end

@implementation LWPreviewGuest
/**
 Ends the fixture write synchronously. Local fields already reflect the requested membership.
 @param block Receives a successful save without a network request.
 */
- (void)saveInBackgroundWithBlock:(PFBooleanResultBlock)block {
    if (block) block(YES, nil);
}
@end

/// Exposes only the local subscription field read by the catalog.
@interface LWPreviewUsers : LWUserManager
/// A local Parse object. No save or fetch is performed.
@property (nonatomic, strong) PFUser *guest;
@end

@implementation LWPreviewUsers
/// Always returns the local fixture, including while the real app has no configuration.
- (PFUser *)currentUser { return self.guest; }
@end

/// Failed local requests must never involve the app's shared session owner.
@interface LWPreviewCatalog : LWChannelManager
@property (nonatomic, strong) LWPreviewUsers *users;
@end

@implementation LWPreviewCatalog
- (LWUserManager *)userManager { return self.users; }
@end

/// Only fixture publications affect this controller. Scene configuration failures belong to the device catalog.
@interface LWPreviewController : LWCatalogViewController
@end

@implementation LWPreviewController
- (void)loadingFailed {}
@end

/**
 Builds the same local object shape as `LWCatalogTests` with additional optional detail fields.
 @param name Unique fixture name, also used to derive a stable ID.
 @param state Actual channel state to pass through the shared parser.
 @param followers Sort key within the corresponding section.
 @returns An unsaved podcast with no network artwork or stream.
 */
static PFObject *LWPreviewPodcast(NSString *name, LWChannelState state, NSInteger followers) {
    /// A fixed audience makes listener and follower counts distinguishable in screenshots.
    const NSInteger listeners = 3;
    /// No Parse initialization, server query or persistent user is required for local objects.
    PFObject *object = [PFObject objectWithClassName:kLWChannelClassName dictionary:@{
        LWChannelFieldName: name, LWChannelFieldIsEnabled: @YES, LWChannelFieldListenerCount: @(listeners),
        LWChannelFieldFollowerCount: @(followers), LWChannelFieldState: [LWChannel stateStringForChannelState:state]
    }];
    object.objectId = name.lowercaseString;
    return object;
}

/**
 Builds all eight states, including equal follower counts and missing optional metadata.
 @param offline Restrict the fixture to nonplayable states for testing the empty live segment.
 @returns A detached array ready for the shared catalog's normal sorting path.
 */
static NSArray<PFObject *> *LWPreviewRows(BOOL offline) {
    /// The offline and online entries deliberately outrank playable entries by follower count.
    NSArray *others = @[LWPreviewPodcast(@"Zebra", LWChannelStateOnline, 80), LWPreviewPodcast(@"Delta", LWChannelStateOffline, 80),
                        LWPreviewPodcast(@"Foxtrot", LWChannelStateUndefined, 81)];
    if (offline) return others;
    /// The first podcast exercises the full link group and long, selectable metadata.
    PFObject *show = LWPreviewPodcast(@"Bravo", LWChannelStateLive, 12);
    show[LWChannelFieldCreator] = @"Bravo Studio";
    show[LWChannelFieldDescription] = [@"" stringByPaddingToLength:900 withString:@"A local recording with a long description for selection and scrolling.\n" startingAtIndex:0];
    show[LWChannelFieldWebsiteUrl] = @"https://example.invalid/";
    show[LWChannelFieldTwitterUsername] = @"bravo";
    show[LWChannelFieldChatUrl] = @"https://example.invalid/chat";
    return [others arrayByAddingObjectsFromArray:@[show, LWPreviewPodcast(@"Alpha", LWChannelStateTest, 7),
        LWPreviewPodcast(@"Echo", LWChannelStateBreak, 9), LWPreviewPodcast(@"Charlie", LWChannelStatePreshow, 12),
        LWPreviewPodcast(@"Golf", LWChannelStatePostShow, 9)]];
}

@implementation LWCatalogViewController (Preview)

#if TARGET_OS_SIMULATOR
+ (instancetype)previewIfRequested {
    /// Read only the current invocation. No preference survives a relaunch.
    NSArray<NSString *> *arguments = NSProcessInfo.processInfo.arguments;
    /// Ignore missing or malformed requests so normal startup has no implicit fixture mode.
    NSUInteger index = [arguments indexOfObject:@"-LWCatalogPreview"];
    if (index == NSNotFound || index + 1 >= arguments.count) return nil;
    return [self previewForMode:arguments[index + 1]];
}
#endif

/**
 Shares deterministic initial states with the hostless tests.
 @param mode Name of the requested fixture.
 @returns A detached controller, or `nil` for an unknown mode.
 */
+ (instancetype)previewForMode:(NSString *)mode {
    if (![@[@"grid", @"offline", @"loading", @"error", @"refresh", @"empty"] containsObject:mode]) return nil;
    /// Neither manager is a singleton, so any real foreground result is ignored by this controller.
    LWPreviewCatalog *catalog = [[LWPreviewCatalog alloc] initSingleton];
    /// Reuse the subscription implementation without touching `PFUser.currentUser`.
    LWPreviewUsers *users = [[LWPreviewUsers alloc] initSingleton];
    catalog.users = users;
    users.guest = [[LWPreviewGuest alloc] initWithClassName:PFUser.parseClassName];
    users.guest.objectId = NSUUID.UUID.UUIDString;
    users.guest[kChannelsKeyPath] = @[@"bravo", @"golf", @"foxtrot"];
    /// Retrying succeeds with a populated local catalog, including after a simulated first failure.
    NSArray *rows = LWPreviewRows([mode isEqual:@"offline"]);
    /// Local publication goes through the actual manager, including refresh error retention.
    LWCatalogViewController *controller = [[LWPreviewController alloc] initWithCatalog:catalog userManager:users defaults:nil refresh:^{
        [catalog takeFetchedObjects:rows error:nil];
    }];
    if ([mode isEqual:@"loading"]) return controller;
    if (![mode isEqual:@"error"]) [catalog takeFetchedObjects:[mode isEqual:@"empty"] ? @[] : rows error:nil];
    if ([mode isEqual:@"error"] || [mode isEqual:@"refresh"]) {
        /// The ordinary offline error cannot trigger session recovery or a network request.
        NSError *failure = [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorNotConnectedToInternet userInfo:nil];
        [catalog takeFetchedObjects:nil error:failure];
    }
    return controller;
}

@end
#endif
