//
//  LWShelfCatalog.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <Network/Network.h>
#import "LWShelfCatalog.h"
#import "LWChannel+Convenience.h"
#import "LWChannel+PodcastText.h"
#import "LWChannelManager.h"
#import "LWImageCache.h"
#import "LWPlayer.h"
#import "LWShareLink.h"
#import "LWShelfDigits.h"
#import "LWUserManager.h"
#import "PFUser+Playable.h"

/// How large the covers are fetched, in points. A larger one is asked for where it is shown.
static const CGFloat kCoverEdge = 156;
/// The identifiers of the podcasts the listener keeps in the shelf.
static NSString *const kPinsKey = @"LWShelfPins";
/// How long after a failure the next try follows, in seconds.
static const NSTimeInterval kRetryInterval = 60;

/**
 Translates a state of the backend. A test is not meant for listeners, so nothing is on.

 @param state Any state of a registration.
 @return What the shelf shows.
 */
static LWShelfBroadcast LWShelfBroadcastOfState(LWChannelState state) {
    switch (state) {
        case LWChannelStatePreshow:  return LWShelfBroadcastSoon;
        case LWChannelStateLive:     return LWShelfBroadcastLive;
        case LWChannelStateBreak:    return LWShelfBroadcastBreak;
        case LWChannelStatePostShow: return LWShelfBroadcastEnding;
        default:                     return LWShelfBroadcastNone;
    }
}

/// Whether a broadcast has begun and is not over yet.
static BOOL LWShelfHasStarted(LWShelfBroadcast broadcast) {
    return broadcast != LWShelfBroadcastNone && broadcast != LWShelfBroadcastSoon;
}

@interface LWShelfCatalog ()
@property (nonatomic, copy) NSArray<LWShelfPodcast *> *podcasts;
/// Waits for the next try whilst something is missing.
@property (nonatomic, strong, nullable) NSTimer *retry;
@end

@implementation LWShelfCatalog {
    LWChannelManager *_catalog;
    LWUserManager *_users;
    LWPlayer *_player;
    NSUserDefaults *_defaults;
    LWShelfDigits *_digits;
    /// When each registration went on air, as far as this app saw it.
    NSMutableDictionary<NSString *, NSDate *> *_starts;
    NSMutableSet<NSString *> *_toggledIDs;
    nw_path_monitor_t _monitor;
    BOOL _isUpdateDue, _isDisconnected;
}

@synthesize didChange, didRefuse;

- (instancetype)initWithCatalog:(LWChannelManager *)catalog users:(LWUserManager *)users player:(LWPlayer *)player
                       defaults:(NSUserDefaults *)defaults {
    if (!(self = [super init])) return nil;

    _catalog = catalog;
    _users = users;
    _player = player;
    _defaults = defaults;
    _digits = [[LWShelfDigits alloc] initWithDefaults:defaults];
    [_digits keepPodcasts:self.pins];
    _starts = NSMutableDictionary.new;
    _toggledIDs = NSMutableSet.new;
    _podcasts = [self currentPodcasts];

    let center = NSNotificationCenter.defaultCenter;
    [center addObserver:self selector:@selector(broadcastDidChange:) name:LWPushNotificationChannelStateUpdated object:catalog];
    [center addObserver:self selector:@selector(setNeedsUpdate) name:LWCatalogDidFinishLoadingNotification object:catalog];
    [center addObserver:self selector:@selector(setNeedsUpdate) name:LWCatalogDidRegroupNotification object:catalog];
    [center addObserver:self selector:@selector(setNeedsUpdate) name:LWPlaybackDidChangeNotification object:player];
    for (NSNotificationName name in @[LWChannelSubscriptionUpdatedNotification, LWChannelFollowerCountUpdatedNotification, LWUserUpdatedNotification,
                                      LWLogInSuccessNotification, LWLogOutNotification]) {
        [center addObserver:self selector:@selector(setNeedsUpdate) name:name object:nil];
    }
    [center addObserver:self selector:@selector(subscriptionWasRefused:) name:LWChannelSubscriptionRefusedNotification object:nil];
    return self;
}

- (void)dealloc {
    [_retry invalidate];
    if (_monitor) nw_path_monitor_cancel(_monitor);
}

// MARK: - Changes

/// Several notifications follow each other for one change, so all of one pass are answered together.
- (void)setNeedsUpdate {
    if (_isUpdateDue) return;

    _isUpdateDue = YES;
    @weakify(self);
    dispatch_async(dispatch_get_main_queue(), ^{ @strongify(self); [self update]; });
}

- (void)update {
    _isUpdateDue = NO;
    self.podcasts = [self currentPodcasts];
    [self planRetry];
    if (self.didChange) self.didChange();
    [NSNotificationCenter.defaultCenter postNotificationName:LWShelfSourceDidChangeNotification object:self];
}

