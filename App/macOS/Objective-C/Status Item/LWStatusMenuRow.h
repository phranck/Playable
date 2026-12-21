//
//  Created by Frank Gregor on 18/09/2026.
//  Copyright © 2026 LAYERED. All rights reserved.
//

@class LWChannel;

/**
 A row in the menu bar panel. It lights up whilst the pointer rests on it and reports a click.

 Subclasses put the content in. What they share sits here, because a panel whose rows highlighted
 differently would read as several lists stacked on top of one another.
 */
@interface LWStatusMenuRow : NSView

/** Run when the row is clicked. */
@property (nullable, nonatomic, copy) void (^actionHandler)(void);

@end


/**
 One podcast on air: its cover, its name, who makes it and how many are listening.

 The listener figure keeps itself current, because it arrives over the live connection whilst the panel
 stands open and rebuilding the whole panel for a number would take the row out from under the pointer.
 */
@interface LWStatusMenuChannelRow : LWStatusMenuRow

/**
 A row for this podcast.

 @param channel The podcast to show.
 @return The row, ready to go into the panel.
 */
+ (nonnull instancetype)rowForChannel:(nonnull LWChannel *)channel;

/** The podcast this row stands for. */
@property (nonnull, nonatomic, readonly) LWChannel *channel;

/** Whether this is the podcast the player has on, which is what the row marks in the accent colour. */
@property (nonatomic, assign, getter=isPlaying) BOOL playing;

@end


/** One thing the panel can do, such as opening the window. */
@interface LWStatusMenuActionRow : LWStatusMenuRow

/**
 A row offering an action.

 @param title What it does, already localized.
 @return The row, ready to go into the panel.
 */
+ (nonnull instancetype)rowWithTitle:(nonnull NSString *)title;

@end


/** How tall a podcast stands in the panel, which is what the list is measured in. */
FOUNDATION_EXPORT const CGFloat kLWStatusMenuChannelRowHeight;

/** How tall a row offering an action stands. */
FOUNDATION_EXPORT const CGFloat kLWStatusMenuActionRowHeight;
