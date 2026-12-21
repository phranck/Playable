//
//  Created by Frank Gregor on 28/02/2017.
//  Copyright © 2017 LAYERED. All rights reserved.
//

@class LWChannel;
@class LWPlayerPlayPauseButton;

@interface LWChannelGridItemControlView : NSView

@property (nonatomic, weak) LWChannel *channel;
@property (nonatomic, readonly) LWPlayerPlayPauseButton *playPauseButton;
@property (nonatomic, readonly) NSButton *subscribeButton;

/// Hands the podcast's address to whatever the system offers, which includes copying it.
@property (nonatomic, readonly) NSButton *shareButton;

/**
 Whether the sharing menu is open.

 The menu hangs off the share button, so taking this view away whilst it is open takes the menu with
 it. Anything that tears the overlay down on the pointer leaving has to ask this first, because
 reaching the menu means leaving the card it is anchored to.
 */
@property (nonatomic, readonly, getter=isShowingShareMenu) BOOL showingShareMenu;

/// Run when the sharing menu closes, whether something was chosen or nothing was.
@property (nonatomic, copy) void (^shareMenuDidCloseHandler)(void);

@end