/// Arrives before the new list, so the catalog still answers with the state before the change.
- (void)broadcastDidChange:(NSNotification *)note {
    NSString *identifier = note.userInfo[kUserInfoChannelIdKey];
    NSString *state = note.userInfo[kUserInfoChannelStateKey];
    if (!identifier || !state) return;

    let broadcast = LWShelfBroadcastOfState([LWChannel channelStateForStateString:state]);
    if (!LWShelfHasStarted(broadcast)) {
        _starts[identifier] = nil;
        return;
    }
    let before = LWShelfBroadcastOfState([[_catalog podcastWithId:identifier] memberWithId:identifier].state);
    // Only a start that was seen has a date. A repeated report has none and changes nothing.
    if (!_starts[identifier] && !LWShelfHasStarted(before)) {
        _starts[identifier] = [LWChannel dateForFieldValue:note.userInfo[kUserInfoChangeDateKey]];
    }
}

// MARK: - What is missing

- (LWShelfSupply)supply {
    if (_isDisconnected) return LWShelfSupplyOffline;

    let error = _catalog.lastError;
    if (!error) return _catalog.liveChannels ? LWShelfSupplyReady : LWShelfSupplyLoading;

    // Parse reports every failed connection alike and keeps what really happened below it.
    NSError *cause = error.userInfo[NSUnderlyingErrorKey] ?: error;
    let isOffline = [cause.domain isEqualToString:NSURLErrorDomain] && cause.code == NSURLErrorNotConnectedToInternet;
    return isOffline ? LWShelfSupplyOffline : LWShelfSupplyUnreachable;
}

/// Whether the server cannot be asked right now.
- (BOOL)isCutOff { return self.supply == LWShelfSupplyOffline || self.supply == LWShelfSupplyUnreachable; }

- (void)reload { [_catalog refreshWithCompletion:nil]; }

- (void)planRetry {
    let isMissing = self.isCutOff;
    if (isMissing && self.retry.isValid) return;

    [self.retry invalidate];
    @weakify(self);
    self.retry = !isMissing ? nil : [NSTimer scheduledTimerWithTimeInterval:kRetryInterval repeats:YES block:^(NSTimer *timer) {
        @strongify(self);
        [self reload];
    }];
}

- (void)watchConnection {
    if (_monitor) return;

    _monitor = nw_path_monitor_create();
    nw_path_monitor_set_queue(_monitor, dispatch_get_main_queue());
    @weakify(self);
    nw_path_monitor_set_update_handler(_monitor, ^(nw_path_t path) {
        @strongify(self);
        [self connectionDidChange:nw_path_get_status(path) != nw_path_status_unsatisfied];
    });
    nw_path_monitor_start(_monitor);
}

- (void)connectionDidChange:(BOOL)isConnected {
    if (isConnected != _isDisconnected) return;

    _isDisconnected = !isConnected;
    if (isConnected) [self reload];
    [self setNeedsUpdate];
}

// MARK: - Podcasts

/// The podcasts the listener keeps in the shelf, the one pinned first in front.
- (NSArray<NSString *> *)pins { return [_defaults stringArrayForKey:kPinsKey] ?: @[]; }

- (NSArray<LWShelfPodcast *> *)currentPodcasts {
    let sections = [_catalog channelsMatchingSearchTerm:nil favoriteIDs:nil];
    let pins = [NSSet setWithArray:self.pins];
    let listener = _users.currentUser;
    let podcasts = [NSMutableArray<LWShelfPodcast *> new];
    // Whoever was live before the connection broke may not be any more. Only what is heard is certain.
    let isKnown = !self.isCutOff;
    let listeningID = self.listeningID;

    for (NSNumber *section in @[@(LWChannelSectionLive), @(LWChannelSectionOffline)]) {
        for (LWChannel *channel in sections[section]) {
            let podcast = [[LWShelfPodcast alloc] initWithIdentifier:channel.channelId name:channel.podcastTitle];
            podcast.text = channel.podcastSummary ?: @"";
            podcast.creator = channel.creator ?: @"";
            podcast.followers = channel.followerCount;
            podcast.website = channel.websiteURL;
            podcast.chat = channel.chatURL;
            podcast.twitter = channel.twitterURL;
            podcast.coverKey = [NSImage keyOfCoverOfChannel:channel drawnAt:kCoverEdge];
            podcast.subscribed = [listener isSubscribedToChannel:channel];
            podcast.pinned = [channel isFollowedInChannelIds:pins];
            podcast.lastActivity = channel.lastActivityAt;
            if (isKnown || [podcast.identifier isEqualToString:listeningID]) podcast.broadcast = LWShelfBroadcastOfState(channel.state);
            podcast.liveSince = LWShelfHasStarted(podcast.broadcast) ? _starts[channel.playbackChannel.channelId] : nil;
            [podcasts addObject:podcast];
        }
    }
    return podcasts;
}

- (NSString *)podcastOfRegistration:(NSString *)registration { return [_catalog podcastWithId:registration].channelId; }

