//
//  LWShelfWords.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWShelfWords.h"
#import "LWAppLanguage.h"
#import "LWShelfPlayerWords.h"
#import "LWShelfState.h"
#import "Macros.h"

@implementation LWShelfWords

/// Hours and minutes in words, short for print and in full for VoiceOver.
+ (NSString *)lengthFrom:(NSDate *)start to:(NSDate *)now style:(NSDateComponentsFormatterUnitsStyle)style {
    let minutes = (NSInteger)MAX(0, [now timeIntervalSinceDate:start] / 60);
    if (style == NSDateComponentsFormatterUnitsStyleFull) return [LWAppLanguage textOfDuration:minutes * 60.0];
    return [self textOfLength:minutes * 60.0];
}

+ (NSString *)textOfLength:(NSTimeInterval)seconds {
    let minutes = (NSInteger)MAX(0, seconds / 60);
    if (minutes < 60) return [NSString stringWithFormat:NSLocalizedString(@"%ld min", @"Length of a broadcast"), minutes];

    return [NSString stringWithFormat:NSLocalizedString(@"%ld h %ld min", @"Length of a broadcast"), minutes / 60, minutes % 60];
}

+ (NSString *)restOfLength:(NSTimeInterval)seconds {
    return [NSString stringWithFormat:NSLocalizedString(@"%@ left", @"Rest of an episode"), [self textOfLength:ceil(MAX(0, seconds) / 60) * 60]];
}

+ (NSString *)noteOfPodcast:(LWShelfPodcast *)podcast now:(NSDate *)now style:(NSDateComponentsFormatterUnitsStyle)style {
    switch (podcast.broadcast) {
        case LWShelfBroadcastNone: return nil;
        case LWShelfBroadcastSoon: return NSLocalizedString(@"Live soon", @"Addition on a spine");
        case LWShelfBroadcastBreak: return NSLocalizedString(@"Taking a break", @"Addition on a spine");
        case LWShelfBroadcastEnding: return NSLocalizedString(@"Fading out", @"Addition on a spine");
        case LWShelfBroadcastLive:
            if (!podcast.liveSince) return nil;
            return [NSString stringWithFormat:NSLocalizedString(@"Live for %@", @"Addition on a spine"),
                    [self lengthFrom:podcast.liveSince to:now style:style]];
    }
}

+ (NSString *)noteOfPodcast:(LWShelfPodcast *)podcast now:(NSDate *)now {
    return [self noteOfPodcast:podcast now:now style:NSDateComponentsFormatterUnitsStyleShort];
}

+ (NSString *)stateOfPodcast:(LWShelfPodcast *)podcast now:(NSDate *)now {
    static NSRelativeDateTimeFormatter *distance;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        distance = NSRelativeDateTimeFormatter.new;
        distance.dateTimeStyle = NSRelativeDateTimeFormatterStyleNamed;
    });
    // The language may have changed since the last call.
    if (![distance.locale isEqual:LWAppLanguage.locale]) distance.locale = LWAppLanguage.locale;

    if (podcast.broadcast != LWShelfBroadcastNone) return [self noteOfPodcast:podcast now:now] ?: NSLocalizedString(@"Live", @"State of a podcast");
    if (!podcast.lastActivity) return nil;

    // A clock that is a little late must not put the last broadcast into the future.
    let last = [podcast.lastActivity earlierDate:now];
    return [NSString stringWithFormat:NSLocalizedString(@"Last active %@", @"Fact about a podcast"), [distance localizedStringForDate:last relativeToDate:now]];
}

+ (NSString *)actionOfSubscriptionTo:(LWShelfPodcast *)podcast {
    return podcast.isSubscribed ? NSLocalizedString(@"Unsubscribe from this podcast", @"Grid item overlay symbol")
                                : NSLocalizedString(@"Subscribe to this podcast", @"Grid item overlay symbol");
}

+ (NSString *)broadcastOfPodcast:(LWShelfPodcast *)podcast now:(NSDate *)now {
    if (podcast.broadcast == LWShelfBroadcastNone) return nil;

    let state = [self stateOfPodcast:podcast now:now], listeners = [LWShelfPlayerWords textOfListeners:podcast.listeners];
    return listeners.length ? [@[state, listeners] componentsJoinedByString:@", "] : state;
}

+ (NSString *)followersOfPodcast:(LWShelfPodcast *)podcast {
    if (podcast.followers < 1) return nil;
    if (podcast.followers == 1) return NSLocalizedString(@"1 subscriber", @"Fact about a podcast");

    let count = [LWAppLanguage textOfNumber:@(podcast.followers) style:NSNumberFormatterDecimalStyle];
    return [NSString stringWithFormat:NSLocalizedString(@"%@ subscribers", @"Fact about a podcast"), count];
}

+ (NSString *)factsOfPodcast:(LWShelfPodcast *)podcast now:(NSDate *)now {
    let facts = [NSMutableArray<NSString *> new];
    let state = [self broadcastOfPodcast:podcast now:now] ?: [self stateOfPodcast:podcast now:now];
    if (state) [facts addObject:state];
    let followers = [self followersOfPodcast:podcast];
    if (followers) [facts addObject:followers];
    return [facts componentsJoinedByString:@", "];
}

+ (NSString *)labelOfPodcast:(LWShelfPodcast *)podcast now:(NSDate *)now {
    let parts = [NSMutableArray<NSString *> arrayWithObject:podcast.name];
    var note = [self noteOfPodcast:podcast now:now style:NSDateComponentsFormatterUnitsStyleFull];
    if (podcast.broadcast == LWShelfBroadcastLive && !note) note = NSLocalizedString(@"Live", @"State of a podcast");
    if (note) [parts addObject:note];
    let listeners = [LWShelfPlayerWords textOfListeners:podcast.listeners];
    if (note && listeners.length) [parts addObject:listeners];
    if (podcast.newEpisodes && podcast.broadcast == LWShelfBroadcastNone) {
        [parts addObject:podcast.newEpisodes == 1 ? NSLocalizedString(@"1 new episode", @"VoiceOver, state of a podcast")
                       : [NSString stringWithFormat:NSLocalizedString(@"%lu new episodes", @"VoiceOver, state of a podcast"), podcast.newEpisodes]];
        if (podcast.latestTitle) [parts addObject:podcast.latestTitle];
    }
    if (podcast.pinned) [parts addObject:NSLocalizedString(@"In Shelf", @"Button on a front")];

    return [parts componentsJoinedByString:@", "];
}

+ (NSString *)initialOfPodcast:(NSString *)name {
    return name.length ? [[name substringWithRange:[name rangeOfComposedCharacterSequenceAtIndex:0]] uppercaseStringWithLocale:LWAppLanguage.locale] : @"";
}

+ (NSString *)nameOfPage:(NSInteger)page {
    switch ((LWShelfPage)page) {
        case LWShelfPageNone: return @"";
        case LWShelfPageToday: return NSLocalizedString(@"Today", @"Fixed spine");
        case LWShelfPageSettings: return NSLocalizedString(@"Settings", @"Fixed spine");
        case LWShelfPageAllPodcasts: return NSLocalizedString(@"All Podcasts", @"Fixed spine");
        case LWShelfPageBrowse: return NSLocalizedString(@"Browse", @"Fixed spine");
        case LWShelfPageSearch: return NSLocalizedString(@"Search", @"Fixed spine");
    }
}

@end
