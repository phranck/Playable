//
//  Created by Frank Gregor on 21/04/2017.
//  Copyright © 2017 LAYERED. All rights reserved.
//

#import "LWChannelManager.h"
#import "LWChannel.h"
#import "LWChannel+Convenience.h"
#import "LWLiveQueryClient.h"
#import "LWPodcastCard.h"
#import "LWPodcastGrouping.h"
#import "LWUserManager.h"
#import "PFUser+Playable.h"
#import "EXTScope.h"
#import "Macros.h"



NSString *const LWDidChangeChannelFilterCriteriaNotification = @"LWDidChangeChannelFilterCriteriaNotification";
NSString *const LWDidChangeChannelSearchTermNotification     = @"LWDidChangeChannelSearchTermNotification";

static const NSStringCompareOptions kSearchCompareOptions = (NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch);

/// The Mac app can run for weeks. Corrections older than a day are fetched again with the next catalog.
static const NSTimeInterval kCorrectionsLifetime = 24 * 60 * 60;


#if TARGET_OS_IOS
/// Only this manager publishes interim states. A successful `adoptObject:` clears them.
@interface LWChannel (LiveQueryState)
- (void)setAnnouncedState:(nullable NSNumber *)state;
@end
#endif

@interface LWChannelManager ()
@property (nonatomic, assign, getter=isFetching) BOOL fetching;
/// Only this listener's rejected token can trigger recovery for the pending request.
@property (nullable, nonatomic, strong) PFUser *fetchListener;
#if TARGET_OS_IOS
/// The latest listener has requested a refresh while a different listener's request is in flight.
@property (nonatomic) BOOL needsListenerRefresh;
/// A disconnected scene still needs the in-flight response merged, but cannot start a catch-up.
@property (nonatomic) BOOL listeningStopped;
/// An earlier failure is visible only to the listener who requested that catalog.
@property (nullable, nonatomic, weak) PFUser *failedListener;
#endif
@property (nonatomic, strong) NSMutableArray<LWCatalogResultHandler> *pendingFetchCompletions;
@property (nullable, nonatomic, strong) NSError *lastError;
@property (nonatomic) BOOL subscribed;
@property (nonatomic) BOOL catchingUp;
@property (nonatomic) BOOL needsCatchUp;
/// The event that started the fetch helps detect reversals but cannot supersede the response.
@property (nullable, nonatomic, copy) NSDictionary<NSString *, id> *triggeringUpdate;
/// Partial LiveQuery updates received during this request. Each field keeps its latest value.
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSMutableDictionary<NSString *, id> *> *pendingUpdates;

@property (nullable, nonatomic, strong) NSArray<LWChannel *> *liveChannels;
@property (nullable, nonatomic, strong) NSArray<LWChannel *> *offlineChannels;

/// Untrusted config value. While it is `nil`, the built-in corrections apply.
@property (nullable, nonatomic, strong) id corrections;
/// Last successful config fetch in this launch.
@property (nullable, nonatomic, strong) NSDate *correctionsDate;
/// Only one config request runs at a time.
@property (nonatomic) BOOL fetchingCorrections;
/// Normalized fields by registration. An unchanged registration is never normalized again.
@property (nonatomic, copy) NSDictionary<NSString *, LWPodcastIdentity *> *identities;
/// Every registration of a podcast with several, by each of their identifiers. `nil` requires a new grouping.
@property (nullable, nonatomic, copy) NSDictionary<NSString *, NSArray<NSString *> *> *groups;
/// A removed registration that a list was showing, with a remaining one of the same podcast.
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSString *> *heirs;
@end

@implementation LWChannelManager

LW_SINGLETON(sharedManager)

- (instancetype)initSingleton {
    self = [super init];
    if (!self) return nil;

    _pendingFetchCompletions = NSMutableArray.new;
    _pendingUpdates = NSMutableDictionary.new;
    _heirs = NSMutableDictionary.new;

    return self;
}

// MARK: - Live Updates

- (LWLiveQueryClient *)liveClient {
    return LWLiveQueryClient.sharedClient;
}

- (void)startListening {
#if TARGET_OS_IOS
    self.listeningStopped = NO;
#endif
    if (!self.subscribed) {
        self.subscribed = YES;
        [self subscribeToChannels];
    }
    [self.liveClient connect];
}

- (void)subscribeToChannels {
    @weakify(self);
    [self.liveClient subscribeToClassName:kLWChannelClassName
                                   where:@{ LWChannelFieldIsEnabled: @YES }
                              subscribed:^{
        @strongify(self);
        [self catchUp];
    }
                                 handler:^(LWLiveQueryEvent event, NSDictionary<NSString *, id> *object) {
        @strongify(self);
        [self handleLiveQueryEvent:event forChannelObject:object];
    }];
}

