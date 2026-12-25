//
//  LWSubscriptionTransfer.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWChannel.h"
#import "LWChannel+PodcastText.h"
#import "LWChannelManager.h"
#import "LWFeed.h"
#import "LWOPML.h"
#import "LWPodcastID.h"
#import "LWPodcastLibrary.h"
#import "LWSubscriptionTransfer.h"
#import "LWUserManager.h"
#import "PFUser+Playable.h"

NSNotificationName const LWSubscriptionTransferDidChangeNotification = @"LWSubscriptionTransferDidChangeNotification";

@interface LWTransferResult ()
@property (nonatomic, readwrite) NSUInteger added, known;
@property (nonatomic, copy, readwrite) NSArray<NSString *> *refused;
@property (nonatomic, readwrite, getter=isCancelled) BOOL cancelled;
@property (nonatomic, strong, readwrite, nullable) NSError *error;
@end
@implementation LWTransferResult
@end

/// Reads a file the listener has chosen. Its size is asked first, so nothing huge gets into the memory.
static NSArray<LWOPMLEntry *> *EntriesOfFile(NSURL *file, NSError **error) {
    BOOL isLent = [file startAccessingSecurityScopedResource];
    NSData *data = nil;
    NSFileHandle *handle = [NSFileHandle fileHandleForReadingFromURL:file error:error];
    if (handle) data = [handle readDataUpToLength:LWOPMLLargestSize + 1 error:error] ?: *error ? nil : NSData.data;
    [handle closeAndReturnError:nil];
    if (isLent) [file stopAccessingSecurityScopedResource];
    return data ? LWOPMLEntries(data, error) : nil;
}

@implementation LWSubscriptionTransfer {
    LWPodcastLibrary *_library;
    LWChannelManager *_catalog;
    LWUserManager *_users;
    dispatch_block_t _callOff;
}

- (instancetype)initWithLibrary:(LWPodcastLibrary *)library catalog:(LWChannelManager *)catalog users:(LWUserManager *)users {
    if (!(self = [super init])) return nil;
    _library = library;
    _catalog = catalog;
    _users = users;
    return self;
}

- (void)announce { [NSNotificationCenter.defaultCenter postNotificationName:LWSubscriptionTransferDidChangeNotification object:self]; }

// MARK: - Import

- (void)importFile:(NSURL *)file {
    if (_importing) return;

    _importing = YES;
    _done = _total = 0;
    _result = nil;
    __block BOOL isCancelled = NO;
    _callOff = ^{ isCancelled = YES; };
    [self announce];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSError *error = nil;
        NSArray<LWOPMLEntry *> *entries = EntriesOfFile(file, &error);
        dispatch_async(dispatch_get_main_queue(), ^{
            LWTransferResult *result = LWTransferResult.new;
            result.refused = @[];
            result.cancelled = isCancelled;
            result.error = isCancelled ? nil : error;
            if (isCancelled || !entries) [self endWith:result];
            else [self follow:entries result:result];
        });
    });
}

- (void)follow:(NSArray<LWOPMLEntry *> *)entries result:(LWTransferResult *)result {
    _total = entries.count;
    NSArray<LWChannel *> *live = [self followLiveOnesOf:entries result:result];
    NSMutableArray<LWFeedReference *> *feeds = NSMutableArray.new;
    NSMutableArray<NSString *> *refused = NSMutableArray.new;
    [entries enumerateObjectsUsingBlock:^(LWOPMLEntry *entry, NSUInteger index, BOOL *stop) {
        if (live[index] != (id)NSNull.null) return;
        if (entry.feed) [feeds addObject:[[LWFeedReference alloc] initWithAddress:entry.feed name:entry.name]];
        else [refused addObject:entry.name];
    }];
    NSUInteger before = _done = entries.count - feeds.count;
    if (!feeds.count) {
        result.refused = refused;
        return [self endWith:result];
    }

    _callOff = [_library subscribeToFeeds:feeds progress:^(NSUInteger done) {
        self->_done = before + done;
        [self announce];
    } completion:^(LWSubscribeResult *answer) {
        result.added += answer.added;
        result.known += answer.known;
        result.cancelled = answer.isCancelled;
        for (LWFeedReference *reference in answer.refused) [refused addObject:reference.name ?: reference.address.host];
        result.refused = refused;
        [self endWith:result];
    }];
    [self announce];
}