- (void)loadCoverOfPodcast:(NSString *)identifier completion:(void (^)(id))completion {
    [self loadCoverOfPodcast:identifier drawnAt:kCoverEdge completion:completion];
}

- (void)loadCoverOfPodcast:(NSString *)identifier drawnAt:(CGFloat)edge completion:(void (^)(id))completion {
    let channel = [_catalog podcastWithId:identifier];
    if (!channel) return;

    void (^deliver)(NSImage *) = ^(NSImage *image) {
        id cover = (__bridge id)[image CGImageForProposedRect:NULL context:nil hints:nil];
        if (cover) completion(cover);
    };
    let placeholder = NSImage.new;
    [NSImage loadCoverOfChannel:channel drawnAt:edge placeholderImage:placeholder prefetchHandler:^(NSImage *known) {
        if (known != placeholder) deliver(known);
    } fetchCompletion:^(NSImage *image, BOOL isCached) { deliver(image); }];
}

- (id)knownCoverOfPodcast:(NSString *)identifier drawnAt:(CGFloat)edge {
    let channel = [_catalog podcastWithId:identifier];
    if (!channel) return nil;

    let image = [LWImageCache.sharedInstance cachedImageInMemoryForKey:[NSImage keyOfCoverOfChannel:channel drawnAt:edge]];
    return (__bridge id)[image CGImageForProposedRect:NULL context:nil hints:nil];
}

- (NSURL *)shareLinkOfPodcast:(NSString *)identifier { return [LWShareLink urlForChannel:[_catalog podcastWithId:identifier]]; }

// MARK: - Requests

- (NSSet<NSString *> *)toggledIDs { return _toggledIDs; }

- (void)toggleSubscription:(NSString *)identifier {
    let channel = [_catalog podcastWithId:identifier];
    if (!channel) return;

    [_toggledIDs addObject:identifier];
    [_users.currentUser toggleSubscriptionForChannel:channel];
}

/// The change is taken back already, so the listener's list says what was not possible.
- (void)subscriptionWasRefused:(NSNotification *)note {
    LWChannel *channel = note.object;
    if (!self.didRefuse || !channel) return;

    let format = [_users.currentUser isSubscribedToChannel:channel] ? NSLocalizedString(@"“%@” could not be unsubscribed from.", @"Notice, name of a podcast")
                                                                   : NSLocalizedString(@"“%@” could not be subscribed to.", @"Notice, name of a podcast");
    self.didRefuse([NSString stringWithFormat:format, channel.podcastTitle]);
}

- (void)togglePin:(NSString *)identifier {
    let channel = [_catalog podcastWithId:identifier];
    if (!channel) return;

    let pins = [NSMutableOrderedSet<NSString *> orderedSetWithArray:self.pins];
    if ([channel isFollowedInChannelIds:pins.set]) {
        // Any registration may have been the leading one when the podcast was pinned.
        for (LWChannel *member in channel.members) [pins removeObject:member.channelId];
    }
    else [pins addObject:channel.leader.channelId];

    [_defaults setObject:pins.array forKey:kPinsKey];
    [_digits keepPodcasts:pins.array];
    [self setNeedsUpdate];
}

// MARK: - Digits

/// The registration a podcast was pinned with, which any of its members may be.
- (NSString *)pinOfPodcast:(NSString *)identifier {
    let channel = [_catalog podcastWithId:identifier];
    for (NSString *pin in self.pins) if ([channel memberWithId:pin]) return pin;
    return nil;
}

- (NSString *)podcastAtDigit:(NSUInteger)digit {
    let pin = [_digits podcastAtDigit:digit];
    return pin ? [_catalog podcastWithId:pin].channelId : nil;
}

- (NSUInteger)digitOfPodcast:(NSString *)identifier {
    let pin = [self pinOfPodcast:identifier];
    return pin ? [_digits digitOfPodcast:pin] : 0;
}

- (void)giveDigit:(NSUInteger)digit toPodcast:(NSString *)identifier {
    let pin = [self pinOfPodcast:identifier];
    if (!pin) return;

    [_digits giveDigit:digit toPodcast:pin];
    [self setNeedsUpdate];
}

// MARK: - Playback

- (NSString *)listeningID {
    if (_player.status != LWPlayerStatusPlaying && _player.status != LWPlayerStatusWaiting) return nil;

    let connected = _player.currentChannel.channelId;
    return [_catalog podcastWithId:connected].channelId ?: connected;
}

- (void)toggleListening:(NSString *)identifier {
    let channel = [_catalog podcastWithId:identifier];
    if (channel) [_player setupPlayerWithChannel:channel];
}

- (id)watchLevels:(void (^)(NSArray<NSNumber *> *))handler { return [_player addSpectrumWatcher:handler]; }

- (void)stopWatchingLevels:(id)token { [_player removeSpectrumWatcher:token]; }

@end
