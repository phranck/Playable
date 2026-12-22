//
//  Created by Frank Gregor on 21/04/2017.
//  Copyright © 2017 LAYERED. All rights reserved.
//

#import "LWChannelManager.h"
#import "LWChannel.h"
#import "LWChannel+Convenience.h"
#import "LWLiveQueryClient.h"
#import "LWUserManager.h"
#import "PFUser+Podlive.h"
#import "EXTScope.h"
#import "Macros.h"



NSString *const LWDidChangeChannelFilterCriteriaNotification = @"LWDidChangeChannelFilterCriteriaNotification";
NSString *const LWDidChangeChannelSearchTermNotification     = @"LWDidChangeChannelSearchTermNotification";

static const NSStringCompareOptions kSearchCompareOptions = (NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch);


@interface LWChannelManager ()
@property (nonatomic, assign, getter=isFetching) BOOL fetching;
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
@end

@implementation LWChannelManager

LW_SINGLETON(sharedManager)

- (instancetype)initSingleton {
    self = [super init];
    if (!self) return nil;

    _pendingFetchCompletions = NSMutableArray.new;
    _pendingUpdates = NSMutableDictionary.new;

    return self;
}

// MARK: - Live Updates

- (LWLiveQueryClient *)liveClient {
    return LWLiveQueryClient.sharedClient;
}

