//
//  Created by Frank Gregor on 01/03/2017.
//  Copyright © 2017 LAYERED. All rights reserved.
//

#import "PFUser+Playable.h"
#import <CommonCrypto/CommonDigest.h>
#import "LWChannel.h"
#import "LWCatalogNotifications.h"
#import "Macros.h"
#import "LWUserManager.h"

@implementation PFUser (Playable)

- (NSArray<NSString *> *)channelIds {
    /// Only arrays can hold subscriptions. An absent field represents an empty selection.
    id value = self[kChannelsKeyPath];
    return [value isKindOfClass:NSArray.class] ? value : nil;
}

- (BOOL)hasSubscribedChannels {
    return self.channelIds.count > 0;
}

- (BOOL)isSubscribedToChannel:(LWChannel *)channel {
    return [channel isFollowedInChannelIds:[NSSet setWithArray:self.channelIds ?: @[]]];
}

/**
 Uses the same atomic array operations for both clients so another device's changes survive.
 @param subscribed `YES` adds a unique ID. `NO` removes all occurrences.
 @param identifier Stable Parse channel ID.
 */
- (void)applySubscription:(BOOL)subscribed identifier:(NSString *)identifier {
    if (subscribed) [self addUniqueObject:identifier forKey:kChannelsKeyPath];
    else {
        // Parse 6.1.1 estimates Remove on a missing field as the objects being removed.
        // An empty Remove seeds the local array. Parse merges both into one atomic Remove.
        if (!self[kChannelsKeyPath]) [self removeObjectsInArray:@[] forKey:kChannelsKeyPath];
        [self removeObject:identifier forKey:kChannelsKeyPath];
    }
}

- (void)toggleSubscriptionForChannel:(LWChannel *)channel {
    BOOL subscribed = ![self isSubscribedToChannel:channel];
    NSMutableArray<NSString *> *identifiers = NSMutableArray.new;
    if (subscribed) [identifiers addObject:channel.leader.channelId];
    else {
        for (LWChannel *member in channel.members) {
            if ([self.channelIds containsObject:member.channelId]) [identifiers addObject:member.channelId];
        }
    }
    for (NSString *identifier in identifiers) [self applySubscription:subscribed identifier:identifier];
    // The interface shows the subscription the moment it is toggled, so the save has to keep that
    // promise on a connection that is slow or gone. This one is written to disk and sent when the
    // network allows, including after the app has been quit and opened again, whereas a background
    // save simply fails and leaves the screen saying something the server never heard.
    [[self saveEventually] continueWithBlock:^id(BFTask *task) {
        if (!task.error) return nil;
        dispatch_async(dispatch_get_main_queue(), ^{ [self takeBackSubscription:subscribed identifiers:identifiers ofChannel:channel]; });
        return nil;
    }];
    [NSNotificationCenter.defaultCenter postNotificationName:LWChannelSubscriptionUpdatedNotification object:channel];
}

- (void)followChannels:(NSArray<LWChannel *> *)channels {
    NSMutableArray<LWChannel *> *additions = NSMutableArray.new;
    for (LWChannel *channel in channels) if (![self isSubscribedToChannel:channel]) [additions addObject:channel];
    if (!additions.count) return;

    for (LWChannel *channel in additions) [self applySubscription:YES identifier:channel.leader.channelId];
    [[self saveEventually] continueWithBlock:^id(BFTask *task) {
        if (!task.error) return nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            for (LWChannel *channel in additions) [self takeBackSubscription:YES identifiers:@[channel.leader.channelId] ofChannel:channel];
        });
        return nil;
    }];
    for (LWChannel *channel in additions) [NSNotificationCenter.defaultCenter postNotificationName:LWChannelSubscriptionUpdatedNotification object:channel];
}

/**
 Undoes a change that will never reach the server. Parse tries again after everything that passes by itself, so an error is final.

 @param subscribed  What was refused.
 @param identifiers The channel IDs it added or removed.
 @param channel     The podcast.
 */
- (void)takeBackSubscription:(BOOL)subscribed identifiers:(NSArray<NSString *> *)identifiers ofChannel:(LWChannel *)channel {
    // A later choice of the listener stands, and its own answer decides about it.
    if ([self isSubscribedToChannel:channel] != subscribed) return;

    // Parse keeps the refused change below everything that follows, so only the opposite change hides it.
    for (NSString *identifier in identifiers) [self applySubscription:!subscribed identifier:identifier];
    // Within one save Parse cannot join an addition with a removal. This one keeps the next choice in a save of its own.
    [self saveEventually];
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center postNotificationName:LWChannelSubscriptionUpdatedNotification object:channel];
    [center postNotificationName:LWChannelSubscriptionRefusedNotification object:channel];
}

