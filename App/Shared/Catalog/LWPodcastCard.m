#import "LWPodcastCard.h"

/**
 Orders registrations by how much there is to hear.
 @param channel A registration.
 @returns `2` during the show, `1` before, after and during a break, `0` off air.
 */
static NSInteger LWBroadcastRank(LWChannel *channel) {
    return channel.state == LWChannelStateLive ? 2 : channel.isLive ? 1 : 0;
}

@interface LWPodcastCard ()
/// Sorted by identifier, so equal follower counts always elect the same leader.
@property (atomic, copy) NSArray<LWChannel *> *members;
/// Cover loaders read this in the background through `parseObject`.
@property (atomic, strong) LWChannel *leader;
/// Current election result.
@property (atomic, strong) LWChannel *playbackChannel;
/// Set once `playbackChannel` was on air. It then stays the most recently active one after its show.
@property (nonatomic) BOOL playbackChannelWasLive;
@end

@implementation LWPodcastCard {
    /// Set once. Never derived from the leader, which can change.
    NSString *_identifier;
}

@synthesize members = _members, leader = _leader, playbackChannel = _playbackChannel;

- (instancetype)initWithMembers:(NSArray<LWChannel *> *)members identifier:(NSString *)identifier {
    self = [super initWithObject:nil];
    if (!self) return nil;
    _identifier = [identifier copy];
    [self takeMembers:members];
    return self;
}

- (void)takeMembers:(NSArray<LWChannel *> *)members {
    NSParameterAssert(members.count);
    self.members = [members sortedArrayUsingComparator:^NSComparisonResult(LWChannel *one, LWChannel *other) {
        return [one.channelId compare:other.channelId];
    }];
    [self membersDidChange];
}

- (void)membersDidChange {
    LWChannel *leader = self.members.firstObject;
    for (LWChannel *member in self.members) {
        if (member.followerCount > leader.followerCount) leader = member;
    }
    self.leader = leader;
    [self electPlaybackChannel];
}

/// Two members can be on air at once. The elected one keeps its place until another has more to hear.
- (void)electPlaybackChannel {
    NSInteger rank = 0;
    for (LWChannel *member in self.members) rank = MAX(rank, LWBroadcastRank(member));
    LWChannel *current = self.playbackChannel;
    BOOL stays = [self.members containsObject:current] && LWBroadcastRank(current) == rank && (rank || self.playbackChannelWasLive);
    if (!stays) {
        /// Starting with the leader lets it win every tie.
        LWChannel *best = LWBroadcastRank(self.leader) == rank ? self.leader : nil;
        for (LWChannel *member in self.members) {
            if (LWBroadcastRank(member) != rank) continue;
            if (!best || (rank ? member.listenerCount > best.listenerCount : [self channel:member wasActiveAfter:best])) best = member;
        }
        self.playbackChannel = best;
        self.playbackChannelWasLive = NO;
    }
    if (rank) self.playbackChannelWasLive = YES;
}

/**
 Compares two registrations off air by the last change the server recorded for them.
 @param channel Candidate.
 @param other Registration to beat.
 @returns `YES` only for a later date. An unknown date is the oldest.
 */
- (BOOL)channel:(LWChannel *)channel wasActiveAfter:(LWChannel *)other {
    NSDate *date = channel.parseObject.updatedAt, *otherDate = other.parseObject.updatedAt;
    return date && (!otherDate || [date compare:otherDate] == NSOrderedDescending);
}

- (LWChannel *)memberWithId:(NSString *)channelId {
    for (LWChannel *member in self.members) {
        if ([member memberWithId:channelId]) return member;
    }
    return nil;
}

- (BOOL)isFollowedInChannelIds:(NSSet<NSString *> *)channelIds {
    for (LWChannel *member in self.members) {
        if ([member isFollowedInChannelIds:channelIds]) return YES;
    }
    return NO;
}

// MARK: - Channel

- (NSString *)channelId { return _identifier; }

/// Name, text and artwork all read their fields from here.
- (PFObject *)parseObject { return self.leader.parseObject; }

/// A fetched object belongs to one registration and must never replace the leader's.
- (void)adoptObject:(PFObject *)object {
    [[self memberWithId:object.objectId] adoptObject:object];
    [self membersDidChange];
}

- (LWChannelState)state { return self.playbackChannel.state; }
- (NSURL *)streamURL { return self.playbackChannel.streamURL; }
- (NSURL *)chatURL { return self.playbackChannel.chatURL; }
- (LWStreamingBackend)streamingBackend { return self.playbackChannel.streamingBackend; }
- (NSInteger)listenerCount { return self.playbackChannel.listenerCount; }
- (void)setListenerCount:(NSInteger)listenerCount { self.playbackChannel.listenerCount = listenerCount; }

/// The podcast is as recent as its latest registration, whichever of them leads or plays.
- (NSDate *)lastActivityAt {
    NSDate *latest = nil;
    for (LWChannel *member in self.members) {
        NSDate *date = member.lastActivityAt;
        if (date) latest = latest ? [latest laterDate:date] : date;
    }
    return latest;
}

- (void)broadcastEndedAt:(NSDate *)date {
    [self.playbackChannel broadcastEndedAt:date];
}

- (NSInteger)followerCount {
    NSInteger sum = 0;
    for (LWChannel *member in self.members) sum += member.followerCount;
    return sum;
}

/// The sum has no field of its own. The manager writes counts into the members.
- (void)setFollowerCount:(NSInteger)followerCount {
    NSAssert(NO, @"Set the follower count of a member.");
}

- (id)copyWithZone:(NSZone *)zone {
    return [[LWPodcastCard allocWithZone:zone] initWithMembers:self.members identifier:self.channelId];
}

@end
