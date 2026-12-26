//
//  LWShelfCatalog.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <Network/Network.h>
#import "LWShelfCatalog.h"
#import "LWChannel+Convenience.h"
#import "LWChannel+PodcastText.h"
#import "LWChannelManager.h"
#import "LWCoverPalette.h"
#import "LWImageCache.h"
#import "LWLiveMatcher.h"
#import "LWPlayer.h"
#import "LWPodcastID.h"
#import "LWPodcastLibrary.h"
#import "LWShareLink.h"
#import "LWShelfDigits.h"
#import "LWUserManager.h"
#import "PFUser+Playable.h"

/// How large the covers are fetched, in points. A larger one is asked for where it is shown.
static const CGFloat kCoverEdge = 156;
/// The identifiers of the podcasts the listener keeps in the shelf.
static NSString *const kPinsKey = @"LWShelfPins";
/// How many new and how many started episodes are shown at most.
static const NSUInteger kMostNew = 30, kMostStarted = 3;
/// For how long a feed may fail before anybody is told, in seconds.
static const NSTimeInterval kStaleAge = 86400;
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
    LWPodcastLibrary *_library;
    LWCoverPalette *_palette;
    LWLiveMatcher *_matcher;
    /// The live podcast of each one with a feed, as far as there is one.
    NSDictionary<NSString *, NSString *> *_liveIDs;
    /// Podcasts with a feed that were left since the start. They stay in sight, so nobody loses one by mistake.
    NSMutableDictionary<NSString *, LWLibraryPodcast *> *_left;
    /// Those that are followed again whilst their feed is still being read.
    NSMutableSet<NSString *> *_joining;
    NSMutableDictionary<NSString *, NSString *> *_bookIDs;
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
                        library:(LWPodcastLibrary *)library palette:(LWCoverPalette *)palette defaults:(NSUserDefaults *)defaults {
    if (!(self = [super init])) return nil;

    _catalog = catalog;
    _users = users;
    _player = player;
    _library = library;
    _palette = palette;
    _matcher = LWLiveMatcher.new;
    _liveIDs = @{};
    _left = NSMutableDictionary.new;
    _joining = NSMutableSet.new;
    _bookIDs = NSMutableDictionary.new;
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
    [center addObserver:self selector:@selector(setNeedsUpdate) name:LWPodcastLibraryDidChangeNotification object:library];
    [center addObserver:self selector:@selector(listeningWasNoted:) name:LWPodcastLibraryDidNoteListeningNotification object:library];
    for (NSNotificationName name in @[LWChannelSubscriptionUpdatedNotification, LWChannelFollowerCountUpdatedNotification, LWUserUpdatedNotification, LWPushNotificationChannelListenerCountUpdated,
                                      LWLogInSuccessNotification, LWLogOutNotification]) {
        [center addObserver:self selector:@selector(setNeedsUpdate) name:name object:nil];
    }
    [center addObserver:self selector:@selector(reload) name:LWUserSessionRecoveredNotification object:nil];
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

- (void)listeningWasNoted:(NSNotification *)note {
    [NSNotificationCenter.defaultCenter postNotificationName:LWShelfSourceDidNoteListeningNotification object:self
                                                    userInfo:@{LWShelfSourceEpisodeKey: note.userInfo[LWPodcastLibraryEpisodeKey]}];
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
    let channels = [NSMutableArray<LWChannel *> new];
    for (NSNumber *section in @[@(LWChannelSectionLive), @(LWChannelSectionOffline)]) [channels addObjectsFromArray:sections[section] ?: @[]];
    let followed = self.podcastsWithFeed;
    _liveIDs = [_matcher matchesOf:followed among:channels];
    let feeds = [NSMutableDictionary<NSString *, LWLibraryPodcast *> new];
    for (LWLibraryPodcast *podcast in followed) {
        let live = _liveIDs[podcast.identifier];
        if (!live || ![self isFollowed:podcast]) continue;
        // Of several feeds of one podcast the one that gave the book its ID counts, or always the same other one.
        let known = [self knownBookOfChannel:[_catalog podcastWithId:live]];
        let isFirst = !feeds[live] || [podcast.identifier compare:feeds[live].identifier] == NSOrderedAscending;
        if ([podcast.identifier isEqualToString:known] || (isFirst && ![feeds[live].identifier isEqualToString:known])) feeds[live] = podcast;
    }

    let pins = [NSMutableSet<NSString *> new];
    for (NSString *pin in self.pins) [pins addObject:[self podcastOfRegistration:pin] ?: pin];
    let listener = _users.currentUser;
    let podcasts = [NSMutableArray<LWShelfPodcast *> new];
    // Whoever was live before the connection broke may not be any more. Only what is heard is certain.
    let isKnown = !self.isCutOff;
    let listeningID = self.listeningID;
    let registrations = [NSMutableDictionary<NSString *, NSURL *> new];

    for (LWChannel *channel in channels) {
        let feed = feeds[channel.channelId];
        let isFollowed = [listener isSubscribedToChannel:channel];
        let podcast = [[LWShelfPodcast alloc] initWithIdentifier:channel.channelId name:channel.podcastTitle];
        let known = [self knownBookOfChannel:channel];
        podcast.bookID = known ?: feed.identifier ?: [self bookOfUnreadChannel:channel];
        [_palette useBook:podcast.bookID forPodcast:podcast.identifier];
        podcast.text = channel.podcastSummary ?: @"";
        podcast.creator = channel.creator ?: @"";
        podcast.followers = channel.followerCount;
        podcast.website = channel.websiteURL;
        podcast.chat = channel.chatURL;
        podcast.twitter = channel.twitterURL;
        podcast.coverKey = [NSImage keyOfCoverOfChannel:channel drawnAt:kCoverEdge];
        podcast.subscribed = isFollowed || feed;
        podcast.pinned = [pins containsObject:channel.channelId];
        podcast.lastActivity = channel.lastActivityAt;
        if (isKnown || [podcast.identifier isEqualToString:listeningID]) podcast.broadcast = LWShelfBroadcastOfState(channel.state);
        if (podcast.broadcast != LWShelfBroadcastNone) podcast.listeners = channel.listenerCount;
        podcast.liveSince = LWShelfHasStarted(podcast.broadcast) ? _starts[channel.playbackChannel.channelId] : nil;
        [self addEpisodesOf:[_library podcastWithID:podcast.bookID] to:podcast];
        [podcasts addObject:podcast];
        // The library remembers which feed belongs to the book, so the book stays the same once nobody follows it.
        if (isFollowed || feed) registrations[channel.channelId] = feed && (!known || [known isEqualToString:feed.identifier]) ? feed.feed : channel.feedURL;
    }
    for (LWLibraryPodcast *feed in followed) {
        if (_liveIDs[feed.identifier]) continue;

        let podcast = [[LWShelfPodcast alloc] initWithIdentifier:feed.identifier name:feed.name];
        podcast.text = feed.text;
        podcast.creator = feed.creator;
        podcast.language = feed.language;
        podcast.website = feed.website;
        podcast.coverKey = feed.cover ? [LWImageCache.sharedInstance keyOfFeedCover:feed.cover drawnAt:kCoverEdge] : nil;
        podcast.subscribed = [self isFollowed:feed];
        podcast.pinned = [pins containsObject:feed.identifier];
        podcast.lastActivity = feed.latest;
        [self addEpisodesOf:feed to:podcast];
        [podcasts addObject:podcast];
    }
    // Before the first answer nobody knows which registrations there are.
    if (_catalog.liveChannels) [_library followRegistrations:registrations];
    return podcasts;
}

/// Tells a podcast what is known about its episodes, which is nothing for one without a feed.
- (void)addEpisodesOf:(LWLibraryPodcast *)feed to:(LWShelfPodcast *)podcast {
    if (!feed) return;
    podcast.hasEpisodes = YES;
    podcast.newEpisodes = feed.unheard;
    podcast.latestTitle = feed.latestUnheard;
    podcast.latestEpisode = feed.latest;
    if (feed.failures && -feed.updated.timeIntervalSinceNow > kStaleAge) podcast.staleSince = feed.updated;
}

/// The permanent ID of a live podcast whose feed was read on this device, followed or not. It never changes any more.
- (NSString *)knownBookOfChannel:(LWChannel *)channel { return [_library identifierOfRegistration:channel.channelId feed:channel.feedURL]; }

/// The permanent ID of any other live podcast, from its feed where the catalog names one.
- (NSString *)bookOfUnreadChannel:(LWChannel *)channel {
    let feed = channel.feedURL.absoluteString;
    if (!feed) return channel.channelId;
    if (!_bookIDs[feed]) _bookIDs[feed] = LWPodcastID(nil, feed) ?: channel.channelId;
    return _bookIDs[feed];
}

/// The podcasts the listener follows by their feeds, or did a moment ago.
- (NSArray<LWLibraryPodcast *> *)podcastsWithFeed {
    let podcasts = [NSMutableArray<LWLibraryPodcast *> new];
    for (LWLibraryPodcast *podcast in _library.podcasts) if (podcast.isSubscribed) [podcasts addObject:podcast];
    for (LWLibraryPodcast *podcast in _left.allValues) if (![_library podcastWithID:podcast.identifier].isSubscribed) [podcasts addObject:podcast];
    return podcasts;
}

/// A podcast the listener follows by its feed, or did a moment ago, by any of its IDs.
- (LWLibraryPodcast *)podcastWithFeed:(NSString *)identifier {
    let podcast = [_library podcastWithID:identifier];
    return podcast.isSubscribed ? podcast : _left[identifier] ?: _left[podcast.identifier ?: @""];
}

- (BOOL)isFollowed:(LWLibraryPodcast *)podcast {
    return [_joining containsObject:podcast.identifier] || [_library podcastWithID:podcast.identifier].isSubscribed;
}

- (NSString *)podcastOfRegistration:(NSString *)registration {
    let channel = [_catalog podcastWithId:registration];
    if (channel) return channel.channelId;

    let podcast = [self podcastWithFeed:registration];
    if (!podcast) return nil;
    let live = _liveIDs[podcast.identifier];
    return [_catalog podcastWithId:live].channelId ?: podcast.identifier;
}

- (void)loadCoverOfPodcast:(NSString *)identifier completion:(void (^)(id))completion {
    [self loadCoverOfPodcast:identifier drawnAt:kCoverEdge completion:completion];
}

- (void)loadCoverOfPodcast:(NSString *)identifier drawnAt:(CGFloat)edge completion:(void (^)(id))completion {
    void (^deliver)(NSImage *) = ^(NSImage *image) {
        id cover = (__bridge id)[image CGImageForProposedRect:NULL context:nil hints:nil];
        if (cover) completion(cover);
    };
    let channel = [_catalog podcastWithId:identifier];
    if (!channel) {
        let address = [self podcastWithFeed:identifier].cover;
        if (address) [LWImageCache.sharedInstance loadFeedCover:address drawnAt:edge completion:deliver];
        return;
    }

    let placeholder = NSImage.new;
    [NSImage loadCoverOfChannel:channel drawnAt:edge placeholderImage:placeholder prefetchHandler:^(NSImage *known) {
        if (known != placeholder) deliver(known);
    } fetchCompletion:^(NSImage *image, BOOL isCached) { deliver(image); }];
}

- (id)knownCoverOfPodcast:(NSString *)identifier drawnAt:(CGFloat)edge {
    let channel = [_catalog podcastWithId:identifier];
    let address = channel ? nil : [self podcastWithFeed:identifier].cover;
    if (!channel && !address) return nil;

    let cache = LWImageCache.sharedInstance;
    let image = [cache cachedImageInMemoryForKey:channel ? [NSImage keyOfCoverOfChannel:channel drawnAt:edge] : [cache keyOfFeedCover:address drawnAt:edge]];
    return (__bridge id)[image CGImageForProposedRect:NULL context:nil hints:nil];
}

/// Playable's own links name a registration, so any other podcast is shared with its page.
- (NSURL *)shareLinkOfPodcast:(NSString *)identifier {
    let channel = [_catalog podcastWithId:identifier];
    return channel ? [LWShareLink urlForChannel:channel] : [self podcastWithFeed:identifier].website;
}

// MARK: - Requests

- (NSSet<NSString *> *)toggledIDs { return _toggledIDs; }

- (void)toggleSubscription:(NSString *)identifier {
    let channel = [_catalog podcastWithId:identifier];
    LWLibraryPodcast *feed = nil;
    let followed = [NSMutableArray<LWLibraryPodcast *> new];
    for (LWLibraryPodcast *podcast in self.podcastsWithFeed) {
        if (![[self podcastOfRegistration:podcast.identifier] isEqualToString:identifier]) continue;
        if (!feed || [self isFollowed:podcast]) feed = podcast;
        if ([self isFollowed:podcast]) [followed addObject:podcast];
    }
    if (!channel && !feed) return;

    [_toggledIDs addObject:identifier];
    if (followed.count) {
        // Several feeds can stand behind one book.
        for (LWLibraryPodcast *podcast in followed) [self leavePodcast:podcast];
        if ([_users.currentUser isSubscribedToChannel:channel]) [_users.currentUser toggleSubscriptionForChannel:channel];
    }
    // The account knows live podcasts on every device, so they are followed there.
    else if (channel) [_users.currentUser toggleSubscriptionForChannel:channel];
    else [self joinPodcast:feed];
}

/// Nothing but this subscription knows the podcast, so it does not stay in the shelf by a pin either.
- (void)leavePodcast:(LWLibraryPodcast *)podcast {
    let identifier = podcast.identifier;
    _left[identifier] = podcast;
    [_joining removeObject:identifier];
    if (!_liveIDs[identifier]) [self removePinsOf:identifier];
    [_library unsubscribe:identifier];
    [self setNeedsUpdate];
}

- (void)joinPodcast:(LWLibraryPodcast *)podcast {
    let identifier = podcast.identifier;
    [_joining addObject:identifier];
    [self setNeedsUpdate];
    @weakify(self);
    [_library subscribeToFeeds:@[[[LWFeedReference alloc] initWithAddress:podcast.feed name:podcast.name]] progress:nil completion:^(LWSubscribeResult *result) {
        @strongify(self);
        if (!self) return;
        // Whoever left again in the meantime meant the last word.
        let isWanted = [self->_joining containsObject:identifier];
        [self->_joining removeObject:identifier];
        if (!isWanted) [self->_library unsubscribe:identifier];
        else if (result.refused.count) [self tellRefusalOf:podcast.name isLeaving:NO];
        [self setNeedsUpdate];
    }];
}

/// The change is taken back already, so the listener's list says what was not possible.
- (void)subscriptionWasRefused:(NSNotification *)note {
    LWChannel *channel = note.object;
    if (channel) [self tellRefusalOf:channel.podcastTitle isLeaving:[_users.currentUser isSubscribedToChannel:channel]];
}

- (void)tellRefusalOf:(NSString *)name isLeaving:(BOOL)isLeaving {
    if (!self.didRefuse) return;

    let format = isLeaving ? NSLocalizedString(@"“%@” could not be unsubscribed from.", @"Notice, name of a podcast")
                                                                   : NSLocalizedString(@"“%@” could not be subscribed to.", @"Notice, name of a podcast");
    self.didRefuse([NSString stringWithFormat:format, name]);
}

- (void)togglePin:(NSString *)identifier {
    let channel = [_catalog podcastWithId:identifier];
    let pin = channel ? channel.leader.channelId : [self podcastWithFeed:identifier].identifier;
    if (!pin) return;

    if ([self pinOfPodcast:identifier]) [self removePinsOf:identifier];
    else [self keepPins:[self.pins arrayByAddingObject:pin]];
}

/// Any registration may have been the leading one when the podcast was pinned, or there was none yet.
- (void)removePinsOf:(NSString *)identifier {
    let rest = [NSMutableArray<NSString *> new];
    for (NSString *pin in self.pins) if (![[self podcastOfRegistration:pin] isEqualToString:identifier]) [rest addObject:pin];
    if (rest.count < self.pins.count) [self keepPins:rest];
}

- (void)keepPins:(NSArray<NSString *> *)pins {
    [_defaults setObject:pins forKey:kPinsKey];
    [_digits keepPodcasts:pins];
    [self setNeedsUpdate];
}

// MARK: - Digits

/// The ID a podcast was pinned with. Any of its registrations may be meant, or its feed.
- (NSString *)pinOfPodcast:(NSString *)identifier {
    for (NSString *pin in self.pins) if ([[self podcastOfRegistration:pin] isEqualToString:identifier]) return pin;
    return nil;
}

- (NSString *)podcastAtDigit:(NSUInteger)digit {
    let pin = [_digits podcastAtDigit:digit];
    return pin ? [self podcastOfRegistration:pin] : nil;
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

// MARK: - Episodes

- (void)loadEpisodesOfPodcast:(NSString *)identifier completion:(void (^)(NSArray<LWEpisode *> *))completion {
    var feed = identifier;
    for (LWShelfPodcast *podcast in self.podcasts) if ([podcast.identifier isEqualToString:identifier]) feed = podcast.bookID;
    [_library loadEpisodesOfPodcast:feed completion:completion];
}

- (void)loadNewEpisodes:(void (^)(NSArray<LWEpisode *> *))completion {
    [_library loadEpisodesSince:[NSDate dateWithTimeIntervalSinceNow:-LWNewEpisodeAge] limit:kMostNew completion:completion];
}

- (void)loadStartedEpisodes:(void (^)(NSArray<LWEpisode *> *))completion { [_library loadStartedEpisodesWithLimit:kMostStarted completion:completion]; }

- (void)loadEpisode:(int64_t)number completion:(void (^)(LWEpisode *))completion { [_library loadEpisode:number completion:completion]; }

- (void)loadChaptersOfEpisode:(int64_t)number completion:(void (^)(NSArray<LWEpisodeChapter *> *))completion {
    [_library loadChaptersOfEpisode:number completion:completion];
}

- (int64_t)listeningEpisode { return self.isListening ? _player.currentEpisode.number : 0; }

- (void)toggleEpisode:(LWEpisode *)episode {
    if (self.listeningEpisode == episode.number) [_player pause];
    else [_player playEpisode:episode];
}

- (void)playEpisode:(LWEpisode *)episode from:(NSTimeInterval)position {
    [_player playEpisode:episode];
    [_player jumpTo:position];
}

// MARK: - Playback

- (BOOL)isListening { return _player.status == LWPlayerStatusPlaying || _player.status == LWPlayerStatusWaiting; }

- (NSString *)listeningID {
    if (!self.isListening) return nil;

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
