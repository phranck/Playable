//
//  LWShelfView.h
//  The whole content of the shelf window.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <AppKit/AppKit.h>
#import "LWShelfSource.h"
#import "LWShelfState.h"

NS_ASSUME_NONNULL_BEGIN

/// What a player adopts whose levels lie above those of the shelf.
@protocol LWShelfLevels <NSObject>

/// Whether anything can be closed.
@property (nonatomic, readonly) BOOL isOpen;

/// Closes exactly one level and tells whether there was one.
- (BOOL)closeOneLevel;

/// Whether the space key presses something in the player that was reached with the keyboard.
@property (nonatomic, readonly) BOOL pressesFocus;

@optional

/**
 Takes the room for the player, which has changed or has only been arranged anew. A player with this method covers the whole
 shelf and moves its parts itself, together with the right rail and in the same time. Any other player gets the room as its frame.

 @param room       The room at the right edge, in points of the shelf. It has no width where nothing is to be seen.
 @param isAnimated Whether the shelf glides.
 */
- (void)takeRoom:(CGRect)room animated:(BOOL)isAnimated;

@end

/**
 Creates what stands in a sheet. It is called each time the sheet opens, so nothing of a closed page stays in memory.
 Only the page behind a book waits as it is until the book leads back to it or something else opens.

 The view gets the size of the whole sheet. The heading stands above it at the upper left, `LWSpineSheetMargin` from
 both edges, and leaves the room from `LWSpineSheetTop` on.
 */
typedef NSView *_Nonnull (^LWShelfContentProvider)(void);

/**
 Distributes the width of the window, moves all spines in one go and keeps at most one thing open.

 `LWShelfState` decides what is open and `LWShelfLayout` where it stands. This view only shows both.
 */
@interface LWShelfView : NSView

/**
 A shelf with everything closed.

 @param source Delivers the podcasts and carries out what the listener asks for. The shelf takes over its `didChange`.
 @return The shelf without a size.
 */
- (instancetype)initWithSource:(id<LWShelfSource>)source NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithFrame:(NSRect)frame NS_UNAVAILABLE;
- (instancetype)initWithCoder:(NSCoder *)coder NS_UNAVAILABLE;

/// Whether nothing moves. Follows "Reduce motion" of macOS and can be set for tests.
@property (nonatomic) BOOL prefersNoMotion;

/// Shows a page of a podcast. The browser of the system does it, unless a test looks at the address instead.
@property (nonatomic, copy) void (^openLink)(NSURL *address);

/// Called after the listener opened a sheet or a book or went back to one, before anything moves. The player makes room then.
@property (nonatomic, copy, nullable) dispatch_block_t didOpen;

/// What stands in the shelf and what is open. Only the methods below change it.
@property (nonatomic, readonly) LWShelfState *state;

/// Decides in which order and in which groups the books stand. The shelf tells it their colors. The first one is the alphabet.
@property (nonatomic, strong) LWShelfSorting *sorting;

/// Lets the books glide to their places after `sorting` changed.
- (void)sortBooks;

/**
 Decides what stands in a sheet. Without a provider the sheet shows only its heading.

 @param provider Creates the contents, or `nil`.
 @param page     The sheet.
 */
- (void)setContentProvider:(nullable LWShelfContentProvider)provider forPage:(LWShelfPage)page;

/**
 Puts the player at the right edge, changes its width or takes it away. Everything else makes room for it.

 @param player The player, which gets the whole height, or `nil`.
 @param width  Its width in points, `LWShelfPlayerWidth` for the closed one, or `0` whilst it stands somewhere else.
 */
- (void)setPlayer:(nullable NSView *)player width:(CGFloat)width;

/// Called whilst a book is carried, with whether the player would play it if it were let go now, and with `NO` once the hand is empty.
@property (nonatomic, copy, nullable) void (^willPlay)(BOOL plays);

/// Called with a letter or digit typed outside of every text field, and with an empty text when the search is asked for by ⌘F.
@property (nonatomic, copy, nullable) void (^search)(NSString *letters);

/// Whether the search is on its way, so that everything typed right now belongs into its text.
@property (nonatomic, readonly) BOOL awaitsText;

/// Called right before the settings open for signing in, so they can open with the account.
@property (nonatomic, copy, nullable) dispatch_block_t willSignIn;