/// Follows what has live broadcasts through the account.
/// @return The live podcast of each entry, or `NSNull`.
- (NSArray *)followLiveOnesOf:(NSArray<LWOPMLEntry *> *)entries result:(LWTransferResult *)result {
    PFUser *listener = _users.currentUser;
    NSDictionary<NSString *, LWChannel *> *channels = listener ? [self channelsByFeed] : @{};
    NSSet<NSString *> *followedFeeds = [NSSet setWithArray:[self.followedFeeds valueForKey:@"identifier"]];
    NSMutableArray *live = NSMutableArray.new;
    NSMutableArray<LWChannel *> *additions = NSMutableArray.new;
    for (LWOPMLEntry *entry in entries) {
        LWChannel *channel = channels[LWFeedKey(entry.feed.absoluteString) ?: @""];
        [live addObject:channel ?: NSNull.null];
        if (!channel) continue;
        NSString *identifier = [_library identifierOfRegistration:channel.channelId feed:entry.feed];
        BOOL isKnown = [listener isSubscribedToChannel:channel] || [additions containsObject:channel] || (identifier && [followedFeeds containsObject:identifier]);
        if (isKnown) result.known++;
        else {
            result.added++;
            [additions addObject:channel];
        }
    }
    [listener followChannels:additions];
    return live;
}

/// The live podcasts by the `LWFeedKey` of each of their feeds.
- (NSDictionary<NSString *, LWChannel *> *)channelsByFeed {
    NSMutableDictionary<NSString *, LWChannel *> *channels = NSMutableDictionary.new;
    for (LWChannel *channel in self.liveChannels) {
        for (LWChannel *member in channel.members) {
            NSString *key = LWFeedKey(member.feedURL.absoluteString);
            if (key && !channels[key]) channels[key] = channel;
        }
    }
    return channels;
}

- (NSArray<LWChannel *> *)liveChannels {
    NSDictionary<NSNumber *, NSArray<LWChannel *> *> *sections = [_catalog channelsMatchingSearchTerm:nil favoriteIDs:nil];
    return [sections[@(LWChannelSectionLive)] ?: @[] arrayByAddingObjectsFromArray:sections[@(LWChannelSectionOffline)] ?: @[]];
}

- (NSArray<LWLibraryPodcast *> *)followedFeeds {
    return [_library.podcasts filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(LWLibraryPodcast *podcast, id bindings) { return podcast.isSubscribed; }]];
}

- (void)endWith:(LWTransferResult *)result {
    _result = result;
    _importing = NO;
    _callOff = nil;
    [self announce];
}

- (void)cancel { if (_callOff) _callOff(); }

- (void)forgetResult { _result = nil; }

// MARK: - Export

- (BOOL)isReady { return _library.isLoaded && (!_users.currentUser || _catalog.liveChannels); }

- (NSData *)exportedFile {
    if (!self.isReady) return nil;

    NSMutableArray<LWOPMLEntry *> *entries = NSMutableArray.new;
    NSDictionary<NSString *, LWChannel *> *channels = [self channelsByFeed];
    NSMutableSet<NSString *> *written = NSMutableSet.new;
    for (LWLibraryPodcast *podcast in self.followedFeeds) {
        NSURL *feed = podcast.isAway && podcast.moved ? podcast.moved : podcast.feed;
        [entries addObject:[[LWOPMLEntry alloc] initWithName:podcast.name feed:feed website:podcast.website]];
        NSString *live = channels[LWFeedKey(podcast.feed.absoluteString) ?: @""].channelId;
        if (live) [written addObject:live];
    }
    PFUser *listener = _users.currentUser;
    for (LWChannel *channel in self.liveChannels) {
        if (![listener isSubscribedToChannel:channel] || [written containsObject:channel.channelId]) continue;
        [entries addObject:[[LWOPMLEntry alloc] initWithName:channel.podcastTitle feed:channel.feedURL website:channel.websiteURL]];
    }
    if (!entries.count) return nil;

    [entries sortUsingComparator:^(LWOPMLEntry *one, LWOPMLEntry *other) { return [one.name localizedStandardCompare:other.name]; }];
    return LWOPMLData(entries, @"Playable");
}

@end
