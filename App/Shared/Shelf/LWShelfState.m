//
//  LWShelfState.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWShelfState.h"
#import "Macros.h"

const NSUInteger LWShelfCapacity = 20;
const int64_t LWShelfWholeText = -1;

@interface LWShelfState ()
@property (nonatomic, copy) NSArray<LWShelfPodcast *> *books;
@property (nonatomic, copy) NSDictionary<NSString *, LWShelfPodcast *> *podcasts;
@property (nonatomic) LWShelfPage openPage;
@property (nonatomic, copy, nullable) NSString *openID;
@property (nonatomic) int64_t openEpisode;
/// The podcast that was opened last. Outside the shelf it is the guest.
@property (nonatomic, copy, nullable) NSString *guestID;
/// Podcasts whose broadcast ended since the last action, each with whether its book was wide.
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSNumber *> *ended;
@end

@implementation LWShelfState

- (instancetype)init {
    if (!(self = [super init])) return nil;

    _books = @[];
    _podcasts = @{};
    _ended = NSMutableDictionary.new;

    return self;
}

- (LWShelfPodcast *)openBook {
    return self.openID ? self.podcasts[self.openID] : nil;
}

/// Whatever opens or closes a podcast takes the second sheet with it.
- (void)setOpenID:(NSString *)openID {
    _openID = [openID copy];
    _openEpisode = 0;
}

- (BOOL)isWide:(LWShelfPodcast *)podcast {
    if (self.suggestions) return NO;
    return LWShelfBroadcastIsAudible(podcast.broadcast) || self.ended[podcast.identifier].boolValue;
}

// MARK: - Suggestions

- (void)setSuggestions:(NSArray<NSString *> *)suggestions {
    _suggestions = [suggestions copy];
    [self fill];
}

- (BOOL)isSuggestion:(LWShelfPodcast *)podcast {
    return !podcast.subscribed && [self.suggestions containsObject:podcast.identifier];
}

// MARK: - Filling the shelf

- (void)updatePodcasts:(NSArray<LWShelfPodcast *> *)podcasts {
    let known = [NSMutableDictionary<NSString *, LWShelfPodcast *> dictionaryWithCapacity:podcasts.count];
    for (LWShelfPodcast *podcast in podcasts) known[podcast.identifier] = podcast;

    for (LWShelfPodcast *book in self.books) {
        if (known[book.identifier].broadcast != LWShelfBroadcastNone) {
            [self.ended removeObjectForKey:book.identifier];
        }
        else if (book.broadcast != LWShelfBroadcastNone) {
            self.ended[book.identifier] = @([self isWide:book]);
        }
    }

    self.podcasts = known;
    if (!self.openBook) self.openID = nil;
    [self fill];
}

/// How early a podcast is chosen. Lower comes first, and `NSNotFound` is not chosen at all.
- (NSInteger)rankOf:(LWShelfPodcast *)podcast {
    if (podcast.subscribed && podcast.broadcast != LWShelfBroadcastNone) return 0;
    if (self.ended[podcast.identifier]) return 0;
    if (podcast.pinned || [self isSuggestion:podcast]) return 1;
    if (!podcast.subscribed) return NSNotFound;
    return podcast.newEpisodes ? 2 : 3;
}

/// The last time something happened in a podcast. Among those with new episodes only these count.
- (NSDate *)momentOf:(LWShelfPodcast *)podcast {
    let episode = podcast.latestEpisode ?: NSDate.distantPast;
    return [self rankOf:podcast] == 2 ? episode : [episode laterDate:podcast.lastActivity ?: NSDate.distantPast];
}

- (void)fill {
    let candidates = [NSMutableArray<LWShelfPodcast *> array];
    for (LWShelfPodcast *podcast in self.podcasts.allValues) {
        if ([self rankOf:podcast] != NSNotFound) [candidates addObject:podcast];
    }
    [candidates sortUsingComparator:^NSComparisonResult(LWShelfPodcast *a, LWShelfPodcast *b) {
        let first = [self rankOf:a], second = [self rankOf:b];
        if (first != second) return first < second ? NSOrderedAscending : NSOrderedDescending;
        let latest = [[self momentOf:b] compare:[self momentOf:a]];
        return latest ?: [a.identifier compare:b.identifier];
    }];

    NSMutableArray<LWShelfPodcast *> *books = [[candidates subarrayWithRange:NSMakeRange(0, MIN(candidates.count, LWShelfCapacity))] mutableCopy];
    let guest = self.guestID ? self.podcasts[self.guestID] : nil;
    if (guest && ![books containsObject:guest]) [books addObject:guest];
    [books sortUsingComparator:^NSComparisonResult(LWShelfPodcast *a, LWShelfPodcast *b) {
        return [a.name localizedStandardCompare:b.name] ?: [a.identifier compare:b.identifier];
    }];
    self.books = books;
}

// MARK: - Opening and closing

/// What is open after everything was closed.
- (LWShelfPage)lowestPage { return self.suggestions ? LWShelfPageToday : LWShelfPageNone; }

- (void)togglePage:(LWShelfPage)page {
    let opens = page != LWShelfPageNone && page != self.openPage;
    self.openPage = opens ? page : self.lowestPage;
    self.openID = nil;
    if (opens) self.guestID = nil;
    [self releaseEndedBroadcasts];
}

- (void)toggleBook:(NSString *)identifier {
    if (!self.podcasts[identifier]) return;

    let opens = ![identifier isEqualToString:self.openID];
    self.openPage = opens ? LWShelfPageNone : self.lowestPage;
    self.openID = opens ? identifier : nil;
    if (opens) self.guestID = identifier;
    [self releaseEndedBroadcasts];
}

- (void)toggleEpisode:(int64_t)number {
    if (self.openID) self.openEpisode = number == self.openEpisode ? 0 : number;
    [self releaseEndedBroadcasts];
}

- (void)openEpisode:(int64_t)number ofPodcast:(NSString *)identifier {
    if (!self.podcasts[identifier]) return;

    if (![identifier isEqualToString:self.openID]) [self toggleBook:identifier];
    self.openEpisode = number;
}

- (BOOL)closeOneLevel {
    if (self.openEpisode) {
        [self toggleEpisode:0];
        return YES;
    }
    if (self.openPage == self.lowestPage && !self.openID) return NO;

    [self togglePage:LWShelfPageNone];
    return YES;
}

- (void)releaseEndedBroadcasts {
    [self.ended removeAllObjects];
    [self fill];
}

@end
