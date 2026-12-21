//
//  Created by Frank Gregor on 27/06/2017.
//  Copyright © 2017 LAYERED. All rights reserved.
//

#import "LWChannel.h"

@class LWChannelGridItemControlView;
@class LWGridItemBadgeView;

@interface LWChannelGridItemView : NSView

@property (nonatomic, readonly) NSView *imageContainer;
@property (nonatomic, readonly) NSImageView *imageView;

/** The mark on the cover's top right corner that says the podcast is subscribed. Hidden until it is. */
@property (nonatomic, readonly) LWGridItemBadgeView *subscriptionBadge;

/** The word under that mark, on the same edge, saying what state the podcast is in. Hidden until it has one. */
@property (nonatomic, readonly) LWGridItemBadgeView *stateBadge;

/**
 Says what state the podcast is in.

 @param state    Anything but `offline` and `undefined`, which hide the badge instead: they are the
                 absence of a state rather than one of them.
 @param animated Whether the badge travels in and out, as with the followed mark.
 */
- (void)setChannelState:(LWChannelState)state animated:(BOOL)animated;

/**
 Shows or hides that mark.

 @param visible  Whether the podcast is subscribed.
 @param animated Whether the badge grows out of its own middle on the way in and back into it on the
                 way out. A recycled item takes its badge without that.
 */
- (void)setSubscriptionBadgeVisible:(BOOL)visible animated:(BOOL)animated;
@property (nonatomic, readonly) NSTextField *textField;
@property (nonatomic, readonly) NSTextField *channelStatusLabel;
@property (nonatomic, strong) LWChannelGridItemControlView *controlView;
@property (nonatomic, assign) BOOL trackingAreaEnabled;

@end
