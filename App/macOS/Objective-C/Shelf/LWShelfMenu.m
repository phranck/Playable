//
//  LWShelfMenu.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWShelfMenu.h"
#import "Macros.h"

@implementation LWShelfMenu

+ (instancetype)menuForPodcast:(LWShelfPodcast *)podcast source:(id<LWShelfSource>)source {
    let menu = [[self alloc] initWithTitle:podcast.name];
    let identifier = podcast.identifier;

    if (LWShelfBroadcastIsAudible(podcast.broadcast)) {
        [menu add:[source.listeningID isEqualToString:identifier] ? NSLocalizedString(@"Pause", @"Menu of a book") : NSLocalizedString(@"Listen", @"Menu of a book")
             does:^{ [source toggleListening:identifier]; }];
    }
    [menu add:podcast.isSubscribed ? NSLocalizedString(@"Unsubscribe", @"Menu of a book") : NSLocalizedString(@"Subscribe", @"Menu of a book")
         does:^{ [source toggleSubscription:identifier]; }];
    [menu add:podcast.isPinned ? NSLocalizedString(@"Take out of Shelf", @"Menu of a book") : NSLocalizedString(@"Put in Shelf", @"Menu of a book")
         does:^{ [source togglePin:identifier]; }];

    let link = [source shareLinkOfPodcast:identifier];
    let website = podcast.website, chat = podcast.chat, twitter = podcast.twitter;
    if (link || website || chat || twitter) [menu addItem:NSMenuItem.separatorItem];
    if (link) {
        let share = [[NSSharingServicePicker alloc] initWithItems:@[link]].standardShareMenuItem;
        share.title = NSLocalizedString(@"Share", @"Menu of a book");
        [menu addItem:share];
    }
    if (website) [menu add:NSLocalizedString(@"Website", @"Menu of a book") does:^{ [NSWorkspace.sharedWorkspace openURL:website]; }];
    if (chat) [menu add:NSLocalizedString(@"Chat", @"Menu of a book") does:^{ [NSWorkspace.sharedWorkspace openURL:chat]; }];
    if (twitter) [menu add:NSLocalizedString(@"Twitter", @"Menu of a book") does:^{ [NSWorkspace.sharedWorkspace openURL:twitter]; }];
    return menu;
}

- (void)add:(NSString *)title does:(dispatch_block_t)action {
    let item = [[NSMenuItem alloc] initWithTitle:title action:@selector(carryOut:) keyEquivalent:@""];
    item.target = self;
    item.representedObject = action;
    [self addItem:item];
}

- (void)carryOut:(NSMenuItem *)item {
    dispatch_block_t action = item.representedObject;
    action();
}

@end
