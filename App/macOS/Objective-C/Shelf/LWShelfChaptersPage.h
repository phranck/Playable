//
//  LWShelfChaptersPage.h
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWPlayerPage.h"
#import "LWShelfControl.h"

@class LWShelfPlayer;

NS_ASSUME_NONNULL_BEGIN

/// One chapter of the episode that is played. Pressing it goes to its beginning.
@interface LWChapterRow : LWShelfControl

/// Whether it is heard right now.
@property (nonatomic, readonly) BOOL isCurrent;

/// Whether it was heard before. It is paler then.
@property (nonatomic, readonly) BOOL isPast;

/// How far it is heard, from 0 to 1. Only the current one shows it.
@property (nonatomic, readonly) double heard;

@end

/// The page of the player with the chapters of the episode.
@interface LWShelfChaptersPage : LWPlayerPage

/**
 A page without a size.

 @param player Knows the chapters and goes to them.
 @return The page. `-refresh` fills it.
 */
- (instancetype)initWithPlayer:(LWShelfPlayer *)player NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithTitle:(NSString *)title NS_UNAVAILABLE;

/// The chapters from top to bottom.
@property (nonatomic, copy, readonly) NSArray<LWChapterRow *> *rows;

/// Shows only the time that went on.
- (void)refreshTime;

@end

NS_ASSUME_NONNULL_END
