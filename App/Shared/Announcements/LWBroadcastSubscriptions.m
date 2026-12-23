#import "LWBroadcastSubscriptions.h"
#import <CommonCrypto/CommonDigest.h>
#import "LWCatalogNotifications.h"
#import "LWChannelManager.h"
#import "PFUser+Playable.h"
#import "LWUserManager.h"
#import "Macros.h"

/// Part of every identifier. Raise it when the content of the notifications changes, so that saved ones are replaced.
static NSString *const LWBroadcastSubscriptionsVersion = @"3";
/// Name of the silent subscription in its identifier, where the others have a state.
static NSString *const LWBroadcastCountName = @"count";
/// Like the version above, for the silent subscription alone.
static NSString *const LWBroadcastCountVersion = @"1";
/// Subscriptions created on this device. Another device with the same iCloud account can have its own.
static NSString *const LWBroadcastSubscriptionsKey = @"BroadcastSubscriptions";

@interface LWBroadcastSubscriptions ()
@property (nonatomic, strong) LWChannelManager *catalog;
@property (nonatomic, strong) LWUserManager *users;
@property (nonatomic, strong) LWPodcastFavorites *favorites;
@property (nonatomic, strong) id<LWBroadcastStoring> store;
@property (nonatomic, copy) NSString *server;
@property (nonatomic, strong) NSUserDefaults *defaults;
/// The listener allows and wants announcements of followed podcasts.
@property (nonatomic) BOOL wanted;
/// The listener allows the number on the app icon.
@property (nonatomic) BOOL counting;
/// The permission is known.
@property (nonatomic) BOOL decided;
/// The selection was read at least once. Until then an empty one means nothing.
@property (nonatomic) BOOL selected;
/// A comparison is on its way.
@property (nonatomic) BOOL comparing;
/// Something changed during the comparison.
@property (nonatomic) BOOL outdated;
/// This device registers for pushes once the comparison has tried to remove the subscriptions of an earlier selection.
@property (nonatomic) BOOL postponed;
@end

@implementation LWBroadcastSubscriptions

- (instancetype)initWithCatalog:(LWChannelManager *)catalog userManager:(LWUserManager *)users favorites:(LWPodcastFavorites *)favorites
                          store:(id<LWBroadcastStoring>)store server:(NSString *)server defaults:(NSUserDefaults *)defaults {
    self = [super init];
    if (!self) return nil;
    _catalog = catalog;
    _users = users;
    _favorites = favorites;
    _store = store;
    _server = [server copy];
    _defaults = defaults;
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserver:self selector:@selector(favoritesChanged:) name:LWPodcastFavoritesDidChangeNotification object:favorites];
    [center addObserver:self selector:@selector(regrouped:) name:LWCatalogDidRegroupNotification object:catalog];
    [center addObserver:self selector:@selector(accountChanged:) name:CKAccountChangedNotification object:nil];
    return self;
}

+ (BOOL)isCountSubscription:(NSString *)identifier {
    return [[identifier componentsSeparatedByString:@"."] containsObject:LWBroadcastCountName];
}

- (void)updateWanted:(BOOL)wanted counting:(BOOL)counting {
    self.wanted = wanted;
    self.counting = counting;
    self.decided = YES;
    [self compare];
}

/**
 Adopts the listener's selection.
 @param note Published selection, never posted before the first one was read.
 */
- (void)favoritesChanged:(NSNotification *)note {
    self.selected = self.users.currentUser != nil;
    [self compare];
}

/**
 A follow can now belong to another registration.
 @param note Published by the catalog.
 */
- (void)regrouped:(NSNotification *)note {
    [self compare];
}

/**
 Another iCloud account has none of the subscriptions.
 @param note Posted on any thread.
 */
- (void)accountChanged:(NSNotification *)note {
    dispatch_async(dispatch_get_main_queue(), ^{ [self compare]; });
}

/// Followed registrations and the ones their podcasts are reported under, in a fixed order.
- (NSArray<NSString *> *)podcastIds {
    NSMutableSet<NSString *> *identifiers = NSMutableSet.new;
    for (NSString *identifier in self.favorites.channelIDs) {
        [identifiers addObject:[self.catalog podcastWithId:identifier].leader.channelId ?: identifier];
    }
    return [identifiers.allObjects sortedArrayUsingSelector:@selector(compare:)];
}

/**
 Builds the subscription for one phase of a broadcast.
 @param state Name of the state, which also ends the keys of the texts.
 @param podcasts Podcasts to watch, not empty.
 @returns A subscription whose identifier changes with its content, because iCloud keeps the condition of a saved one.
 */
