#import "LWLocalAnnouncer.h"
#import "LWLiveAnnouncementPolicy.h"
#import "LWChannel+Convenience.h"
#import "LWChannelManager.h"
#import "LWUserManager.h"
#import "PFUser+Playable.h"

/// Podcast and state.
static NSString *const LWAnnouncementIdentifierFormat = @"live-%@-%ld";

const UNAuthorizationOptions LWNotificationOptions = UNAuthorizationOptionAlert | UNAuthorizationOptionSound | UNAuthorizationOptionBadge;

@interface LWLocalAnnouncer ()
@property (nonatomic, strong) LWChannelManager *catalog;
@property (nonatomic, strong) LWUserManager *users;
@property (nonatomic, strong) LWPodcastFavorites *favorites;
@property (nonatomic, strong) LWLiveAnnouncementPolicy *policy;
@property (nonatomic, strong) id<LWNotificationRequesting> center;
/// A successful load has told which broadcasts were already running.
@property (nonatomic) BOOL started;
/// The app is hidden, so no catalog may start the announcements. Initially false.
@property (nonatomic) BOOL suspended;
/// The system remembers the answer across launches. This only covers further favorites in this one.
@property (nonatomic) BOOL asked;
@end

@implementation LWLocalAnnouncer

- (instancetype)initWithCatalog:(LWChannelManager *)catalog userManager:(LWUserManager *)users
                      favorites:(LWPodcastFavorites *)favorites policy:(LWLiveAnnouncementPolicy *)policy
                         center:(id<LWNotificationRequesting>)center {
    self = [super init];
    if (!self) return nil;
    _catalog = catalog;
    _users = users;
    _favorites = favorites;
    _policy = policy;
    _center = center;
    __weak typeof(self) announcer = self;
    policy.registrations = ^NSArray<NSString *> *(NSString *identifier) {
        return [[announcer.catalog podcastWithId:identifier].members valueForKey:@"channelId"];
    };
    favorites.didAddFavorite = ^{ [announcer askForPermission]; };
    NSNotificationCenter *notifications = NSNotificationCenter.defaultCenter;
    [notifications addObserver:self selector:@selector(catalogLoaded:) name:LWCatalogDidFinishLoadingNotification object:catalog];
    [notifications addObserver:self selector:@selector(stateReported:) name:LWPushNotificationChannelStateUpdated object:catalog];
    [notifications addObserver:self selector:@selector(favoritesChanged:) name:LWPodcastFavoritesDidChangeNotification object:favorites];
    return self;
}

/// Called only after a tap, so the question never appears at launch or on the car's display.
- (void)askForPermission {
    if (self.asked) return;
    self.asked = YES;
    [self.center requestAuthorizationWithOptions:LWNotificationOptions
                               completionHandler:^(BOOL granted, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (self.didAnswerPermission) self.didAnswerPermission();
        });
    }];
}

- (LWAudioAnnouncement)announcementForPushedState:(NSString *)state identifier:(NSString *)identifier {
    return [self.policy announcementForState:[LWChannel channelStateForStateString:state] identifier:identifier
                                      source:LWAnnouncementSourcePush];
}

- (void)announceOwnReport:(NSString *)identifier state:(LWChannelState)state {
    LWChannel *podcast = [self.catalog podcastWithId:identifier];
    if (!podcast || ![podcast isFollowedInChannelIds:self.favorites.channelIDs]) return;
    LWAudioAnnouncement mode = [self.policy announcementForState:state identifier:identifier source:LWAnnouncementSourcePush];
    if (mode != LWAudioAnnouncementNone) [self announceIdentifier:identifier state:state mode:mode];
}

- (void)awaitCatalog {
    self.started = NO;
    self.suspended = NO;
}

- (void)suspend {
    self.started = NO;
    self.suspended = YES;
}

/**
 Hands the states nobody saw change to the policy.
 @param note Completed request, which may have failed without publishing a catalog.
 */
- (void)catalogLoaded:(NSNotification *)note {
    if (self.started || self.suspended || self.catalog.lastError || !self.catalog.liveChannels) return;
    self.started = YES;
    [self.policy forgetBroadcasts];
    for (LWChannel *podcast in self.catalog.liveChannels) {
        for (LWChannel *channel in podcast.members) [self.policy adoptState:channel.state identifier:channel.channelId];
    }
}

/**
 Follows the listener's selection. It is empty both for a listener without favorites and without a
 listener, and only the first of these is an answer.
 @param note Published selection, never posted before the first one was read.
 */
- (void)favoritesChanged:(NSNotification *)note {
    __weak typeof(self) announcer = self;
    [self.policy setFollowedIdentifiers:self.users.currentUser ? self.favorites.channelIDs : nil
                                handler:^(NSString *identifier, LWChannelState state, LWAudioAnnouncement mode) {
        [announcer announceIdentifier:identifier state:state mode:mode];
    }];
}

/**
 Passes a reported change to the policy.
 @param note Names the podcast and its new state, which the loaded podcast may not have yet.
 */
- (void)stateReported:(NSNotification *)note {
    NSString *identifier = note.userInfo[kUserInfoChannelIdKey];
    NSString *name = note.userInfo[kUserInfoChannelStateKey];
    if (!self.started || ![identifier isKindOfClass:NSString.class] || ![name isKindOfClass:NSString.class]) return;
    LWChannelState state = [LWChannel channelStateForStateString:name];
    LWAudioAnnouncement mode = [self.policy announcementForState:state identifier:identifier source:LWAnnouncementSourceLocal];
    if (mode != LWAudioAnnouncementNone) [self announceIdentifier:identifier state:state mode:mode];
}

/**
 Delivers an announcement as soon as the podcast's title is known.
 @param identifier Podcast to name. A new one is missing from the catalog until the next result.
 @param state Preshow or live.
 @param mode Decision of the policy.
 */
- (void)announceIdentifier:(NSString *)identifier state:(LWChannelState)state mode:(LWAudioAnnouncement)mode {
    [self.catalog loadChannelWithId:identifier completion:^(LWChannel *channel) {
        if (!channel) return;
        /// The text names the podcast as the catalog shows it.
        LWChannel *podcast = [self.catalog podcastWithId:identifier] ?: channel;
        if (self.deliver) {
            self.deliver(podcast, identifier, state, mode);
            return;
        }
        UNNotificationContent *content = [LWLiveAnnouncementPolicy contentForChannel:podcast state:state mode:mode];
        NSString *request = [NSString stringWithFormat:LWAnnouncementIdentifierFormat, identifier, (long)state];
        [self.center addNotificationRequest:[UNNotificationRequest requestWithIdentifier:request content:content trigger:nil]
                      withCompletionHandler:nil];
    }];
}
@end