// LiveQuery reports what changes from the moment the subscription stands and nothing from before it, so
// whatever happened while there was none, before the app started listening or while the connection was
// down, is fetched here once it stands again.
- (void)catchUp {
    // A request sent before the subscription stood can miss the last change during the gap.
    if (self.isFetching) {
        self.needsCatchUp = YES;
        return;
    }
    self.catchingUp = YES;
    [self refreshWithCompletion:nil];
}

/**
 Takes a fetched list the way the LiveQuery events it stands in for would have been taken.

 Each podcast in it goes to -applyEvent:object:fromFetch: as an update, which reports a changed
 state, listener count or follower count exactly as a live event does and leaves alone what has not
 changed. A loaded podcast missing from the list has been switched off or removed, which a live event
 reports as leaving.

 Nothing is reported while nothing is loaded, because then every podcast would count as new.

 @param objects The channels as the query of -newChannelQuery returns them.
 */
- (void)catchUpWithFetchedObjects:(NSArray<PFObject *> *)objects {
    let loadedChannels = self.loadedChannels;
    if (!self.liveChannels) {
        return;
    }

    NSMutableSet<NSString *> *fetchedChannelIds = NSMutableSet.new;
    for (PFObject *theObject in objects) {
        [fetchedChannelIds addObject:theObject.objectId];
        [self applyEvent:LWLiveQueryEventUpdate object:[self liveQueryObjectForObject:theObject] fromFetch:YES];
    }

    for (LWChannel *theChannel in loadedChannels) {
        if (![fetchedChannelIds containsObject:theChannel.channelId]) {
            [self applyEvent:LWLiveQueryEventLeave object:@{ kLWChannelObjectIdKey: theChannel.channelId } fromFetch:YES];
        }
    }
}

// The shape a LiveQuery event carries an object in: its fields, with its identifier among them.
- (NSDictionary<NSString *, id> *)liveQueryObjectForObject:(PFObject *)object {
    NSMutableDictionary<NSString *, id> *fields = NSMutableDictionary.new;
    for (NSString *key in object.allKeys) {
        fields[key] = object[key];
    }
    fields[kLWChannelObjectIdKey] = object.objectId;

    return fields;
}

- (void)stopListening {
#if TARGET_OS_IOS
    self.needsListenerRefresh = NO;
    self.listeningStopped = YES;
#endif
    self.needsCatchUp = NO;
#if !TARGET_OS_IOS
    // An outstanding response must not schedule another request after the scene disconnects.
    for (NSMutableDictionary *updates in self.pendingUpdates.allValues) {
        [updates removeObjectForKey:LWChannelFieldState];
    }
#endif
    [self.liveClient disconnect];
}

// The two notifications below cost very different amounts: a state change reshuffles the sections and
// refetches the list, whilst a listener count only rewrites a label. Telling them apart here keeps a
// channel that merely gained a listener from moving the whole grid about.
- (void)handleLiveQueryEvent:(LWLiveQueryEvent)event forChannelObject:(NSDictionary<NSString *, id> *)object {
    [self applyEvent:event object:object fromFetch:NO];
}

