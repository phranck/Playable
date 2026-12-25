//
//  LWShelfLayout.h
//  Every width and place in the shelf window.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <CoreGraphics/CoreGraphics.h>
#import "LWShelfState.h"

NS_ASSUME_NONNULL_BEGIN

/// The width of a closed fixed spine. An open one keeps it in front of its sheet.
FOUNDATION_EXPORT const CGFloat LWShelfSpineWidth;

/// The width of the closed player.
FOUNDATION_EXPORT const CGFloat LWShelfPlayerWidth;

/// The narrowest book that still shows what stands behind its name.
FOUNDATION_EXPORT const CGFloat LWShelfNoteWidth;

/// The narrowest book that shows more than its color.
FOUNDATION_EXPORT const CGFloat LWShelfLetteringWidth;

/// Where the second sheet of a podcast has room.
typedef NS_ENUM(NSInteger, LWShelfEpisodePlace) {
    /// It comes out from behind the front, at its right.
    LWShelfEpisodePlaceBeside,
    /// It lies over the right half of the list.
    LWShelfEpisodePlaceOverList,
    /// It lies where the list is, until it is closed.
    LWShelfEpisodePlaceInsteadOfList
};

/**
 The places of everything in the window, computed from its size and its state.

 All frames are in points and count from the upper left corner. The layout never changes, a new situation gets
 a new one.
 */
@interface LWShelfLayout : NSObject

/**
 Computes all places.

 The fixed spines, the open sheet, the rails and the player come first. The books share the rest: a normal one
 counts once, a wide one 2.3 times. A sheet that would leave the books no color stripe becomes narrower.

 @param size        The size of the window's content.
 @param page        The open sheet or `LWShelfPageNone`.
 @param playerWidth The width of the player, `0` as long as nothing was listened to.
 @param wide        One entry per book, `YES` for a wide one. Without any there are no rails.
 @param scale       Pixels per point. Books begin and end on whole pixels.
 @return The layout.
 */
- (instancetype)initWithSize:(CGSize)size
                        page:(LWShelfPage)page
                 playerWidth:(CGFloat)playerWidth
                        wide:(NSArray<NSNumber *> *)wide
                       scale:(CGFloat)scale;

/**
 Computes all places for a listener who may have no podcasts of their own yet.

 @param hidesAll Whether the spine of all podcasts is missing as long as its page is closed, because it would be empty.
 @return The layout, otherwise as above.
 */
- (instancetype)initWithSize:(CGSize)size
                        page:(LWShelfPage)page
                 playerWidth:(CGFloat)playerWidth
                        wide:(NSArray<NSNumber *> *)wide
                       scale:(CGFloat)scale
            hidesAllPodcasts:(BOOL)hidesAll NS_DESIGNATED_INITIALIZER;

/// Not available, because there is no place without a window.
- (instancetype)init NS_UNAVAILABLE;

/// The rails before and behind the books. Empty without books, and the right one also without a player.
@property (nonatomic, readonly) CGRect leftRail, rightRail;

/// The area between the rails, over the whole height.
@property (nonatomic, readonly) CGRect shelf;

/// The floor below the books.
@property (nonatomic, readonly) CGRect floor;

/// The player at the right edge.
@property (nonatomic, readonly) CGRect player;

/**
 The place of a fixed spine together with its sheet.

 @param page The spine.
 @return Its frame. Settings and search are `0` wide unless they are open.
 */
- (CGRect)frameOfPage:(LWShelfPage)page;

/**
 The place of a book.

 @param index The position from the left, below the number of books.
 @return Its frame in front of the floor.
 */
- (CGRect)frameOfBookAtIndex:(NSUInteger)index;

/**
 The place of the front after a book was pulled out: in the middle of its gap, but between the rails.

 @param index The position from the left, below the number of books.
 @return The frame of the front.
 */
- (CGRect)frontOfBookAtIndex:(NSUInteger)index;

/**
 The same with room for the second sheet, which lets the front stand further left where it has to.

 @param index      The position from the left, below the number of books.
 @param hasEpisode Whether the second sheet is there.
 @return The frame of the front.
 */
- (CGRect)frontOfBookAtIndex:(NSUInteger)index withEpisode:(BOOL)hasEpisode;

/// Where the second sheet goes in a window of this size.
@property (nonatomic, readonly) LWShelfEpisodePlace episodePlace;

/**
 The place of the second sheet, counted from the upper left corner of the front.

 @param front The size of the front.
 @param list  Where the list lies on the front.
 @return Its frame.
 */
- (CGRect)frameOfEpisodeOnFront:(CGSize)front list:(CGRect)list;

@end

NS_ASSUME_NONNULL_END
