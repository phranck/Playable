//
//  LWBookView.h
//  A book that left its place in the shelf.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <AppKit/AppKit.h>
#import "LWBookSpineView.h"
#import "LWShelfHotspot.h"
@import LWBooks;

NS_ASSUME_NONNULL_BEGIN

/**
 Shows and moves the finished pictures of the renderer.

 Spine and front are one solid body, joined at the hinge. Its path is computed before it starts and played by Core
 Animation. Only over the standing front lie invisible areas for the pointer, for scrolling and for VoiceOver, so
 nothing that is seen is ever exchanged.
 */
@interface LWBookView : NSView

/**
 A book that still stands in the shelf, directly in front of its spine.

 The view fills the whole shelf, so the book can move freely. Clicks pass through it except for the standing front.

 @param spine Stands upright in the shelf. Delivers the picture of the spine and hands over its button and its bars until the book is back.
 @param front The painted front.
 @param place Where the front stands after the motion, in points.
 @return The book, hiding its spine from now on.
 */
- (instancetype)initWithSpine:(LWBookSpineView *)spine front:(LWBookFront *)front place:(CGRect)place NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithFrame:(NSRect)frame NS_UNAVAILABLE;
- (instancetype)initWithCoder:(NSCoder *)coder NS_UNAVAILABLE;

/// The spine this book belongs to.
@property (nonatomic, readonly) LWBookSpineView *spine;

/// Where the front stands after the motion, in points.
@property (nonatomic, readonly) CGRect place;

/// Whether the book moves away from the shelf or stands in front of it.
@property (nonatomic, readonly, getter=isOut) BOOL out;

/// Whether the front stands still and can be operated.
@property (nonatomic, readonly, getter=isStanding) BOOL standing;

/// The buttons that show their second title.
@property (nonatomic, copy) NSIndexSet *pressed;

/// Called for a button, counted from the left.
@property (nonatomic, copy, nullable) void (^press)(NSUInteger index);

/// Called for the cross.
@property (nonatomic, copy, nullable) dispatch_block_t putBack;

/// Called when a motion ended that was not turned around: with `YES` in front of the shelf, with `NO` back in it.
@property (nonatomic, copy, nullable) void (^didArrive)(BOOL isOut);

/// Where VoiceOver goes after opening, or `nil` whilst the book moves.
@property (nonatomic, readonly, nullable) NSView *heading;

/// Buttons and cross in reading order. Empty whilst the book moves.
@property (nonatomic, copy, readonly) NSArray<LWShelfHotspot *> *hotspots;

/// How far the description is scrolled, in points.
@property (nonatomic, readonly) CGFloat scrolled;

/// Called for a click on a description that the front cuts off.
@property (nonatomic, copy, nullable) dispatch_block_t showWholeText;

/// What lies on the glued-on sheet of the front. It rides along with the book and can be operated whilst that stands.
@property (nonatomic, strong, nullable) NSView *contents;

/// Where that sheet lies, counted from the upper left corner of the front. Empty on a front without one.
@property (nonatomic, readonly) CGRect contentsPlace;

/// The second sheet that is there or on its way, or `nil`.
@property (nonatomic, readonly, nullable) NSView *sheet;

/**
 Lets a second sheet come out, exchanges it or takes it away. Before the book stands, it waits.

 @param sheet      The sheet, or `nil` for none.
 @param frame      Its place, counted from the upper left corner of the front.
 @param isCovering Whether it lies over all of `contents`, which nobody can reach until it is gone.
 @param isAnimated Whether it slides.
 */
- (void)showSheet:(nullable NSView *)sheet frame:(CGRect)frame covering:(BOOL)isCovering animated:(BOOL)isAnimated;

/**
 Sends the book away from the shelf or back into it. A motion under way turns around exactly where it is.

 @param out        The direction.
 @param isAnimated `NO` puts it there at once.
 */
- (void)send:(BOOL)out animated:(BOOL)isAnimated;

/**
 Follows the shelf to new places. A standing book glides, a moving one keeps to its motion and lands correctly.

 The place of the spine is read from the spine itself.

 @param place      Where the front stands from now on, in points.
 @param isAnimated Whether it glides.
 */
- (void)followToPlace:(CGRect)place animated:(BOOL)isAnimated;

/**
 Replaces the front, for a new size, a new cover or other buttons. A moving book takes it over when it stands.

 @param front The painted front.
 @param place Its place in points.
 */
- (void)showFront:(LWBookFront *)front place:(CGRect)place;

@end

NS_ASSUME_NONNULL_END