- (void)applyEvent:(LWLiveQueryEvent)event object:(NSDictionary<NSString *, id> *)object fromFetch:(BOOL)fromFetch {
    NSString *channelId = object[kLWChannelObjectIdKey];
    if (![channelId isKindOfClass:NSString.class]) {
        return;
    }

    let knownChannel = [self loadedChannelWithId:channelId];
    NSString *state = object[LWChannelFieldState];
    // Compare reversals with the last announced state, including the event that started this request.
    NSString *pendingState = self.pendingUpdates[channelId][LWChannelFieldState];
    if (!pendingState && [channelId isEqual:self.triggeringUpdate[kLWChannelObjectIdKey]]) {
        pendingState = self.triggeringUpdate[LWChannelFieldState];
    }
    let previousState = pendingState ? [LWChannel channelStateForStateString:pendingState] : knownChannel.state;
    let newState = [state isKindOfClass:NSString.class] ? [LWChannel channelStateForStateString:state] : previousState;

    // During a connection gap the server may have changed state and returned to the local value.
    // Keep every explicit state received during the fetch until the snapshot can be compared.
#if TARGET_OS_IOS
    /// Any event that can change a published state must also protect its fields from an older response.
    BOOL hasExplicitState = knownChannel && [state isKindOfClass:NSString.class] && newState != LWChannelStateUndefined;
    if (!fromFetch && self.isFetching && (event == LWLiveQueryEventUpdate || hasExplicitState)) {
#else
    if (!fromFetch && self.isFetching && event == LWLiveQueryEventUpdate) {
#endif
        for (NSString *field in @[ LWChannelFieldState, LWChannelFieldListenerCount, LWChannelFieldFollowerCount ]) {
            Class expectedType = [field isEqualToString:LWChannelFieldState] ? NSString.class : NSNumber.class;
            if (![object[field] isKindOfClass:expectedType]) continue;
            if (!self.pendingUpdates[channelId]) self.pendingUpdates[channelId] = NSMutableDictionary.new;
            self.pendingUpdates[channelId][field] = object[field];
        }
    }

    // A state change needs a full Parse object, including its files. Mac observers join this request.
    if (event != LWLiveQueryEventUpdate || !knownChannel || previousState != newState) {
        BOOL ended = LWChannelStateIsOnAir(previousState) && newState != LWChannelStateUndefined && !LWChannelStateIsOnAir(newState);
        if (!fromFetch) {
            if (ended) [knownChannel broadcastEndedAt:[LWChannel dateForFieldValue:object[LWChannelFieldUpdatedAt]]];
#if TARGET_OS_IOS
            if (hasExplicitState) {
                /// Observers read the channel and both sections synchronously on the state notification.
                LWChannel *podcast = [self podcastWithId:channelId];
                BOOL wasLive = podcast.isLive;
                NSInteger previousFollowers = podcast.followerCount;
                [knownChannel setAnnouncedState:@(newState)];
                NSNumber *listeners = object[LWChannelFieldListenerCount];
                NSNumber *followers = object[LWChannelFieldFollowerCount];
                if ([listeners isKindOfClass:NSNumber.class]) knownChannel.listenerCount = listeners.integerValue;
                if ([followers isKindOfClass:NSNumber.class]) knownChannel.followerCount = followers.integerValue;
                [self refreshPodcast:podcast];
                if (podcast.isLive != wasLive || podcast.followerCount != previousFollowers) {
                    /// Reuse the published identities so no channel adopts a different Parse object.
                    [self publishChannels:[self sortedChannels:self.loadedChannels]];
                }
            }
#endif
            if (self.isFetching) {
                // A reported transition still needs reconciliation if the request fails or omits it.
                self.needsCatchUp = YES;
            } else if (event == LWLiveQueryEventUpdate && [state isKindOfClass:NSString.class]) {
                self.triggeringUpdate = object;
            }
            [self refreshWithCompletion:nil];
        }
        // Only a change seen as it happened carries the server's time. Every running app receives the same one.
        BOOL sawChange = !fromFetch && knownChannel && previousState != newState;
        [self postChannelStateUpdatedForChannelId:channelId stateString:object[LWChannelFieldState]
                                       changeDate:(sawChange ? object[LWChannelFieldUpdatedAt] : nil) ended:sawChange && ended];
        return;
    }

    // Into the channel first, in both cases. Whoever hears the notification and asks the channel rather
    // than reading the number out of it would otherwise be told the figure it was fetched with.
    NSNumber *listeners = object[LWChannelFieldListenerCount];
    let newListenerCount = [listeners isKindOfClass:NSNumber.class] ? [listeners integerValue] : knownChannel.listenerCount;
    if (knownChannel.listenerCount != newListenerCount) {
        knownChannel.listenerCount = newListenerCount;

        [NSNotificationCenter.defaultCenter postNotificationName:LWPushNotificationChannelListenerCountUpdated
                                                          object:nil
                                                        userInfo:@{
            kUserInfoChannelIdKey: channelId,
            kUserInfoListenerCountKey: @(newListenerCount)
        }];
    }

    // Both lists are ordered by this, so a change to it can move a podcast past its neighbour. The order
    // is therefore kept here as well rather than waiting for the list to be fetched again.
    NSNumber *followers = object[LWChannelFieldFollowerCount];
    let newFollowerCount = [followers isKindOfClass:NSNumber.class] ? [followers integerValue] : knownChannel.followerCount;
    if (knownChannel.followerCount != newFollowerCount) {
        knownChannel.followerCount = newFollowerCount;
        [self refreshPodcast:[self podcastWithId:channelId]];

        self.liveChannels = [self sortedChannels:self.liveChannels];
        self.offlineChannels = [self sortedChannels:self.offlineChannels];

        [NSNotificationCenter.defaultCenter postNotificationName:LWChannelFollowerCountUpdatedNotification
                                                          object:nil
                                                        userInfo:@{
            kUserInfoChannelIdKey: channelId,
            kUserInfoFollowerCountKey: @(newFollowerCount)
        }];
    }
}

// The order the grid shows: most followed first, and by name where two are followed by the same number.
// The query asks the server for exactly this, and this is what keeps it whilst the app is running.
- (NSArray<LWChannel *> *)sortedChannels:(NSArray<LWChannel *> *)channels {
    return [channels sortedArrayUsingComparator:^NSComparisonResult(LWChannel *one, LWChannel *other) {
        if (one.followerCount != other.followerCount) {
            return (one.followerCount > other.followerCount ? NSOrderedAscending : NSOrderedDescending);
        }

        return [one.name ?: @"" localizedCaseInsensitiveCompare:other.name ?: @""];
    }];
}

/**
 Reports a changed registration. The Mac reads the state from the same key as a silent push until the full object
 arrives. On iPhone the sending manager identifies the catalog whose sections changed.
 @param channelId Registration that changed.
 @param stateString Name of its new state, or `nil` when the event has none.
 @param changeDate Time of an observed change, otherwise `nil`.
 @param ended The app saw the registration's broadcast end.
 */
- (void)postChannelStateUpdatedForChannelId:(NSString *)channelId stateString:(NSString *)stateString changeDate:(NSString *)changeDate
                                      ended:(BOOL)ended {
    var userInfo = [NSMutableDictionary dictionaryWithObject:channelId forKey:kUserInfoChannelIdKey];

    if ([stateString isKindOfClass:NSString.class]) {
        userInfo[kUserInfoChannelStateKey] = stateString;
    }
    if ([changeDate isKindOfClass:NSString.class]) {
        userInfo[kUserInfoChangeDateKey] = changeDate;
    }
    if (ended) userInfo[kUserInfoBroadcastEndedKey] = @YES;

#if TARGET_OS_IOS
    [NSNotificationCenter.defaultCenter postNotificationName:LWPushNotificationChannelStateUpdated object:self userInfo:userInfo];
#else
    [NSNotificationCenter.defaultCenter postNotificationName:LWPushNotificationChannelStateUpdated
                                                      object:nil
                                                    userInfo:userInfo];
#endif
}

// -channelWithId: answers from the filtered list, which leaves out whatever the toolbar segment or the
// search field is currently hiding. A live update is about the channel itself and has to find it
// whether or not it happens to be on screen.
- (LWChannel *)loadedChannelWithId:(NSString *)channelId {
    return [[self loadedPodcastWithId:channelId] memberWithId:channelId];
}

- (LWChannel *)podcastWithId:(NSString *)channelId {
    let podcast = [self loadedPodcastWithId:channelId];
    if (podcast || !channelId) return podcast;
    NSString *heir = self.heirs[channelId];
    return heir ? [self loadedPodcastWithId:heir] : nil;
}

/**
 Searches both sections without the filters.
 @param channelId Identifier of any registration, or `nil`.
 @returns The podcast that still has this registration.
 */
- (LWChannel *)loadedPodcastWithId:(NSString *)channelId {
    for (LWChannel *podcast in self.liveChannels) {
        if ([podcast memberWithId:channelId]) return podcast;
    }
    for (LWChannel *podcast in self.offlineChannels) {
        if ([podcast memberWithId:channelId]) return podcast;
    }
    return nil;
}

/// Every loaded registration, in the order of the podcasts.
- (NSArray<LWChannel *> *)loadedChannels {
    NSMutableArray<LWChannel *> *channels = NSMutableArray.new;
    for (NSArray<LWChannel *> *section in @[self.liveChannels ?: @[], self.offlineChannels ?: @[]]) {
        for (LWChannel *podcast in section) [channels addObjectsFromArray:podcast.members];
    }
    return channels;
}

/**
 Lets a podcast with several registrations choose again after one of them changed.
 @param podcast A published channel, or `nil`.
 */
- (void)refreshPodcast:(LWChannel *)podcast {
    if ([podcast isKindOfClass:LWPodcastCard.class]) [(LWPodcastCard *)podcast membersDidChange];
}

// MARK: - API

- (void)updateWithCompletion:(LWEmptyHandler)completion {
    [self refreshWithCompletion:^(NSError *error) {
        completion();
    }];
}

- (NSDictionary<NSNumber *,NSArray<LWChannel *> *> *_Nullable)channelsForCurrentFilterCriteria {
    /// An absent listener in the subscribed scope has an empty list.
    NSSet *favorites = self.channelFilterCriteria == LWChannelFilterCriteriaSubscribed
        ? [NSSet setWithArray:self.userManager.currentUser.channelIds ?: @[]] : nil;
    return [self channelsMatchingSearchTerm:self.searchTerm favoriteIDs:favorites];
}

/**
 Normalizes both the Mac toolbar and independent search fields before matching.
 @param term Raw input, possibly `nil`.
 @returns A fragment without surrounding whitespace, or `nil` to clear the filter.
 */
static NSString *LWSearchFragment(NSString *term) {
    /// A blank query has the same scope as a cleared field.
    NSString *trimmed = [term stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    return trimmed.length ? trimmed : nil;
}

/**
 Lets the iPhone search ignore the difference between the Turkish dotted and dotless i.
 @param text A search fragment, podcast name or creator.
 @returns The text to compare. The Mac compares it unchanged.
 */
static NSString *LWSearchText(NSString *text) {
#if TARGET_OS_IOS
    /// Unicode has no decomposition for ı, so the diacritic option leaves it distinct from i and I.
    return [text stringByReplacingOccurrencesOfString:@"ı" withString:@"i"];
#else
    return text;
#endif
}

- (NSDictionary<NSNumber *, NSArray<LWChannel *> *> *)channelsMatchingSearchTerm:(NSString *)term favoriteIDs:(NSSet<NSString *> *)favoriteIDs {
    /// Both sections share one predicate, independent of the active Mac toolbar.
    NSString *fragment = LWSearchText(LWSearchFragment(term));
    if (!fragment && !favoriteIDs) {
        return @{@(LWChannelSectionLive): self.liveChannels ?: @[], @(LWChannelSectionOffline): self.offlineChannels ?: @[]};
    }
    /// Match the two fields a podcast can identify itself by. Parse can return null for either.
    NSPredicate *matches = [NSPredicate predicateWithBlock:^BOOL(LWChannel *channel, NSDictionary *bindings) {
        if (favoriteIDs && ![channel isFollowedInChannelIds:favoriteIDs]) return NO;
        if (!fragment) return YES;
        for (LWChannel *member in channel.members) {
            for (id field in @[member.name ?: NSNull.null, member.creator ?: NSNull.null]) {
                if ([field isKindOfClass:NSString.class] && [LWSearchText(field) rangeOfString:fragment options:kSearchCompareOptions].location != NSNotFound) return YES;
            }
        }
        return NO;
    }];
    return @{
        @(LWChannelSectionLive): [self.liveChannels filteredArrayUsingPredicate:matches] ?: @[],
        @(LWChannelSectionOffline): [self.offlineChannels filteredArrayUsingPredicate:matches] ?: @[]
    };
}

- (LWUserManager *)userManager {
    return LWUserManager.sharedManager;
}

- (void)loadChannelWithId:(NSString *)channelId completion:(LWChannelHandler)completion {
    let loadedChannel = [self loadedChannelWithId:channelId];
    if (loadedChannel) {
        dispatch_async(dispatch_get_main_queue(), ^{
            completion(loadedChannel);
        });
        return;
    }

    @weakify(self);
    [self updateWithCompletion:^{
        @strongify(self);
        let fetchedChannel = [self loadedChannelWithId:channelId];

        dispatch_async(dispatch_get_main_queue(), ^{
            completion(fetchedChannel);
        });
    }];
}

- (LWChannel *_Nullable)channelWithId:(NSString *_Nonnull)channelId {
    let _channels = self.channelsForCurrentFilterCriteria.allValues;
    let _flattenedChannels = NSMutableArray.new;

    for (NSUInteger idx = 0; idx < _channels.count; idx++) {
        [_flattenedChannels addObjectsFromArray:_channels[idx]];
    }

    for (LWChannel *theChannel in _flattenedChannels) {
        if ([theChannel memberWithId:channelId]) {
            return theChannel;
        }
    }

    return nil;
}

// MARK: - Custom Accessors

- (void)setChannelFilterCriteria:(LWChannelFilterCriteria)channelFilterCriteria {
    _channelFilterCriteria = channelFilterCriteria;

    [NSNotificationCenter.defaultCenter postNotificationName:LWDidChangeChannelFilterCriteriaNotification object:nil];
}

// The search field sends every keystroke, and most of them leave the visible list alone: leading
// spaces, a trailing space, or the same text arriving twice. Those are turned away here so the grid
// is not rebuilt for a result that has not changed.
- (void)setSearchTerm:(NSString *)searchTerm {
    /// Repeated edits to surrounding whitespace leave the toolbar result unchanged.
    NSString *newTerm = LWSearchFragment(searchTerm);

    if (newTerm == _searchTerm || [newTerm isEqualToString:_searchTerm]) {
        return;
    }

    _searchTerm = [newTerm copy];
    [NSNotificationCenter.defaultCenter postNotificationName:LWDidChangeChannelSearchTermNotification object:nil];
}

// MARK: - Private Helper

- (PFQuery *)newChannelQuery {
    let query = [PFQuery queryWithClassName:kLWChannelClassName];
    [query whereKey:LWChannelFieldIsEnabled equalTo:@(YES)];

    // The same order -sortedChannels: keeps whilst the app is running. Change one and the other has to
    // follow, or the grid would settle into a different order every time the list is fetched again.
    [query orderByDescending:LWChannelFieldFollowerCount];
    [query addAscendingOrder:LWChannelFieldName];
    query.cachePolicy = kPFCachePolicyNetworkOnly;
    query.limit = 1000;

    return query;
}

// Several things ask for the list at the same moment on a cold start: the grid building itself, the
// first live update arriving, and a clicked notification looking a podcast up. They share one request,
// and every one of them is answered when it returns, because a caller whose completion never runs sits
// there holding an empty list with nothing to say why.
- (void)refreshWithCompletion:(LWCatalogResultHandler)completion {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self refreshWithCompletion:completion]; });
        return;
    }
    if (completion) [self.pendingFetchCompletions addObject:[completion copy]];
    if (self.isFetching) {
#if TARGET_OS_IOS
        if (self.fetchListener != self.userManager.currentUser) self.needsListenerRefresh = YES;
#endif
        return;
    }
    self.fetching = YES;
    self.fetchListener = self.userManager.currentUser;

    // Parse answers on the main thread, and turning several hundred objects into channels there stalls
    // the interface, so the work moves off it and the completions are called where the callers already
    // expect them.
    [self fetchChannels:^(NSArray *objects, NSError *error) {
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            [self takeFetchedObjects:objects error:error];
        });
    }];
}

