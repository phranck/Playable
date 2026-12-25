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

// MARK: - Title bar




// MARK: - Account status

/** The ring around the avatar whilst somebody is signed in. */
+ (NSColor *)userLoggedInStatusColor;

/** The ring around the avatar whilst nobody is. */
+ (NSColor *)userLoggedOutStatusColor;


// MARK: - Subscriptions

/** The star on a subscribed podcast, and the button that puts it there. */
+ (NSColor *)subscriptionColor;


// MARK: - Channel detail

/**
 The line round the panel that opens under a podcast, arrow included.

 Brighter than a separator, because it traces a panel that floats above the grid rather than dividing
 two things that sit side by side.
 */
+ (NSColor *)channelDetailBorderColor;


// MARK: - Player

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

/**
 The part of the volume slider that is not filled in.

 The same colour again, faint enough to read as a groove behind the filled part.
 */

/**
 The rim around a badge on a cover, which separates it from the ring of window backdrop beyond it.

 A dark grey in the light appearance and white in the dark one, because that ring is the window's own
 material and changes with it: a white rim in the light appearance disappears into the very thing it
 is there to stand against.

 Playable's own rather than a system colour, because AppKit offers no opaque foreground colour between
 black and white. `labelColor` and the ones below it are softer only through alpha, and a rim that
 lets the cover through is not doing the one thing it is for.

 What sits on a badge rather than around it stays white in both, since it answers to the colour
 beneath it and that does not change with the appearance.
 */
+ (NSColor *)badgeOutlineColor;

/**
 The same colour, taken down in HSL until white text on it is readable.

 A badge writes in white on whatever colour it is given, and a system colour at full strength is not
 dark enough for that: the system yellow carries a contrast ratio of 1.51 against white, where normal
 text wants 4.5. Lightness comes down in steps until the ratio is met and stops there, so a colour that
 is nearly dark enough already is barely touched whilst yellow travels a long way.

 A ratio rather than a fixed scale, because one scale would take red as far as yellow and leave yellow
 unreadable anyway, and because this goes on holding when a system colour shifts under us.

 Resolved inside the appearance being drawn, since the system colours differ between the two. A layer
 holds a `CGColor` rather than a dynamic colour, so anything drawing into one has to ask again when the
 appearance changes.
 */
- (NSColor *)readableUnderWhiteText;

@end
