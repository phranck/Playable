//
//  Created by Frank Gregor on 21/04/2017.
//  Copyright © 2017 LAYERED. All rights reserved.
//

#import <Foundation/Foundation.h>
#import "LWCatalogNotifications.h"

NS_ASSUME_NONNULL_BEGIN

@class LWChannel;

typedef void(^LWEmptyHandler)(void);
typedef void(^LWCatalogResultHandler)(NSError *_Nullable error);
typedef void(^LWChannelHandler)(LWChannel *_Nullable channel);

typedef NS_ENUM(NSInteger, LWChannelListSection) {
    LWChannelSectionLive = 0,
    LWChannelSectionOffline = 1
};

typedef NS_ENUM(NSInteger, LWChannelFilterCriteria) {
    LWChannelFilterCriteriaAvailable = 0,
    LWChannelFilterCriteriaSubscribed = 1
};

@interface LWChannelManager : NSObject

+ (instancetype)sharedManager;

@property (nonatomic, assign) LWChannelFilterCriteria channelFilterCriteria;

/**
 Narrows the channel list to those whose name or creator contains this text.

 Matching ignores case and diacritics. Setting nil or whitespace only clears the search, which is how
 closing the search field puts the grid back. A change posts
 LWDidChangeChannelSearchTermNotification; setting the same text again posts nothing.
 */
@property (nullable, nonatomic, copy) NSString *searchTerm;

/**
 Every podcast on air, in the order both lists are kept in.

 Where -channelsForCurrentFilterCriteria answers with what the window is showing, this looks past the
 toolbar segment and the search field, because what is live has nothing to do with either. The menu bar
 item is what needs that. Nil until the first fetch has answered.
 */
@property (nullable, nonatomic, readonly) NSArray<LWChannel *> *liveChannels;

/**
 Opens a LiveQuery subscription on the Channel class and reports what changes as it changes.

 A channel going live, a listener joining or a channel being switched off arrives over the connection.
 The manager turns each into the notification the rest of the app already listens for, so nothing above
 it needs to know where the update came from.

 Each time the subscription stands again, once the app has started and after every reconnect, the list
 is fetched and whatever changed while there was no subscription is reported the same way.
 */
- (void)startListening;

/** Closes the LiveQuery connection. */
- (void)stopListening;

/// Nil liveChannels means the first successful load is still pending. A failed refresh keeps both sections.
@property (nullable, nonatomic, readonly) NSError *lastError;

/// Concurrent callers share a fetch. On iPhone a new listener's refresh waits for a fresh result.
/// The main queue completion receives no error for a discarded request without a queued refresh.
- (void)refreshWithCompletion:(nullable LWCatalogResultHandler)completion;
- (void)updateWithCompletion:(LWEmptyHandler)completion;
- (NSDictionary<NSNumber *,NSArray<LWChannel *> *> *_Nullable)channelsForCurrentFilterCriteria;
/**
 Filters the published sections without changing another view's search or scope.
 @param term Name or creator fragment. Blank text and `nil` include every podcast.
 @param favoriteIDs Restrict both sections to these channel IDs. `nil` includes nonfavorites.
 @returns The same ordered catalog identities, with empty arrays before the first publication.
 */
- (NSDictionary<NSNumber *, NSArray<LWChannel *> *> *)channelsMatchingSearchTerm:(nullable NSString *)term
                                                                   favoriteIDs:(nullable NSSet<NSString *> *)favoriteIDs;
- (LWChannel *_Nullable)channelWithId:(NSString *_Nonnull)channelId;

/**
 The channel `channelId` names, as it stands in the loaded list, past the toolbar segment and the
 search field.

 Answers straight away and fetches nothing, so it is the one to ask from something that has to decide
 now. Nil where the list has not been loaded yet or holds no such channel.
 */
- (LWChannel *_Nullable)loadedChannelWithId:(NSString *_Nonnull)channelId;

/**
 Hands over the channel `channelId` names, fetching the list first when nothing is loaded yet.

 Where -channelWithId: answers from what the toolbar segment and the search field currently leave
 visible, this one looks past both and waits for a fetch where it has to. Somebody clicking a
 notification is the case that needs both: the app may have only just launched.

 @param channelId  The channel to look up.
 @param completion Called on the main queue, with nil when no channel carries that identifier.
 */
- (void)loadChannelWithId:(NSString *_Nonnull)channelId completion:(LWChannelHandler _Nonnull)completion;

@end

FOUNDATION_EXPORT NSString *const LWDidChangeChannelFilterCriteriaNotification;
FOUNDATION_EXPORT NSString *const LWDidChangeChannelSearchTermNotification;

NS_ASSUME_NONNULL_END
