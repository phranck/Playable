#import "LWPodcastPresentation.h"
#import "LWAppLanguage.h"

/**
 Limits external navigation to web destinations with a host and no embedded credentials.
 @param links Ordered actions for the current channel.
 @param url Optional link supplied by the catalog.
 @param title Localized destination name.
 @param symbol System glyph shown before the title.
 */
static void LWAppendLink(NSMutableArray<UIAction *> *links, NSURL *url, NSString *title, NSString *symbol) {
    if (!url.host.length || url.user || url.password || ![@[@"https", @"http"] containsObject:url.scheme.lowercaseString]) return;
    [links addObject:[UIAction actionWithTitle:title image:[UIImage systemImageNamed:symbol] identifier:nil handler:^(__kindof UIAction *action) {
        [UIApplication.sharedApplication openURL:url options:@{} completionHandler:nil];
    }]];
}

@implementation LWChannel (PodcastPresentation)

- (NSString *)audienceText {
    if (self.isLive) {
        return [[NSString alloc] initWithFormat:NSLocalizedString(@"%ld listeners", @"Current audience") locale:LWAppLanguage.locale, (long)self.listenerCount];
    }
    return [[NSString alloc] initWithFormat:NSLocalizedString(@"%ld followers", @"Podcast followers") locale:LWAppLanguage.locale, (long)self.followerCount];
}

- (NSString *)badgeText {
    switch (self.state) {
        case LWChannelStatePreshow: return NSLocalizedString(@"Preshow", @"Broadcast state");
        case LWChannelStateLive: return NSLocalizedString(@"Live", @"Broadcast state");
        case LWChannelStateBreak: return NSLocalizedString(@"Break", @"Broadcast state");
        case LWChannelStatePostShow: return NSLocalizedString(@"Postshow", @"Broadcast state");
        case LWChannelStateOnline: return NSLocalizedString(@"Online", @"Broadcast state");
        case LWChannelStateTest: return NSLocalizedString(@"Test", @"Broadcast state");
        case LWChannelStateOffline:
        case LWChannelStateUndefined: return nil;
    }
}

- (NSArray<UIAction *> *)podcastLinks {
    /// Only actual destinations occupy space in the group.
    NSMutableArray<UIAction *> *links = NSMutableArray.new;
    LWAppendLink(links, self.websiteURL, NSLocalizedString(@"Website", @"Podcast link"), @"safari");
    if ([LWChannel podcastTextFromValue:self.twitterUsername]) {
        LWAppendLink(links, self.twitterURL, NSLocalizedString(@"Twitter", @"Podcast link"), @"at");
    }
    LWAppendLink(links, self.chatURL, NSLocalizedString(@"Chat", @"Podcast link"), @"bubble.left");
    return links.copy;
}

@end