/// Called right before the settings open for importing subscriptions, so they can ask for the file.
@property (nonatomic, copy, nullable) dispatch_block_t willImport;

/**
 Offers podcasts to a listener who has none, or ends that. It opens and closes the page of today with it.

 @param identifiers The IDs of the podcasts, or `nil`.
 */
- (void)suggest:(nullable NSArray<NSString *> *)identifiers;

/**
 Opens a sheet, or closes it where it is open already.

 @param page The sheet.
 */
- (void)togglePage:(LWShelfPage)page;

/**
 Pulls a podcast out, or puts it back where it is out already. One from outside the shelf becomes its guest.

 @param identifier The permanent ID of the podcast.
 */
- (void)toggleBook:(NSString *)identifier;

/**
 Does the same out of the open page. Closing the book leads back to that page as it was left, unless something else was opened meanwhile.

 @param identifier The permanent ID of the podcast.
 */
- (void)openBookFromPage:(NSString *)identifier;

/**
 Pulls a podcast out, unless it is out already, with one of its episodes on the second sheet. Out of an open page this does the same as `-openBookFromPage:`.

 @param number     The number of the episode.
 @param identifier The permanent ID of the podcast. An unknown one changes nothing.
 */
- (void)openEpisode:(int64_t)number ofPodcast:(NSString *)identifier;

/// Closes whatever is open, also the page behind a book.
- (void)close;

/**
 Tells for a few seconds what did not happen. A newer sentence takes the place of the last one.

 @param text The sentence.
 */
- (void)tell:(NSString *)text;

/// Moves the focus from the player to the heading of whatever is open, or else to a spine. Called before the player goes.
- (void)takeFocusOfPlayer;

/// Whether a motion of the shelf goes on. Spines may still show the picture for the width they had before.
@property (nonatomic, readonly) BOOL isGliding;

/**
 What Escape closes next: the player where it is open, else the open spine, else `nil`.
 Before an open spine has its place, and whilst a book is carried, it is the shelf itself.

 Keys and badges both ask here, so a badge never stands at anything else.
 */
@property (nonatomic, readonly, nullable) NSView *topmostLevel;

/// The book in the row that holds the focus, by the permanent ID of its podcast, or `nil`.
@property (nonatomic, copy, readonly, nullable) NSString *focusedBook;

/// Whether a book has another place at this side. A `step` of `-1` is the left, `1` the right.
- (BOOL)canMoveBook:(nullable NSString *)identifier by:(NSInteger)step;

/**
 Moves a book one place further, tells VoiceOver where it stands and keeps the order as the own one.

 @param identifier The permanent ID of the podcast.
 @param step       `-1` for the left, `1` for the right. The first place of the other group comes after the last one of a group.
 @return `NO` at the end of the row, and for a book that is out.
 */
- (BOOL)moveBook:(NSString *)identifier by:(NSInteger)step;

/// Closes exactly one level of whatever is topmost, and tells whether there was one.
- (BOOL)goBack;

/// Brings a carried book back to where it was lifted and tells whether there was one.
- (BOOL)returnCarriedBook;

/// Lies above everything and takes the badges of the shortcuts. It has no size of its own.
@property (nonatomic, readonly) CALayer *badges;

/// What stands in the open sheet, or `nil`.
@property (nonatomic, readonly, nullable) NSView *openContent;

/**
 Whether a page can be opened, because it has contents.

 @param page The page.
 */
- (BOOL)offersPage:(LWShelfPage)page;

/// Every spine on screen from left to right, as what takes the focus on it.
@property (nonatomic, copy, readonly) NSArray<NSView *> *spines;

/// Where the open spine stands among `spines`, or `NSNotFound`.
@property (nonatomic, readonly) NSUInteger openSpineIndex;

/// Where the spine with the focus stands among `spines`, or `NSNotFound`.
@property (nonatomic, readonly) NSUInteger focusedSpineIndex;

/// Whether a text is being edited, or one is on its way to be.
@property (nonatomic, readonly) BOOL isWriting;

/// Whether space and return press the button that was reached with the keyboard.
@property (nonatomic, readonly) BOOL pressesFocus;

@end

NS_ASSUME_NONNULL_END
