//
//  Created by Frank Gregor on 21/02/2017.
//  Copyright © 2017 LAYERED. All rights reserved.
//

#import "LWChannel.h"
#import "LWChannel+Convenience.h"
#import "Macros.h"

NSString *const kLWChannelClassName                = @"Channel";
NSString *const kLWChannelObjectIdKey              = @"objectId";

NSString *const LWChannelFieldCoverart             = @"coverart";
NSString *const LWChannelFieldCoverartThumbnail200 = @"coverartThumbnail200";
NSString *const LWChannelFieldRssFeedUrl           = @"rssFeedUrl";
NSString *const LWChannelFieldCreator              = @"creator";
NSString *const LWChannelFieldName                 = @"name";
NSString *const LWChannelFieldEmail                = @"email";
NSString *const LWChannelFieldDescription          = @"description";
NSString *const LWChannelFieldStreamUrl            = @"streamUrl";
NSString *const LWChannelFieldUpdatedAt            = @"updatedAt";
NSString *const LWChannelFieldLastActivityAt       = @"lastActivityAt";
NSString *const LWChannelFieldState                = @"state";
NSString *const LWChannelFieldStreamingBackend     = @"streamingBackend";
NSString *const LWChannelFieldWebsiteUrl           = @"websiteUrl";
NSString *const LWChannelFieldChatUrl              = @"chatUrl";
NSString *const LWChannelFieldListenerCount        = @"listenerCount";
NSString *const LWChannelFieldFollowerCount        = @"followerCount";
NSString *const LWChannelFieldTwitterUsername      = @"twitterUsername";
NSString *const LWChannelFieldIsEnabled            = @"isEnabled";


@interface PFFileObject (URL)
@property (nonatomic, readonly) NSURL *tlsURL;
@end


// MARK: - PFFileObject+URL

@implementation PFFileObject (URL)
- (NSURL *)tlsURL {
    return [NSURL URLWithString:[self.url stringByReplacingOccurrencesOfString:@"http://" withString:@"https://"]];
}
@end



// MARK: - LWChannel

BOOL LWChannelStateIsOnAir(LWChannelState state) {
    return state != LWChannelStateUndefined && state != LWChannelStateOffline && state != LWChannelStateOnline;
}

@interface LWChannel ()
@property (atomic, strong) PFObject *parseObject;
/// The end of a broadcast this app saw. It outlives each fetch until the server's own date is later.
@property (nullable, nonatomic, strong) NSDate *endOfBroadcast;
#if TARGET_OS_IOS
/// The latest explicit broadcast state survives a failed refresh without changing any Parse field.
@property (nullable, nonatomic, strong) NSNumber *announcedState;
/// Each count can arrive independently. A missing value still comes from the last publication.
@property (nullable, nonatomic, strong) NSNumber *announcedListeners;
@property (nullable, nonatomic, strong) NSNumber *announcedFollowers;
#endif
@end

@implementation LWChannel

// MARK: - Channel Initialization

+ (nullable instancetype)channelWithObject:(__kindof PFObject*_Nullable)inParseObject {
    return [[[self class] alloc] initWithObject:inParseObject];
}

- (instancetype)initWithObject:(__kindof PFObject*_Nullable)inParseObject {
    self = [super init];
    if (!self) return nil;

    self.parseObject = inParseObject;
    
    return self;
}

- (instancetype)init {
    return [self initWithObject:nil];
}

- (void)adoptObject:(PFObject *)object {
    NSParameterAssert([object.objectId isEqualToString:self.channelId]);

    BOOL wasLive = self.isLive;
    self.parseObject = object;
#if TARGET_OS_IOS
    self.announcedState = nil;
    self.announcedListeners = nil;
    self.announcedFollowers = nil;
#endif
    /// After a gap the change can be hours old, and the object's own date is the closest one known.
    if (wasLive && !self.isLive) [self broadcastEndedAt:object.updatedAt];
}

