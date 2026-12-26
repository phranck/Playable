//
//  Created by Frank Gregor on 18/09/2026.
//  Copyright © 2026 LAYERED. All rights reserved.
//

/**
 What colour the player in the menu bar is in, and what colour anything in it is drawn in.

 One object answers for all of it, because a button and the analyser beside it have to agree.

 What it answers follows two things: the setting, and the cover of whatever is playing. A change that
 is seen posts LWDidChangePlayerTintNotification.
 */
@interface LWPlayerTint : NSObject

+ (nonnull instancetype)sharedTint;

/** The colour of the cover, or nil whilst the player is neutral or nothing is playing. */
@property (nullable, nonatomic, readonly) NSColor *color;

/** Black or white, whichever reads on that colour. Nil without one. */
@property (nullable, nonatomic, readonly) NSColor *foregroundColor;

/** The same for a control the pointer is resting on, which differs in weight rather than in hue. */
@property (nullable, nonatomic, readonly) NSColor *hoverForegroundColor;

/**
 Takes the colour of the podcast now playing.

 @param color The colour the shelf took from its cover, or nil when nothing is playing.
 */
- (void)takeColor:(nullable NSColor *)color;

@end

/// Posted when the player's colour changes, by the setting or by a different podcast being played.
FOUNDATION_EXPORT NSString *_Nonnull const LWDidChangePlayerTintNotification;
