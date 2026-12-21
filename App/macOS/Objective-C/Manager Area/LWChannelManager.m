//
//  Created by Frank Gregor on 21/04/2017.
//  Copyright © 2017 LAYERED. All rights reserved.
//

#import "LWChannelManager.h"
#import "LWChannel.h"
#import "LWChannel+Convenience.h"
#import "LWChannelGridFlowLayout.h"
#import "LWImageCache.h"
#import "LWLiveQueryClient.h"

#import "PFUser+Podlive.h"
#import "NSUserDefaults+Podlive.h"


typedef void (^LWChannelManagerFetchObjectsCompletion)(NSArray *_Nullable objects, NSError *_Nullable error);
NSString *const LWDidChangeChannelFilterCriteriaNotification = @"LWDidChangeChannelFilterCriteriaNotification";
NSString *const LWDidChangeChannelSearchTermNotification     = @"LWDidChangeChannelSearchTermNotification";

static const NSStringCompareOptions kSearchCompareOptions = (NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch);


@interface LWChannelManager ()
@property (nonatomic, assign, getter=isFetching) BOOL fetching;
@property (nonatomic, strong) NSMutableArray<LWChannelManagerFetchObjectsCompletion> *pendingFetchCompletions;

@property (nullable, nonatomic, strong) NSArray<LWChannel *> *liveChannels;
@property (nullable, nonatomic, strong) NSArray<LWChannel *> *offlineChannels;
@end

@implementation LWChannelManager

LW_SINGLETON(sharedManager)

- (instancetype)initSingleton {
    self = [super init];
    if (!self) return nil;

    _channelFilterCriteria = NSUserDefaults.standardUserDefaults.channelFilterCriteria;
    _pendingFetchCompletions = NSMutableArray.new;

    return self;
}

// MARK: - Live Updates

- (void)startListening {
    @weakify(self);
    [LWLiveQueryClient.sharedClient subscribeToClassName:kLWChannelClassName
                                                    where:@{ LWChannelFieldIsEnabled: @(YES) }
                                               subscribed:^{
        @strongify(self);
        [self catchUp];
    }
                                                  handler:^(LWLiveQueryEvent event, NSDictionary<NSString *, id> *object) {
        @strongify(self);
        [self handleLiveQueryEvent:event forChannelObject:object];
    }];

    [LWLiveQueryClient.sharedClient connect];
}

// LiveQuery reports what changes from the moment the subscription stands and nothing from before it, so
// whatever happened while there was none, before the app started listening or while the connection was
// down, is fetched here once it stands again.
- (void)catchUp {
    @weakify(self);
    [[self newChannelQuery] findObjectsInBackgroundWithBlock:^(NSArray *objects, NSError *error) {
        @strongify(self);
        if (error) {
            LWLogError(@"could not catch up on the channel list: %@", error.localizedDescription);
            return;
        }

        [self catchUpWithFetchedObjects:objects];
    }];
}

/**
 Takes a fetched list the way the LiveQuery events it stands in for would have been taken.

 Each podcast in it goes to -handleLiveQueryEvent:forChannelObject: as an update, which reports a changed
 state, listener count or follower count exactly as a live event does and leaves alone what has not
 changed. A loaded podcast missing from the list has been switched off or removed, which a live event
 reports as leaving.

 Nothing is reported while nothing is loaded, because then every podcast would count as new.

 @param objects The channels as the query of -newChannelQuery returns them.
 */
