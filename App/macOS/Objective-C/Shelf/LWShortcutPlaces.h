//
//  LWShortcutPlaces.h
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <AppKit/AppKit.h>
#import "LWShortcutBadge.h"

@class LWShelfPlayerView, LWShelfView;

NS_ASSUME_NONNULL_BEGIN

/**
 Finds the place of every badge at the thing its shortcut acts on.

 Whilst any of these things moves, there is no badge at all, so none ever stands beside its target.

 Badges on spines stand in one row below the names. None of them ever covers a name or a cover. Where that is
 not possible, there is no badge.
 */
@interface LWShortcutPlaces : NSObject

/**
 The places of one moment.

 @param shelf  The shelf.
 @param player Its player, or `nil`.
 @param digits Tells the ID of the podcast at a digit, or `nil`.
 @return The finder.
 */
- (instancetype)initWithShelf:(LWShelfView *)shelf player:(nullable LWShelfPlayerView *)player
                       digits:(NSString *_Nullable (^)(NSInteger digit))digits NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

/**
 The places of badges.

 @param shortcuts What to show, the most important ones first. A later one gives way to those before.
 @return One spot for each shortcut whose target is seen and has room, and none during a motion.
 */
- (NSArray<LWShortcutSpot *> *)spotsForShortcuts:(NSArray<LWShortcut *> *)shortcuts;

@end

NS_ASSUME_NONNULL_END