- (void)startListening {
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
    let loadedChannels = [(self.liveChannels ?: @[]) arrayByAddingObjectsFromArray:(self.offlineChannels ?: @[])];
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
    self.needsCatchUp = NO;
    // An outstanding response must not schedule another request after the scene disconnects.
    for (NSMutableDictionary *updates in self.pendingUpdates.allValues) {
        [updates removeObjectForKey:LWChannelFieldState];
    }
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
    // The displayed channel still has its old state until publication. Compare a reversal with
    // the last announced state, including the event that started this request.
    NSString *pendingState = self.pendingUpdates[channelId][LWChannelFieldState];
    if (!pendingState && [channelId isEqual:self.triggeringUpdate[kLWChannelObjectIdKey]]) {
        pendingState = self.triggeringUpdate[LWChannelFieldState];
    }
    let previousState = pendingState ? [LWChannel channelStateForStateString:pendingState] : knownChannel.state;
    let newState = [state isKindOfClass:NSString.class] ? [LWChannel channelStateForStateString:state] : previousState;

    // During a connection gap the server may have changed state and returned to the local value.
    // Keep every explicit state received during the fetch until the snapshot can be compared.
    if (!fromFetch && self.isFetching && event == LWLiveQueryEventUpdate) {
        for (NSString *field in @[ LWChannelFieldState, LWChannelFieldListenerCount, LWChannelFieldFollowerCount ]) {
            Class expectedType = [field isEqualToString:LWChannelFieldState] ? NSString.class : NSNumber.class;
            if (![object[field] isKindOfClass:expectedType]) continue;
            if (!self.pendingUpdates[channelId]) self.pendingUpdates[channelId] = NSMutableDictionary.new;
            self.pendingUpdates[channelId][field] = object[field];
        }
    }

    // A state change needs a full Parse object, including its files. Mac observers join this request.
    if (event != LWLiveQueryEventUpdate || !knownChannel || previousState != newState) {
        if (!fromFetch) {
            if (self.isFetching) {
                // A reported transition still needs reconciliation if the request fails or omits it.
                self.needsCatchUp = YES;
            } else if (event == LWLiveQueryEventUpdate && [state isKindOfClass:NSString.class]) {
                self.triggeringUpdate = object;
            }
            [self refreshWithCompletion:nil];
        }
        [self postChannelStateUpdatedForChannelId:channelId stateString:object[LWChannelFieldState]];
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

// The state travels with the notification, because the channel has not been given it yet: this posts
// so that the list is fetched again, and the fetch is what writes it. Anybody reading the channel
// here would be told where it stood before the thing that is being reported.
//
// Under the same key the silent push uses for it, so one name means one thing wherever it arrives.
- (void)postChannelStateUpdatedForChannelId:(NSString *)channelId stateString:(NSString *)stateString {
    var userInfo = [NSMutableDictionary dictionaryWithObject:channelId forKey:kUserInfoChannelIdKey];

    if ([stateString isKindOfClass:NSString.class]) {
        userInfo[kUserInfoChannelStateKey] = stateString;
    }

    [NSNotificationCenter.defaultCenter postNotificationName:LWPushNotificationChannelStateUpdated
                                                      object:nil
                                                    userInfo:userInfo];
}

// -channelWithId: answers from the filtered list, which leaves out whatever the toolbar segment or the
// search field is currently hiding. A live update is about the channel itself and has to find it
// whether or not it happens to be on screen.
- (LWChannel *)loadedChannelWithId:(NSString *)channelId {
    for (LWChannel *theChannel in [self.liveChannels arrayByAddingObjectsFromArray:(self.offlineChannels ?: @[])]) {
        if ([theChannel.channelId isEqualToString:channelId]) {
            return theChannel;
        }
    }

    return nil;
}

// MARK: - API

- (void)updateWithCompletion:(LWEmptyHandler)completion {
    [self refreshWithCompletion:^(NSError *error) {
        completion();
    }];
}

- (NSDictionary<NSNumber *,NSArray<LWChannel *> *> *_Nullable)channelsForCurrentFilterCriteria {
    return @{
        @(LWChannelSectionLive):    [self visibleChannelsFrom:self.liveChannels],
        @(LWChannelSectionOffline): [self visibleChannelsFrom:self.offlineChannels]
    };
}

- (LWUserManager *)userManager {
    return LWUserManager.sharedManager;
}

- (NSArray<LWChannel *> *)visibleChannelsFrom:(NSArray<LWChannel *> *)channels {
    let visibleChannels = NSMutableArray.new;

    for (LWChannel *theChannel in channels) {
        if (self.channelFilterCriteria == LWChannelFilterCriteriaSubscribed && ![self.userManager.currentUser isSubscribedToChannel:theChannel]) {
            continue;
        }

        if (![self channelMatchesSearchTerm:theChannel]) {
            continue;
        }

        [visibleChannels addObject:theChannel];
    }

    return [NSArray arrayWithArray:visibleChannels];
}

// Name and creator are the two fields a grid item puts on screen, so they are the two worth
// searching. A Parse field is absent or NSNull rather than an empty string when it was never filled.
- (BOOL)channelMatchesSearchTerm:(LWChannel *)channel {
    if (self.searchTerm.length == 0) {
        return YES;
    }

    for (id field in @[ channel.name ?: NSNull.null, channel.creator ?: NSNull.null ]) {
        if (![field isKindOfClass:NSString.class]) {
            continue;
        }

        if ([(NSString *)field rangeOfString:self.searchTerm options:kSearchCompareOptions].location != NSNotFound) {
            return YES;
        }
    }

    return NO;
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
        if ([theChannel.channelId isEqualToString:channelId]) {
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
    let trimmedTerm = [searchTerm stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    NSString *newTerm = (trimmedTerm.length > 0 ? trimmedTerm : nil);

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
    if (self.isFetching) return;
    self.fetching = YES;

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
        [self finishLoadingWithError:error];
    };
    if (NSThread.isMainThread) publish();
    else dispatch_async(dispatch_get_main_queue(), publish);
}

- (void)publishChannels:(NSArray<LWChannel *> *)channels {
    let liveChannels = NSMutableArray.new;
    let offlineChannels = NSMutableArray.new;

    // One channel per podcast for as long as the app runs, handed each fetch rather than replaced by it.
    // A grid item keeps the channel it was built with for as long as its podcast stays where it is, and
    // -handleLiveQueryEvent:forChannelObject: writes a new listener count into the channel held here.
    // With two channels for one podcast, the count goes into one while the grid reads the other.
    NSMutableDictionary<NSString *, LWChannel *> *knownChannels = NSMutableDictionary.new;
    for (LWChannel *theChannel in [(self.liveChannels ?: @[]) arrayByAddingObjectsFromArray:(self.offlineChannels ?: @[])]) {
        knownChannels[theChannel.channelId] = theChannel;
    }

    for (LWChannel *fetched in channels) {
        let theChannel = knownChannels[fetched.channelId] ?: fetched;
        if (theChannel != fetched) {
            [theChannel adoptObject:fetched.parseObject];
        }

        if (theChannel.isLive) {
            [liveChannels addObject:theChannel];
        }
        else {
            [offlineChannels addObject:theChannel];
        }
    }

    self.liveChannels = liveChannels.copy;
    self.offlineChannels = offlineChannels.copy;
}

- (void)finishLoadingWithError:(NSError *)error {
    NSArray<LWCatalogResultHandler> *waiting = self.pendingFetchCompletions.copy;
    [self.pendingFetchCompletions removeAllObjects];
    self.triggeringUpdate = nil;
    [self.pendingUpdates removeAllObjects];
    self.fetching = NO;
    self.catchingUp = NO;
    self.lastError = error;
    let recovering = error && [self.userManager recoverFromInvalidSessionError:error];
    [NSNotificationCenter.defaultCenter postNotificationName:LWCatalogDidFinishLoadingNotification object:self];
    for (LWCatalogResultHandler completion in waiting) {
        completion(error);
    }
    if (self.needsCatchUp) {
        self.needsCatchUp = NO;
        if (!recovering) [self catchUp];
    }
}

@end