- (void)fetchChannels:(PFQueryArrayResultBlock)completion {
    [[self newChannelQuery] findObjectsInBackgroundWithBlock:completion];
    [self fetchCorrections];
}

/// Runs beside the catalog request. The first list never waits for it, and a failure keeps what is known.
- (void)fetchCorrections {
    if (self.fetchingCorrections || (self.correctionsDate && -self.correctionsDate.timeIntervalSinceNow < kCorrectionsLifetime)) return;
    self.fetchingCorrections = YES;
    @weakify(self);
    [PFConfig getConfigInBackgroundWithBlock:^(PFConfig *config, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            @strongify(self);
            self.fetchingCorrections = NO;
            if (!config || error) return;
            self.correctionsDate = NSDate.date;
            [self takeCorrections:config[LWPodcastGroupingParameter]];
        });
    }];
}

/**
 Regroups the loaded catalog once when new corrections change it.
 @param corrections Untrusted config value, or `nil` when the config has none.
 */
- (void)takeCorrections:(id)corrections {
    if (corrections == self.corrections || [corrections isEqual:self.corrections]) return;
    self.corrections = corrections;
    NSDictionary *previous = self.groups;
    self.groups = nil;
    if (!self.liveChannels) return;
    [self publishChannels:[self sortedChannels:self.loadedChannels]];
    if ([self.groups isEqual:previous]) return;
    [NSNotificationCenter.defaultCenter postNotificationName:LWCatalogDidRegroupNotification object:self];
}

