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

@end
