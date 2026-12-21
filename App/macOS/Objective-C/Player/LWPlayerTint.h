//
//  Created by Frank Gregor on 18/09/2026.
//  Copyright © 2026 LAYERED. All rights reserved.
//

/**
 What colour the player is in, and what colour anything in it is drawn in.

 One object answers for the whole bar, because a button and the analyser beside it have to agree, and
 two views working the same thing out from the same setting is two chances to disagree. Everything in
 the bar asks here and nothing keeps a colour of its own.

 What it answers follows two things: the setting under Settings/General, and the cover of whatever is
 playing. A change to either posts LWDidChangePlayerTintNotification.
 */
@interface LWPlayerTint : NSObject

+ (nonnull instancetype)sharedTint;

/**
 The colour the bar is painted in, or nil where the player keeps the look it has always had.

 Nil whilst tinting is switched off, and whilst it follows the cover and nothing is playing.
 */
@property (nullable, nonatomic, readonly) NSColor *color;

/**
 The same colour, lifted until it reads on a surface wearing it.

 What the menu bar panel draws its analyser in: the card there carries the tint as a wash, and bars in
 the very same colour are bars nobody can see. Nil where there is no tint.
 */
@property (nullable, nonatomic, readonly) NSColor *brightColor;

/** What every label, symbol and control in the bar is drawn in, so it reads on whatever is behind it. */
@property (nonnull, nonatomic, readonly) NSColor *foregroundColor;

/** The same for a control the pointer is resting on, which differs in weight rather than in hue. */
@property (nonnull, nonatomic, readonly) NSColor *hoverForegroundColor;

/**
 Takes the colour of the podcast now playing from its cover.

 Called with the artwork as it arrives, which is where the player already has it, so nothing is fetched
 or decoded twice. Pass nil when nothing is playing.

 @param cover The artwork of what is playing, or nil.
 */
- (void)takeColorFromCover:(nullable NSImage *)cover;

@end

/// Posted when the player's colour changes, by the setting or by a different podcast being played.
FOUNDATION_EXPORT NSString *_Nonnull const LWDidChangePlayerTintNotification;