- (void)takeFetchedObjects:(NSArray *)objects error:(NSError *)error {
    // Sort detached objects. Until the entire response succeeds, no displayed channel changes.
    let channels = NSMutableArray.new;
    if (!error) {
        for (PFObject *object in objects) {
            [channels addObject:[LWChannel channelWithObject:object]];
        }
    }
    let sorted = [self sortedChannels:channels];
    dispatch_block_t publish = ^{
#if TARGET_OS_IOS
        // The listener can change even after the response arrives, while the rows are sorted.
        if (self.isFetching && self.fetchListener != self.userManager.currentUser) {
            [self finishLoadingWithError:nil discarded:YES];
            return;
        }
        self.needsListenerRefresh = NO;
#endif
        if (!error) {
            // Count updates often repeat the displayed state. Only schedule a follow-up for
            // those repetitions if they conflict with the snapshot.
            BOOL reorder = NO;
            if (self.pendingUpdates.count) {
                for (LWChannel *channel in sorted) {
                    let updates = self.pendingUpdates[channel.channelId];
                    for (NSString *field in updates) {
                        if ([updates[field] isEqual:channel.parseObject[field]]) continue;
                        if ([field isEqualToString:LWChannelFieldState]) self.needsCatchUp = YES;
                        channel.parseObject[field] = updates[field];
                        if ([field isEqualToString:LWChannelFieldFollowerCount]) reorder = YES;
                    }
                }
            }
            if (self.catchingUp) [self catchUpWithFetchedObjects:objects];
            [self publishChannels:reorder ? [self sortedChannels:sorted] : sorted];
        }
        [self finishLoadingWithError:error discarded:NO];
    };
    if (NSThread.isMainThread) publish();
    else dispatch_async(dispatch_get_main_queue(), publish);
}