- (void)catchUpWithFetchedObjects:(NSArray<PFObject *> *)objects {
    let loadedChannels = [(self.liveChannels ?: @[]) arrayByAddingObjectsFromArray:(self.offlineChannels ?: @[])];
    if (loadedChannels.count == 0) {
        return;
    }

    NSMutableSet<NSString *> *fetchedChannelIds = NSMutableSet.new;
    for (PFObject *theObject in objects) {
        [fetchedChannelIds addObject:theObject.objectId];
        [self handleLiveQueryEvent:LWLiveQueryEventUpdate forChannelObject:[self liveQueryObjectForObject:theObject]];
    }

    for (LWChannel *theChannel in loadedChannels) {
        if (![fetchedChannelIds containsObject:theChannel.channelId]) {
            [self handleLiveQueryEvent:LWLiveQueryEventLeave forChannelObject:@{ kLWChannelObjectIdKey: theChannel.channelId }];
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
    [LWLiveQueryClient.sharedClient disconnect];
}

// The two notifications below cost very different amounts: a state change reshuffles the sections and
// refetches the list, whilst a listener count only rewrites a label. Telling them apart here keeps a
// channel that merely gained a listener from moving the whole grid about.
- (void)handleLiveQueryEvent:(LWLiveQueryEvent)event forChannelObject:(NSDictionary<NSString *, id> *)object {
    let channelId = (NSString *)object[kLWChannelObjectIdKey];
    if (![channelId isKindOfClass:NSString.class]) {
        return;
    }

    // Anything other than an update moves the channel in or out of the list altogether, so it takes
    // the same route as a state change.
    if (event != LWLiveQueryEventUpdate) {
        [self postChannelStateUpdatedForChannelId:channelId stateString:object[LWChannelFieldState]];
        return;
    }

    let knownChannel = [self loadedChannelWithId:channelId];
    let newState = [LWChannel channelStateForStateString:(object[LWChannelFieldState] ?: @"")];

    // A channel the manager has not loaded yet is worth a full refresh either way.
    if (!knownChannel || knownChannel.state != newState) {
        [self postChannelStateUpdatedForChannelId:channelId stateString:object[LWChannelFieldState]];
        return;
    }

    // Into the channel first, in both cases. Whoever hears the notification and asks the channel rather
    // than reading the number out of it would otherwise be told the figure it was fetched with.
    let newListenerCount = [object[LWChannelFieldListenerCount] integerValue];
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
    let newFollowerCount = [object[LWChannelFieldFollowerCount] integerValue];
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
    [self _fetchChannelsWithCompletion:^(NSArray *objects, NSError *error) {
        completion();
    }];
}

- (NSDictionary<NSNumber *,NSArray<LWChannel *> *> *_Nullable)channelsForCurrentFilterCriteria {
    return @{
        @(LWChannelSectionLive):    [self visibleChannelsFrom:self.liveChannels],
        @(LWChannelSectionOffline): [self visibleChannelsFrom:self.offlineChannels]
    };
}

// The segment in the toolbar and the search field narrow the same list, so both are applied here and
// every caller sees the result of the two together rather than having to combine them again.
- (NSArray<LWChannel *> *)visibleChannelsFrom:(NSArray<LWChannel *> *)channels {
    let visibleChannels = NSMutableArray.new;

    for (LWChannel *theChannel in channels) {
        if (self.channelFilterCriteria == LWChannelFilterCriteriaSubscribed && ![PFUser.currentUser isSubscribedToChannel:theChannel]) {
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
    NSUserDefaults.standardUserDefaults.channelFilterCriteria = _channelFilterCriteria;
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
- (void)_fetchChannelsWithCompletion:(LWChannelManagerFetchObjectsCompletion)completion {
    @synchronized (self) {
        if (completion) {
            [self.pendingFetchCompletions addObject:[completion copy]];
        }

        if (self.isFetching) {
            return;
        }

        self.fetching = YES;
    }

    // Parse answers on the main thread, and turning several hundred objects into channels there stalls
    // the interface, so the work moves off it and the completions are called where the callers already
    // expect them.
    let parsingQueue = dispatch_queue_create("com.cocoanaut.channel-parsing", DISPATCH_QUEUE_SERIAL);

    @weakify(self);
    [[self newChannelQuery] findObjectsInBackgroundWithBlock:^(NSArray *objects, NSError *error) {
        dispatch_async(parsingQueue, ^{
            @strongify(self);
            [self takeFetchedObjects:objects error:error];
        });
    }];
}

- (void)takeFetchedObjects:(NSArray *)objects error:(NSError *)error {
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

    for (PFObject *theObject in objects) {
        var theChannel = knownChannels[theObject.objectId];
        if (theChannel) {
            [theChannel adoptObject:theObject];
        }
        else {
            theChannel = [LWChannel channelWithObject:theObject];
        }

        if (theChannel.isLive) {
            [liveChannels addObject:theChannel];
        }
        else {
            [offlineChannels addObject:theChannel];
        }
    }

    // Only the covers of what is live are fetched ahead, because that is the row the grid draws at the
    // top and the one the menu bar panel shows. They are decoded at the grid's size, and the panel decodes
    // its smaller ones from what this leaves in the HTTP cache. Everything else is fetched when it is
    // drawn, which for a list of several hundred podcasts is the difference between a handful of requests
    // and all of them on every refresh.
    for (LWChannel *liveChannel in liveChannels) {
        [NSImage cacheCoverOfChannelInBackground:liveChannel drawnAt:kGridItemWidth];
    }

    // A failed request leaves the previous lists standing, because an empty grid says "there are no
    // podcasts" where the truth is that the network did not answer.
    if (!error) {
        self.liveChannels    = [NSArray arrayWithArray:liveChannels];
        self.offlineChannels = [NSArray arrayWithArray:offlineChannels];
    }
    else {
        LWLogError(@"could not fetch the channel list: %@", error.localizedDescription);

        // A session the server has stopped accepting fails this request and every other one, so it is
        // replaced rather than reported. LWUserSessionRecoveredNotification brings the list back.
        [LWUserManager.sharedManager recoverFromInvalidSessionError:error];
    }

    NSArray<LWChannelManagerFetchObjectsCompletion> *waitingCompletions = nil;
    @synchronized (self) {
        waitingCompletions = [self.pendingFetchCompletions copy];
        [self.pendingFetchCompletions removeAllObjects];
        self.fetching = NO;
    }

    for (LWChannelManagerFetchObjectsCompletion theCompletion in waitingCompletions) {
        theCompletion(objects, error);
    }
}

@end
