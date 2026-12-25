//
//  LWLiveMatcher.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWChannel.h"
#import "LWLibraryPodcast.h"
#import "LWLiveMatcher.h"
#import "LWPodcastGrouping.h"

@implementation LWLiveMatcher {
    NSDictionary<NSString *, LWPodcastIdentity *> *_identities;
}

/// What identifies a podcast, from the last time where nothing has changed.
- (LWPodcastIdentity *)identityOf:(NSString *)identifier name:(NSString *)name website:(NSURL *)website feed:(NSURL *)feed
                             into:(NSMutableDictionary<NSString *, LWPodcastIdentity *> *)present {
    LWPodcastIdentity *identity = _identities[identifier];
    if (![identity matchesName:name website:website.absoluteString feed:feed.absoluteString]) {
        identity = [[LWPodcastIdentity alloc] initWithIdentifier:identifier name:name website:website.absoluteString feed:feed.absoluteString];
    }
    return present[identifier] = identity;
}

- (NSDictionary<NSString *, NSString *> *)matchesOf:(NSArray<LWLibraryPodcast *> *)podcasts among:(NSArray<LWChannel *> *)channels {
    if (!podcasts.count || !channels.count) return @{};

    NSMutableDictionary *present = [NSMutableDictionary dictionaryWithCapacity:podcasts.count + channels.count];
    NSMutableDictionary<NSString *, NSString *> *feeds = NSMutableDictionary.new, *websites = NSMutableDictionary.new, *names = NSMutableDictionary.new;
    for (LWChannel *channel in channels) {
        for (LWChannel *member in channel.members) {
            LWPodcastIdentity *identity = [self identityOf:member.channelId name:member.name website:member.websiteURL feed:member.feedURL into:present];
            if (identity.feedKey && !feeds[identity.feedKey]) feeds[identity.feedKey] = channel.channelId;
            if (identity.websiteKey && !websites[identity.websiteKey]) websites[identity.websiteKey] = channel.channelId;
            if (identity.nameKey && !names[identity.nameKey]) names[identity.nameKey] = channel.channelId;
        }
    }

    NSCountedSet<NSString *> *shared = NSCountedSet.new;
    for (LWLibraryPodcast *podcast in podcasts) {
        NSString *website = [self identityOf:podcast.identifier name:podcast.name website:podcast.website feed:podcast.feed into:present].websiteKey;
        if (website) [shared addObject:website];
    }
    NSMutableDictionary *matches = NSMutableDictionary.new;
    for (LWLibraryPodcast *podcast in podcasts) {
        LWPodcastIdentity *identity = present[podcast.identifier];
        NSString *match = identity.feedKey ? feeds[identity.feedKey] : nil;
        if (!match && identity.websiteKey && [shared countForObject:identity.websiteKey] == 1) match = websites[identity.websiteKey];
        if (!match && identity.nameKey) match = names[identity.nameKey];
        matches[podcast.identifier] = match;
    }
    _identities = present;
    return matches;
}

@end