- (void)publishChannels:(NSArray<LWChannel *> *)channels {
    let liveChannels = NSMutableArray.new;
    let offlineChannels = NSMutableArray.new;

    // One channel per registration for as long as the app runs, handed each fetch rather than replaced by it.
    // A grid item keeps the channel it was built with for as long as its podcast stays where it is, and
    // -handleLiveQueryEvent:forChannelObject: writes a new listener count into the channel held here.
    // With two channels for one registration, the count goes into one while the grid reads the other.
    NSMutableDictionary<NSString *, LWChannel *> *knownChannels = NSMutableDictionary.new;
    for (LWChannel *theChannel in self.loadedChannels) {
        knownChannels[theChannel.channelId] = theChannel;
    }

    NSMutableArray<LWChannel *> *registrations = NSMutableArray.new;
    for (LWChannel *fetched in channels) {
        let theChannel = knownChannels[fetched.channelId] ?: fetched;
        if (theChannel != fetched) {
            [theChannel adoptObject:fetched.parseObject];
        }
        [registrations addObject:theChannel];
    }

    for (LWChannel *podcast in [self podcastsForChannels:registrations]) {
        [(podcast.isLive ? liveChannels : offlineChannels) addObject:podcast];
    }

    self.liveChannels = liveChannels.copy;
    self.offlineChannels = offlineChannels.copy;
}

