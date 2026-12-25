//
//  LWPodcastGrid.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWPodcastGrid.h"
#import "Macros.h"

@implementation LWPodcastGrid

- (NSArray<LWShelfPodcast *> *)podcasts { return self.items; }
- (void)setPodcasts:(NSArray<LWShelfPodcast *> *)podcasts { self.items = podcasts; }

- (id<NSCopying>)keyOfItem:(LWShelfPodcast *)podcast { return podcast.identifier; }

- (void)showItem:(LWShelfPodcast *)podcast in:(LWPodcastCell *)cell {
    cell.podcast = podcast;
    if (self.prepare) self.prepare(cell);
}

- (NSView *)focusTargetOf:(LWPodcastCell *)cell { return cell.hotspot; }

@end