- (BOOL)isEqual:(id)object {
    if ([object isKindOfClass:[LWChannel class]]) {
        let otherChannel = (LWChannel *)object;
        if ([otherChannel.channelId isEqual:self.channelId]) {
            return YES;
        }
    }
    else if ([object isKindOfClass:[NSString class]]) {
        let otherChannelId = (NSString *)object;
        if ([otherChannelId isEqual:self.channelId]) {
            return YES;
        }
    }
    return NO;
}

/// Equal channels need equal hashes. An identifier also equals its channel, so its hash serves both.
- (NSUInteger)hash {
    return self.channelId.hash;
}

// MARK: - Field Access

// A Parse field is absent, NSNull, or a string that the backend may have left blank, so every text
// property goes through here rather than trusting the value it gets back.
- (NSString *)textForField:(NSString *)field {
    id value = self.parseObject[field];
    return [value isKindOfClass:NSString.class] ? value : nil;
}

// A number can be missing in the same ways, and then counts as zero.
- (NSNumber *)numberForField:(NSString *)field {
    id value = self.parseObject[field];
    return [value isKindOfClass:NSNumber.class] ? value : nil;
}

- (NSURL *)urlForField:(NSString *)field {
    let trimmedValue = [[self textForField:field] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (trimmedValue.length == 0) {
        return nil;
    }

    return [NSURL URLWithString:trimmedValue];
}

// Coverart fields hold a PFFileObject rather than a string, and its own url is plain http.
- (NSURL *)fileURLForField:(NSString *)field {
    id value = self.parseObject[field];
    if (![value isKindOfClass:PFFileObject.class]) {
        return nil;
    }

    return ((PFFileObject *)value).tlsURL;
}

// MARK: - Channel Properties

- (NSString *)channelId {
    return self.parseObject.objectId;
}

- (NSURL *)coverartThumbnail200URL {
    return [self fileURLForField:LWChannelFieldCoverartThumbnail200];
}

- (NSURL *)coverartURL {
    return [self fileURLForField:LWChannelFieldCoverart];
}

- (NSURL *)feedURL {
    return [self urlForField:LWChannelFieldRssFeedUrl];
}

- (NSString *)creator {
    return [self textForField:LWChannelFieldCreator];
}

- (NSString *)name {
    return [self textForField:LWChannelFieldName];
}

- (NSString *)email {
    return [self textForField:LWChannelFieldEmail];
}

- (NSString *)channelDescription {
    return [self textForField:LWChannelFieldDescription];
}

- (NSURL *)streamURL {
    return [self urlForField:LWChannelFieldStreamUrl];
}

- (LWChannelState)state {
#if TARGET_OS_IOS
    if (self.announcedState) return self.announcedState.integerValue;
#endif
    return [LWChannel channelStateForStateString:self.parseObject[LWChannelFieldState]];
}

- (LWStreamingBackend)streamingBackend {
    return [LWChannel streamingBackendForBackendString:self.parseObject[LWChannelFieldStreamingBackend]];
}

- (NSURL *)websiteURL {
    return [self urlForField:LWChannelFieldWebsiteUrl];
}

- (NSURL *)chatURL {
    return [self urlForField:LWChannelFieldChatUrl];
}

- (NSString *)twitterUsername {
    return [self textForField:LWChannelFieldTwitterUsername];
}

- (NSInteger)listenerCount {
#if TARGET_OS_IOS
    if (self.announcedListeners) return self.announcedListeners.integerValue;
#endif
    return [self numberForField:LWChannelFieldListenerCount].integerValue;
}

// While a broadcast state is provisional, later counts belong to that same broadcast.
// Keep them separate from the published object until the manager adopts a fresh result.
- (void)setListenerCount:(NSInteger)listenerCount {
#if TARGET_OS_IOS
    if (self.announcedState) {
        self.announcedListeners = @(listenerCount);
        return;
    }
#endif
    self.parseObject[LWChannelFieldListenerCount] = @(listenerCount);
}

- (NSInteger)followerCount {
#if TARGET_OS_IOS
    if (self.announcedFollowers) return self.announcedFollowers.integerValue;
#endif
    return [self numberForField:LWChannelFieldFollowerCount].integerValue;
}

- (void)setFollowerCount:(NSInteger)followerCount {
#if TARGET_OS_IOS
    if (self.announcedState) {
        self.announcedFollowers = @(followerCount);
        return;
    }
#endif
    self.parseObject[LWChannelFieldFollowerCount] = @(followerCount);
}

- (BOOL)isEnabled {
    return [self numberForField:LWChannelFieldIsEnabled].boolValue;
}

// MARK: - Activity

- (NSDate *)lastActivityAt {
    NSDate *recorded = [LWChannel dateForFieldValue:self.parseObject[LWChannelFieldLastActivityAt]];
    if (!recorded || !self.endOfBroadcast) return recorded ?: self.endOfBroadcast;
    return [recorded laterDate:self.endOfBroadcast];
}

- (void)broadcastEndedAt:(NSDate *)date {
    NSDate *end = date ?: NSDate.date;
    self.endOfBroadcast = self.endOfBroadcast ? [self.endOfBroadcast laterDate:end] : end;
}

+ (NSDate *)dateForFieldValue:(id)value {
    if ([value isKindOfClass:NSDate.class]) return value;
    if ([value isKindOfClass:NSDictionary.class]) value = value[@"iso"];
    if (![value isKindOfClass:NSString.class]) return nil;
    /// Parse writes milliseconds. Text from elsewhere can come without them.
    static NSISO8601DateFormatter *precise, *plain;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        precise = NSISO8601DateFormatter.new;
        precise.formatOptions |= NSISO8601DateFormatWithFractionalSeconds;
        plain = NSISO8601DateFormatter.new;
    });
    return [precise dateFromString:value] ?: [plain dateFromString:value];
}