// MARK: - Registrations of One Podcast

/**
 Updates `groups` only when a registration joined, left or changed a field that identifies its podcast.
 States and counts change all the time and never reach the rule.
 @param channels Every registration about to be published.
 */
- (void)groupChannels:(NSArray<LWChannel *> *)channels {
    NSMutableDictionary<NSString *, LWPodcastIdentity *> *identities = NSMutableDictionary.new;
    BOOL changed = !self.groups || channels.count != self.identities.count;
    for (LWChannel *channel in channels) {
        NSString *website = channel.websiteURL.absoluteString, *feed = channel.feedURL.absoluteString;
        LWPodcastIdentity *identity = self.identities[channel.channelId];
        if (![identity matchesName:channel.name website:website feed:feed]) {
            identity = [[LWPodcastIdentity alloc] initWithIdentifier:channel.channelId name:channel.name website:website feed:feed];
            changed = YES;
        }
        identities[channel.channelId] = identity;
    }
    if (!changed) return;
    self.identities = identities;
    NSMutableDictionary<NSString *, NSArray<NSString *> *> *groups = NSMutableDictionary.new;
    for (NSArray<NSString *> *group in [LWPodcastGrouping groupsForIdentities:identities.allValues corrections:self.corrections ?: LWPodcastGrouping.defaultCorrections]) {
        if (group.count < 2) continue;
        for (NSString *identifier in group) groups[identifier] = group;
    }
    self.groups = groups;
}

/**
 Combines the registrations of each podcast. A single one stands for itself.
 @param channels Registrations in the order of the lists, before the current sections are replaced.
 @returns One channel per podcast in the order of the lists.
 */
- (NSArray<LWChannel *> *)podcastsForChannels:(NSArray<LWChannel *> *)channels {
    [self groupChannels:channels];
    NSMutableDictionary<NSString *, LWChannel *> *registrations = NSMutableDictionary.new;
    for (LWChannel *channel in channels) registrations[channel.channelId] = channel;

    /// A podcast keeps the identifier it is shown under, and its card, for as long as that registration exists.
    NSMutableDictionary<NSString *, LWChannel *> *shown = NSMutableDictionary.new;
    for (NSArray<LWChannel *> *section in @[self.liveChannels ?: @[], self.offlineChannels ?: @[]]) {
        for (LWChannel *podcast in section) {
            shown[podcast.channelId] = podcast;
            if (!registrations[podcast.channelId]) [self keepHeirOfPodcast:podcast among:registrations];
        }
    }

    NSMutableArray<LWChannel *> *podcasts = NSMutableArray.new;
    NSMutableSet<NSString *> *combined = NSMutableSet.new;
    for (LWChannel *channel in channels) {
        NSArray<NSString *> *group = self.groups[channel.channelId];
        if (!group) {
            [podcasts addObject:channel];
            continue;
        }
        if ([combined containsObject:channel.channelId]) continue;
        [combined addObjectsFromArray:group];
        NSMutableArray<LWChannel *> *members = NSMutableArray.new;
        for (NSString *identifier in group) [members addObject:registrations[identifier]];
        [podcasts addObject:[self cardForMembers:members shown:shown]];
    }
    return combined.count ? [self sortedChannels:podcasts] : podcasts;
}

