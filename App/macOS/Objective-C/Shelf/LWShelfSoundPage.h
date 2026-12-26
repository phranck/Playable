//
//  LWShelfSoundPage.h
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWPlayerPage.h"

@class LWShelfSound;

NS_ASSUME_NONNULL_BEGIN

/**
 The page of the player on which the listener chooses where the sound goes and how loud it is.

 A bar somebody drags stays the same view through every `-refresh`.
 */
@interface LWShelfSoundPage : LWPlayerPage

/**
 A page without a size.

 @param sound The outputs and their volumes. The page takes over nothing from it, `-refresh` shows it.
 @return The page.
 */
- (instancetype)initWithSound:(LWShelfSound *)sound NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithTitle:(NSString *)title NS_UNAVAILABLE;

@end

NS_ASSUME_NONNULL_END
