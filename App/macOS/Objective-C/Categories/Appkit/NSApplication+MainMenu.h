//
//  Created by Frank Gregor on 04.12.17.
//  Copyright © 2017 LAYERED. All rights reserved.
//

@interface NSApplication (MainMenu)

- (void)populateMainMenu;

@property (nonnull, nonatomic, readonly) NSMenuItem *subscribedPodcastsMenuItem;

@end