- (NSURL *)avatarURLWithPixels:(NSUInteger)pixels {
    NSData *email = [self.email.lowercaseString dataUsingEncoding:NSUTF8StringEncoding];
    if (!email.length) return nil;
    unsigned char digest[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(email.bytes, (CC_LONG)email.length, digest);
    NSMutableString *hash = NSMutableString.new;
    for (NSUInteger index = 0; index < sizeof(digest); index++) [hash appendFormat:@"%02x", digest[index]];
    return [NSURL URLWithString:[NSString stringWithFormat:@"https://www.gravatar.com/avatar/%@?s=%lu&d=404", hash, (unsigned long)pixels]];
}

@end

NSSTRING_CONSTANT(LWPodcastFavoritesDidChangeNotification);

/// Unacknowledged decisions belong only to the listener whose ID completes the key.
static NSString *const LWPendingPrefix = @"LWPendingFavorites.";

/// A new listener replaces both the pending decisions and the request that could acknowledge them.
@interface LWPodcastFavorites ()
/// The manager owns guest creation and session recovery.
@property (nonatomic, strong) LWUserManager *users;
/// Absent in isolated previews. Only pending channel IDs and their desired membership are stored.
@property (nonatomic, strong) NSUserDefaults *defaults;
/// A guest can acquire its ID in place or return on a second instance after retry.
@property (nonatomic, strong) PFUser *listener;
/// Each ID keeps only the last choice until its matching write succeeds.
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSNumber *> *pending;
/// A request token prevents a previous login from completing a later save for the same account.
@property (nonatomic, strong) NSObject *request;
/// Last failure for a listener with an ID, cleared on retry or identity change.
@property (nonatomic, strong) NSError *failure;
/// The published set remains stable while Parse applies a response to its local user.
@property (nonatomic, copy) NSSet<NSString *> *channelIDs;
@end

@implementation LWPodcastFavorites

- (instancetype)initWithUsers:(LWUserManager *)users defaults:(NSUserDefaults *)defaults {
    self = [super init];
    if (!self) return nil;
    _users = users;
    _defaults = defaults;
    _channelIDs = NSSet.set;
    for (NSNotificationName name in @[LWLogOutNotification, LWLogInSuccessNotification, LWChannelSubscriptionUpdatedNotification,
                                      LWUserSessionRecoveredNotification, LWUserSessionRecoveryFailedNotification]) {
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(sessionChanged:) name:name object:nil];
    }
    return self;
}

/**
 Always resolve the active identity again. An old callback may carry a different user.
 @param note Main queue session or subscription publication.
 */
- (void)sessionChanged:(NSNotification *)note {
    [self reload];
}

/// Returns a persistent key only after Parse assigns a stable identity.
- (NSString *)storageKey {
    return self.listener.objectId.length ? [LWPendingPrefix stringByAppendingString:self.listener.objectId] : nil;
}

- (void)reload {
    /// Object identity also separates two guests that have no server ID yet.
    PFUser *current = self.users.currentUser;
    if (self.listener != current) {
#if TARGET_OS_IOS
        /// A tap between the SDK's identity switch and its callback still belongs to the local guest.
        LWGuestContinuation continuation = [self.users continuationFromGuest:self.listener toUser:current];
        if (continuation == LWGuestContinuationPending) return;
        /// Local choices take precedence over older edits stored under the recovered ID.
        NSDictionary *choices = continuation == LWGuestContinuationConfirmed ? self.pending : nil;
#endif
        if (self.storageKey) [self.defaults removeObjectForKey:self.storageKey];
        self.listener = current;
        self.request = nil;
        self.failure = nil;
        self.pending = self.storageKey ? [[self.defaults dictionaryForKey:self.storageKey] mutableCopy] : nil;
        if (!self.pending) self.pending = NSMutableDictionary.new;
#if TARGET_OS_IOS
        if (choices) [self.pending addEntriesFromDictionary:choices];
#endif
    }
    [self publishAndSave];
}

- (BOOL)hasPendingChanges { return self.pending.count > 0; }

- (NSError *)saveError {
    return self.failure ?: (self.hasPendingChanges ? self.users.sessionRecoveryError : nil);
}

- (BOOL)containsPodcast:(LWChannel *)podcast { return [podcast isFollowedInChannelIds:self.channelIDs]; }

