//
//  LWCarriedBook.h
//  A book in the hand of somebody who arranges the shelf.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWBookSpineView.h"

NS_ASSUME_NONNULL_BEGIN

/**
 Lifts a book out of the row, lets it follow a hand and puts it down again.

 Only what is seen of the book leaves its spine. The spine stays in the row and keeps the place that waits for the book.
 The lifted book stands upright, a little higher than the others, and throws a shadow on them.
 */
@interface LWCarriedBook : NSObject

/**
 Lifts a book from where it is seen, even where it leans.

 @param spine The spine of the book.
 @param shelf The view it is carried in.
 @param level The level of the book above everything else in the shelf.
 */
- (instancetype)initWithSpine:(LWBookSpineView *)spine shelf:(NSView *)shelf level:(CGFloat)level NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

/// The spine in the row.
@property (nonatomic, strong, readonly) LWBookSpineView *spine;

/// The book as it is seen, in points of the shelf.
@property (nonatomic, strong, readonly) CALayer *layer;

/// Where the middle of the book is, in points of the shelf. The book is there at once.
@property (nonatomic) CGFloat middle;

/// Lifts a book again that is on its way down.
- (void)lift;

/// Lets the book glide to the place of its spine. Called again, it goes on from where it is seen.
- (void)putDown;

/// Moves a book that is on its way down along with its spine.
- (void)followSpineAnimated:(BOOL)isAnimated;

/// How long the book is still on its way down, in seconds.
@property (nonatomic, readonly) NSTimeInterval timeLeft;

/// Gives the book back to its spine at once.
- (void)giveBack;

@end

NS_ASSUME_NONNULL_END
