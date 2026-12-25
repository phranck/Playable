//
//  Created by Frank Gregor on 01/03/2017.
//  Copyright © 2017 LAYERED. All rights reserved.
//

/**
 The handful of colours Playable decides for itself.

 Everything else comes straight from AppKit at the place it is used, because a system colour follows
 the appearance, the accent, and the accessibility settings for contrast on its own. Only a colour that
 carries a decision of the app's own belongs here.
 */
@interface NSColor (Playable)

/**
 The colour every label, icon and control in the player bar draws in.

 One colour for all of them, so the bar reads as a single row rather than as several controls that
 happen to sit beside one another.
 */
+ (NSColor *)playerForegroundColor;

/**
 The same colour for a control the pointer is resting on.

 It differs in weight rather than in hue, because a hover is a state of a control and not a different
 kind of thing.
 */
+ (NSColor *)playerForegroundHoverColor;

@end
