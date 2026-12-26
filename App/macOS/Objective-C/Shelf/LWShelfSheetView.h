//
//  LWShelfSheetView.h
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWShelfScrollView.h"
#import "LWShelfView.h"
#import "LWSpineView.h"

NS_ASSUME_NONNULL_BEGIN

/// How far below the title of a section its contents begin, and how far above it the previous ones end, in points.
FOUNDATION_EXPORT const CGFloat LWShelfSectionHead, LWShelfSectionGap;

/**
 What stands in an open sheet that shows podcasts.

 It has a title, a sentence for whatever is missing, and it follows the source. A subclass fills in the rest by
 `-refresh` and `-place`.
 */
@interface LWShelfSheetView : NSView <LWSpineSheetContent>

/**
 An empty sheet. A subclass calls `-refresh` at the end of its own initializer.

 @param shelf  Opens books and other pages. The sheet does not keep it.
 @param source Delivers the podcasts and carries out what the listener asks for.
 @return The sheet without a size.
 */
- (instancetype)initWithShelf:(LWShelfView *)shelf source:(id<LWShelfSource>)source NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithFrame:(NSRect)frame NS_UNAVAILABLE;
- (nullable instancetype)initWithCoder:(NSCoder *)coder NS_UNAVAILABLE;

@property (nonatomic, weak, readonly, nullable) LWShelfView *shelf;
@property (nonatomic, readonly) id<LWShelfSource> source;

/// The large text at the top, which VoiceOver reads first.
@property (nonatomic, copy) NSString *title;

/// Whether nothing may move by itself or grow.
@property (nonatomic, readonly) BOOL prefersNoMotion;

/// Whether somebody looks at the window and works with the app. Otherwise nothing has to be kept up to date.
@property (nonatomic, readonly, getter=isWatched) BOOL watched;

/// Whether somebody looks at the window and motion is welcome.
@property (nonatomic, readonly, getter=isAwake) BOOL awake;

/// Shows what the source knows now. Called after every change of the source and of the window.
- (void)refresh;

/// Gives everything its place. Called for every new size, and by a subclass after its contents changed.
- (void)place;

/// Whether the server cannot be asked right now.
@property (nonatomic, readonly, getter=isCutOff) BOOL cutOff;

/**
 What the listener has to know about the source.

 @param unreachable The sentence for a server that does not answer.
 @return One sentence, or `nil` where everything is there and during the first moments of loading.
 */
- (nullable NSString *)supplyTextWhenUnreachable:(NSString *)unreachable;

/// The symbol, title and explanation for a page without anything on it because the server cannot be asked, or `nil` where it can.
@property (nonatomic, readonly, nullable) NSArray<NSString *> *wordsWhenCutOff;

/**
 Fills a page that has nothing on it with a symbol, a title and an explanation, and with a button for another try where the source has failed.

 It takes the place of the sentence of `showNotice:top:in:`.

 @param words The name of the symbol, the title and the explanation, or `nil` to take everything away.
 @param area  The empty part of the page, in the coordinates of the sheet. Everything stands in its middle.
 */
- (void)showEmptyPage:(nullable NSArray<NSString *> *)words in:(NSRect)area;

/// What an empty page consists of right now: the words with their symbol, and the button for another try. Empty where the page is not.
@property (nonatomic, readonly) NSArray<NSView *> *partsOfEmptyPage;

/**
 Shows one sentence, with a button for another try where the source has failed.

 @param text The sentence, or `nil` to take it away.
 @param top  Where it begins.
 @param view Where it stands: the sheet or the document of a scroll view.
 @return The lower edge, or `top` without a sentence.
 */
- (CGFloat)showNotice:(nullable NSString *)text top:(CGFloat)top in:(NSView *)view;

/**
 Moves the keyboard focus to the next podcast or episode in the direction of an arrow key.

 @param event The key press.
 @return `NO` for another key and where nothing follows.
 */
- (BOOL)moveFocusWithEvent:(NSEvent *)event;

/**
 Moves the keyboard focus to the next podcast or episode in a direction.

 @param key The function key of an arrow, such as `NSDownArrowFunctionKey`.
 @return `NO` where nothing follows.
 */
- (BOOL)moveFocusWithArrow:(unichar)key;

/// Opens the book of a podcast.
- (void)openBook:(NSString *)identifier;

/// Has the heading get the focus on the way back, and not the podcast whose book was opened last.
- (void)forgetOpenedBook;

@end

/// The sheet a view stands in, or `nil`.
FOUNDATION_EXPORT LWShelfSheetView *_Nullable LWShelfSheetOf(NSView *view);

NS_ASSUME_NONNULL_END