// MARK: - Computed Properties

- (NSURL *)twitterURL {
    let username = self.twitterUsername;
    return username.length ? [NSURL URLWithString:[NSString stringWithFormat:@"https://twitter.com/%@", username]] : nil;
}

- (BOOL)isLive {
    return LWChannelStateIsOnAir(self.state);
}

// MARK: - Registrations of One Podcast

- (NSArray<LWChannel *> *)members {
    return @[self];
}

- (LWChannel *)leader {
    return self;
}

- (LWChannel *)playbackChannel {
    return self;
}

- (LWChannel *)memberWithId:(NSString *)channelId {
    return channelId && [self.channelId isEqualToString:channelId] ? self : nil;
}

- (BOOL)isFollowedInChannelIds:(NSSet<NSString *> *)channelIds {
    return self.channelId && [channelIds containsObject:self.channelId];
}

// MARK: - Debugging

- (NSString *)description {
    let desc = NSMutableString.new;
    [desc appendFormat:@"channelID: %@", self.channelId];
    if (self.creator) {
        [desc appendFormat:@", creator: %@", self.creator];
    }
    if (self.name) {
        [desc appendFormat:@", name: %@", self.name];
    }
    if (self.followerCount) {
        [desc appendFormat:@", name: %li", self.followerCount];
    }
    if (self.email) {
        [desc appendFormat:@", email: %@", self.email];
    }
    if (self.websiteURL) {
        [desc appendFormat:@", website: %@", self.websiteURL.absoluteString];
    }
    if (self.twitterURL) {
        [desc appendFormat:@", twitter: %@", self.twitterURL.absoluteString];
    }
    if (self.chatURL) {
        [desc appendFormat:@", chat: %@", self.chatURL.absoluteString];
    }
    if (self.streamURL) {
        [desc appendFormat:@", stream: %@", self.streamURL.absoluteString];
    }

    return desc;
}

// MARK: - NSCopying

- (id)copyWithZone:(NSZone *)zone {
    return [[[self class] alloc] initWithObject:self.parseObject];
}

@end