- (void)toggleChannel:(LWChannel *)channel {
    if (self.listener != self.users.currentUser) [self reload];
    if (!self.listener || !channel.channelId.length) return;
    BOOL added = ![self containsPodcast:channel];
    if (added) {
        self.pending[channel.leader.channelId] = @YES;
    } else {
        /// The selection already includes unsaved additions, so none of them can bring the podcast back.
        for (LWChannel *member in channel.members) {
            if ([self.channelIDs containsObject:member.channelId]) self.pending[member.channelId] = @NO;
        }
    }
    [self publishAndSave];
    if (added && self.didAddFavorite) self.didAddFavorite();
}

- (void)retry {
    if (self.listener != self.users.currentUser) {
        [self reload];
        return;
    }
    if (!self.saveError || self.request || self.users.isRecoveringSession) return;
    if (self.users.sessionRecoveryError) {
        [self.users retrySessionRecovery];
        return;
    }
    self.failure = nil;
    [self publishAndSave];
}

/// Publish before starting a save so even synchronous fixture callbacks see the intended selection.
- (void)publishAndSave {
    /// A failed or delayed request cannot remove the latest local choice.
    NSMutableSet *selection = [NSMutableSet setWithArray:self.listener.channelIds ?: @[]];
    for (NSString *identifier in self.pending) {
        if (self.pending[identifier].boolValue) [selection addObject:identifier];
        else [selection removeObject:identifier];
    }
    self.channelIDs = selection;
    if (self.storageKey) {
        if (self.hasPendingChanges) [self.defaults setObject:self.pending.copy forKey:self.storageKey];
        else [self.defaults removeObjectForKey:self.storageKey];
    }
    [NSNotificationCenter.defaultCenter postNotificationName:LWPodcastFavoritesDidChangeNotification object:self];
    if (!self.hasPendingChanges || self.request || self.saveError || !self.listener.objectId.length || self.users.isRecoveringSession) return;
    [self saveNext];
}

/// Serialize opposite Parse operations on the same array. Later taps change only the pending decisions.
- (void)saveNext {
    /// Each completion must match both the original listener and this attempt.
    PFUser *user = self.listener;
    NSObject *token = NSObject.new;
    self.request = token;
#if TARGET_OS_IOS
    [self.users performSessionOperation:^(dispatch_block_t done) {
        // A queued login or logout can replace the listener before this write starts.
        if (self.request != token || user != self.users.currentUser) {
            done();
            return;
        }
        [self saveChoiceForUser:user token:token completion:done];
    }];
#else
    [self saveChoiceForUser:user token:token completion:^{}];
#endif
}

/**
 Applies the latest choice only when the listener owns the write. Parse can persist the current
 user again during either the save or its reconciliation fetch.
 @param user Saved owner of these choices.
 @param token Identifies the outstanding request for this listener.
 @param done Releases the session after the final Parse callback, even if the listener has changed.
 */
- (void)saveChoiceForUser:(PFUser *)user token:(NSObject *)token completion:(dispatch_block_t)done {
    /// A successful reply acknowledges only the exact choice it sent.
    NSString *identifier = self.pending.allKeys.firstObject;
    NSNumber *choice = self.pending[identifier];
    [user applySubscription:choice.boolValue identifier:identifier];
    /// A response without the updated array can replay the merged Remove against a missing field.
    LWSessionHandler finish = ^(NSError *error) {
        if (self.request != token || user != self.users.currentUser) {
            done();
            return;
        }
        self.request = nil;
        if (!error) {
            if ([choice isEqual:self.pending[identifier]]) [self.pending removeObjectForKey:identifier];
        } else {
            // Parse cannot combine a failed add with a later remove on the same field.
            [user revertObjectForKey:kChannelsKeyPath];
            self.failure = error;
            if ([self.users recoverFromInvalidSessionError:self.failure]) {
                done();
                return;
            }
        }
        [self publishAndSave];
        done();
    };
    [user saveInBackgroundWithBlock:^(BOOL succeeded, NSError *error) {
        if (self.request != token || user != self.users.currentUser) {
            done();
            return;
        }
        if (!succeeded || error) {
            finish(error ?: [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorUnknown userInfo:nil]);
        } else if (!choice.boolValue && [user.channelIds containsObject:identifier]) {
            [user fetchInBackgroundWithBlock:^(PFObject *object, NSError *fetchError) {
                finish(fetchError);
            }];
        } else {
            finish(nil);
        }
    }];
}

@end
