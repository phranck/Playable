#import "LWChannel.h"

NS_ASSUME_NONNULL_BEGIN

/**
 One podcast with several registrations, shown as a single channel. Use on the main queue.

 Name, text and artwork come from `leader`. State, listeners, stream and chat come from `playbackChannel`.
 The follower count is the sum of all registrations. The channel manager owns and updates the members.
 */
@interface LWPodcastCard : LWChannel

/**
 Combines registrations of the same podcast.
 @param members At least one registration.
 @param identifier Identifier of a member. It stays the card's `channelId` when another member takes the lead,
        so lists, open details and selections keep their place.
 */
- (instancetype)initWithMembers:(NSArray<LWChannel *> *)members identifier:(NSString *)identifier NS_DESIGNATED_INITIALIZER;
- (nullable instancetype)initWithObject:(__kindof PFObject *_Nullable)inParseObject NS_UNAVAILABLE;

/**
 Replaces the registrations and elects `leader` and `playbackChannel` again.
 @param members At least one registration, still including the one that `channelId` names.
 */
- (void)takeMembers:(NSArray<LWChannel *> *)members;

/// Elects `leader` and `playbackChannel` again after a member changed its state or a count.
- (void)membersDidChange;

@end

NS_ASSUME_NONNULL_END
