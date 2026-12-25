//
//  Created by Frank Gregor on 18/09/2026.
//  Copyright © 2026 LAYERED. All rights reserved.
//

/**
 The measurements the menu bar panel is built to.

 Taken from beam, which took them from musiccloud, so that the menu bar panels of applications by the
 same hand feel like applications by the same hand. Gathered here because a single value out of step is
 only visible with two panels open at once.
 */

/// The gap between two cards.
FOUNDATION_EXPORT const CGFloat kLWStatusMenuSpacing;

/**
 What the panel keeps between the cards and its own edge.

 Wider than the gap between cards, and not for looks. Glass samples an area larger than the view that
 carries it, and a window's backdrop stops at the window, so a card sitting near the edge has its
 sampling clipped and its edge comes out as a hard step instead of a refracted one. Measured: a window
 flush to the glass steps straight from the background to the body, and one with room around it
 darkens over three rows into it.

 How much room it actually takes was not measured, because every attempt put the test windows over
 different parts of the desktop and measured the wallpaper instead. This is enough to be clear of the
 edge and no more precise than that.
 */
FOUNDATION_EXPORT const CGFloat kLWStatusMenuPanelInset;

/// How wide the panel stands.
FOUNDATION_EXPORT const CGFloat kLWStatusMenuWidth;

/// The rounding of a card.
FOUNDATION_EXPORT const CGFloat kLWStatusMenuCardCornerRadius;

/// What a card keeps between its edge and what it holds.
FOUNDATION_EXPORT const CGFloat kLWStatusMenuCardPadding;

/// What the card holding the podcasts keeps instead, which is less: its rows carry room of their own.
FOUNDATION_EXPORT const CGFloat kLWStatusMenuListCardPadding;

/// The rounding a row standing against that card's inner edge takes, which is the card's own less the
/// distance to it. That is what holds the gap between the two curves the same the whole way round.
FOUNDATION_EXPORT const CGFloat kLWStatusMenuInnerCornerRadius;

/**
 The size macOS sets a menu in, which is the size the panel reads at.

 Asked of NSFont rather than written down, so it follows the system if the menu font ever changes. The
 typeface stays Playable's own, because the panel is Playable's; only the size comes from the menu.
 */
FOUNDATION_EXPORT CGFloat LWStatusMenuFontSize(void);

/// The size of a line that qualifies the one above it.
FOUNDATION_EXPORT CGFloat LWStatusMenuSecondaryFontSize(void);


/**
 A floating card holding one group of things.

 The panel itself is transparent and only the cards carry material, which is what gives them the look
 of floating above whatever is behind the panel rather than sitting inside a window.

 Which material that is follows the system. On macOS 26 and later it is glass, which is what the
 system draws its own floating things in from that release on. Before that it is the material a
 popover carries, which is what the system drew them in then. Neither is imitated: each is the one
 AppKit offers on the release it runs on.
 */
@interface LWStatusMenuCard : NSView

+ (nonnull instancetype)card;

/**
 What the card holds, laid out one under the other inside the padding.

 Anything added here spans the card, so a row does not have to be told how wide it is.
 */
@property (nonnull, nonatomic, readonly) NSStackView *contentStack;

/**
 A colour washed over the card's material, or nil for the material alone.

 What the mini player uses to take the colour of whatever is playing, the way the player bar in the
 window does.
 */
@property (nullable, nonatomic, strong) NSColor *washColor;

/**
 What the card keeps between its edge and what it holds.

 kLWStatusMenuCardPadding on every side unless it is set, which the cards along the foot do because
 three of them share the width of the panel.
 */
@property (nonatomic, assign) NSEdgeInsets contentInsets;

/**
 Puts a view in the card.

 @param view   What to show.
 @param height How tall it stands. Pass 0 to leave it to the view itself, which is what a label that
               may wrap needs.
 */
- (void)addContentView:(nonnull NSView *)view height:(CGFloat)height;

@end


/**
 Something the panel can do, drawn as a symbol above its name.

 Stacked rather than side by side, because these sit along the foot of the panel next to one another,
 and a row of stacked pairs stays readable where a row of symbols with labels beside them does not.
 */
@interface LWStatusMenuActionCard : LWStatusMenuCard

/**
 A card offering one action.

 @param symbolName The SF Symbol shown above the name.
 @param title      What it does, in a word, already localized.
 @return The card, ready to go along the foot of the panel.
 */
+ (nonnull instancetype)cardWithSymbolNamed:(nonnull NSString *)symbolName title:(nonnull NSString *)title;

/** Run when the card is clicked. */
@property (nullable, nonatomic, copy) void (^actionHandler)(void);

@end
