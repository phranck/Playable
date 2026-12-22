//
//  Created by Frank Gregor on 28/02/2017.
//  Copyright © 2017 LAYERED. All rights reserved.
//

@class LWChannel;
@class LWChannelGridItem;

@protocol LWChannelGridItemDelegate <NSObject>
- (void)handlePlayPauseActionForGridItem:(LWChannelGridItem *)gridItem;
- (void)handleSubscribeActionForGridItem:(LWChannelGridItem *)gridItem;
@end

@interface LWChannelGridItem : NSCollectionViewItem

@property (nonatomic, weak) id<LWChannelGridItemDelegate> delegate;
@property (nonatomic, strong) LWChannel *channel;

/// The registration whose name and cover the item was given. It differs from the leader of `channel` once
/// another registration has taken the lead, which is when the item has to be written again.
@property (nullable, nonatomic, readonly) LWChannel *shownLeader;

@end