- (CKSubscription *)subscriptionForState:(NSString *)state podcasts:(NSArray<NSString *> *)podcasts {
    NSData *content = [[podcasts componentsJoinedByString:@","] dataUsingEncoding:NSUTF8StringEncoding];
    unsigned char digest[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(content.bytes, (CC_LONG)content.length, digest);
    NSMutableString *hash = NSMutableString.new;
    for (NSUInteger index = 0; index < 8; index++) [hash appendFormat:@"%02x", digest[index]];
    NSString *identifier = [@[self.server, state, LWBroadcastSubscriptionsVersion, hash] componentsJoinedByString:@"."];
    NSPredicate *predicate = [NSPredicate predicateWithFormat:@"%K == %@ AND %K == %@ AND %K IN %@",
                              LWBroadcastServerKey, self.server, LWBroadcastStateKey, state, LWBroadcastPodcastKey, podcasts];
    CKQuerySubscription *subscription = [[CKQuerySubscription alloc] initWithRecordType:LWBroadcastRecordType predicate:predicate
                                                                         subscriptionID:identifier
                                                                                options:CKQuerySubscriptionOptionsFiresOnRecordCreation];
    CKNotificationInfo *info = CKNotificationInfo.new;
    info.titleLocalizationKey = [@"channel_state_title_" stringByAppendingString:state];
    /// Anybody with an iCloud account can create a report, so none of its texts may ever appear.
    info.alertLocalizationKey = [NSString stringWithFormat:@"channel_state_message_%@_favorite", state];
    info.soundName = @"default";
    info.desiredKeys = @[LWBroadcastChannelKey, LWBroadcastPodcastKey];
    info.collapseIDKey = LWBroadcastCollapseKey;
    /// The extension checks the report and adds the name, the cover and the listener's language and sound.
    info.shouldSendMutableContent = YES;
    /// Wakes a suspended app, so that the preshow card changes when the show begins.
    info.shouldSendContentAvailable = YES;
    subscription.notificationInfo = info;
    return subscription;
}

/**
 Builds the subscription to the start and the end of every broadcast on this server.
 @returns A subscription without a text or a sound, so that iCloud sends its pushes silently and only wakes the app.
 */
- (CKSubscription *)countSubscription {
    NSString *identifier = [@[self.server, LWBroadcastCountName, LWBroadcastCountVersion] componentsJoinedByString:@"."];
    CKQuerySubscription *subscription = [[CKQuerySubscription alloc] initWithRecordType:LWBroadcastRecordType
                                                                              predicate:[NSPredicate predicateWithFormat:@"%K == %@", LWBroadcastServerKey, self.server]
                                                                         subscriptionID:identifier
                                                                                options:CKQuerySubscriptionOptionsFiresOnRecordCreation];
    CKNotificationInfo *info = CKNotificationInfo.new;
    info.shouldSendContentAvailable = YES;
    subscription.notificationInfo = info;
    return subscription;
}

/**
 Passes on whether this device needs pushes.
 @param needed Whether anything is left that a push announces or counts.
 */
- (void)decide:(BOOL)needed {
    self.postponed = NO;
    if (self.didDecide) self.didDecide(needed);
}

/// Brings iCloud in line with the selection. A failure is repeated at the next return to the foreground.
- (void)compare {
    if (!self.decided) return;
    BOOL known = !self.wanted || self.selected;
    NSArray<NSString *> *podcasts = self.wanted && known ? self.podcastIds : @[];
    if (!known) {
        /// The number on the icon needs pushes whatever the selection turns out to be.
        if (self.counting) [self decide:YES];
        return;
    }
    if (!podcasts.count && !self.counting) {
        /// Another device can depend on the subscriptions. They stay remembered, so that a later change still removes them.
        [self decide:NO];
        return;
    }
    if (self.comparing) {
        self.outdated = YES;
        return;
    }
    self.comparing = YES;
    self.outdated = NO;
    NSMutableDictionary<NSString *, CKSubscription *> *missing = NSMutableDictionary.new;
    for (NSString *state in podcasts.count ? @[@"preshow", @"live"] : @[]) {
        CKSubscription *subscription = [self subscriptionForState:state podcasts:podcasts];
        missing[subscription.subscriptionID] = subscription;
    }
    if (self.counting) {
        CKSubscription *subscription = self.countSubscription;
        missing[subscription.subscriptionID] = subscription;
    }
    NSArray<NSString *> *current = missing.allKeys;
    NSArray<NSString *> *created = [self.defaults stringArrayForKey:LWBroadcastSubscriptionsKey] ?: @[];
    if ([[NSSet setWithArray:created] isSubsetOfSet:[NSSet setWithArray:current]]) [self decide:YES];
    else self.postponed = YES;
    [self.store loadSubscriptions:^(NSSet<NSString *> *existing, NSError *error) {
        if (!existing) {
            [self finishWithError:error];
            return;
        }
        [missing removeObjectsForKeys:existing.allObjects];
        NSMutableSet<NSString *> *obsolete = [NSMutableSet setWithArray:created];
        [obsolete minusSet:[NSSet setWithArray:current]];
        [obsolete intersectSet:existing];
        if (!missing.count && !obsolete.count) {
            [self.defaults setObject:current forKey:LWBroadcastSubscriptionsKey];
            [self finishWithError:nil];
            return;
        }
        [self.store saveSubscriptions:missing.allValues deleteSubscriptions:obsolete.allObjects completion:^(NSError *saveError) {
            /// After a partial failure both the old and the new ones can exist.
            NSArray *remembered = saveError ? [created arrayByAddingObjectsFromArray:current] : current;
            [self.defaults setObject:[NSSet setWithArray:remembered].allObjects forKey:LWBroadcastSubscriptionsKey];
            [self finishWithError:saveError];
        }];
    }];
}

/**
 Ends a comparison and starts the next one if something changed meanwhile.
 @param error Reason of a failure, such as a missing iCloud account.
 */
- (void)finishWithError:(NSError *)error {
    self.comparing = NO;
    if (error) LWLogError(@"could not update the subscriptions: %@", error);
    else LWLog(@"the subscriptions are up to date");
    if (self.outdated) [self compare];
    else if (self.postponed) [self decide:YES];
}
@end