/**
 Reuses the card that already shows one of these registrations.
 @param members At least two registrations of one podcast.
 @param shown Published channels by the identifier they are shown under.
 @returns The updated card. Its identifier only changes when the registration behind it is gone.
 */
- (LWPodcastCard *)cardForMembers:(NSArray<LWChannel *> *)members shown:(NSDictionary<NSString *, LWChannel *> *)shown {
    /// The leader names a new card. Of several that become one, the most followed keeps its place.
    LWChannel *leader = nil, *kept = nil;
    for (LWChannel *member in members) {
        if (!leader || member.followerCount > leader.followerCount) leader = member;
        if (shown[member.channelId] && (!kept || member.followerCount > kept.followerCount)) kept = member;
    }
    NSString *identifier = (kept ?: leader).channelId;
    LWChannel *card = shown[identifier];
    if (![card isKindOfClass:LWPodcastCard.class]) return [[LWPodcastCard alloc] initWithMembers:members identifier:identifier];
    [(LWPodcastCard *)card takeMembers:members];
    return (LWPodcastCard *)card;
}

/**
 Remembers where a podcast went whose shown registration was removed.
 @param podcast Channel from the current sections, before its members change.
 @param registrations The new catalog by identifier.
 */
- (void)keepHeirOfPodcast:(LWChannel *)podcast among:(NSDictionary<NSString *, LWChannel *> *)registrations {
    for (LWChannel *member in podcast.members) {
        if (!registrations[member.channelId]) continue;
        for (NSString *identifier in [self.heirs allKeysForObject:podcast.channelId]) self.heirs[identifier] = member.channelId;
        self.heirs[podcast.channelId] = member.channelId;
        return;
    }
}

#if TARGET_OS_IOS
/// The root can ask for the last result before Parse is configured on the first launch.
- (NSError *)lastError {
    return _lastError && self.failedListener && self.failedListener == self.userManager.currentUser ? _lastError : nil;
}
#endif

/**
 Completes all callers together or carries them into one requested refresh for the next listener.
 @param error The current request's error, or `nil` after success or cancellation.
 @param discarded A different listener owns the scene. The old result must never reach the views.
 */
- (void)finishLoadingWithError:(NSError *)error discarded:(BOOL)discarded {
    self.triggeringUpdate = nil;
    [self.pendingUpdates removeAllObjects];
    self.fetching = NO;
    self.catchingUp = NO;
    /// An expired token only belongs to its sender.
    BOOL sameListener = !self.fetchListener || self.fetchListener == self.userManager.currentUser;
    self.fetchListener = nil;
    self.lastError = error;
#if TARGET_OS_IOS
    self.failedListener = error ? self.userManager.currentUser : nil;
    /// A conflicting pending state can request reconciliation again while merging a late response.
    if (self.listeningStopped) self.needsCatchUp = NO;
    if (discarded) {
        /// Session recovery owns the next foreground load. A stale reply alone never requests one.
        BOOL refresh = (self.needsListenerRefresh || self.needsCatchUp) &&
            !self.userManager.isRecoveringSession && !self.userManager.sessionRecoveryError;
        self.needsListenerRefresh = NO;
        self.needsCatchUp = NO;
        if (refresh) {
            [self catchUp];
            return;
        }
    }
#endif
    /// Observers can start another request synchronously while handling this result.
    NSArray<LWCatalogResultHandler> *waiting = self.pendingFetchCompletions.copy;
    [self.pendingFetchCompletions removeAllObjects];
    let recovering = error && sameListener && [self.userManager recoverFromInvalidSessionError:error];
    if (!discarded) [NSNotificationCenter.defaultCenter postNotificationName:LWCatalogDidFinishLoadingNotification object:self];
    for (LWCatalogResultHandler completion in waiting) {
        completion(error);
    }
    if (self.needsCatchUp) {
        self.needsCatchUp = NO;
        if (!recovering) [self catchUp];
    }
}

@end
