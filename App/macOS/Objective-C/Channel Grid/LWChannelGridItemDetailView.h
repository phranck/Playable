//
//  Created by Frank Gregor on 20/03/2017.
//  Copyright © 2017 LAYERED. All rights reserved.
//

@class LWChannel;
@class LWChannelGridItemDetailView;

@protocol LWChannelGridItemDetailViewDelegate <NSObject>
@optional
- (void)gridItemDetailViewShouldClose:(LWChannelGridItemDetailView *)detailView;
@end


@interface LWChannelGridItemDetailView : NSView <NSCollectionViewElement>

@property (nonatomic, weak) LWChannel *channel;

/// The registration whose text and cover the panel was built from.
@property (nullable, nonatomic, weak, readonly) LWChannel *shownLeader;

/// The day of the latest activity as the panel shows it, or `nil` without one.
@property (nullable, nonatomic, copy, readonly) NSString *shownActivityDay;
@property (nonatomic, assign) NSRect selectedItemFrame;                                     // this property is bind to LWChannelGridFlowLayout.selectedItemFrame and uses LWSelectedItemFrameKeyPath constant
@property (nonatomic, weak) id<LWChannelGridItemDetailViewDelegate> delegate;
@property (nonatomic, readonly) NSView *container;

@end
