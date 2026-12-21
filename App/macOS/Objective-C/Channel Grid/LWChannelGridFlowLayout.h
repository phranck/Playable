//
//  Created by Frank Gregor on 06/03/2017.
//  Copyright © 2017 LAYERED. All rights reserved.
//

NS_ASSUME_NONNULL_BEGIN

typedef void (^LWChannelGridFlowLayoutAnimationCompletion)(void);

@interface LWChannelGridFlowLayout : NSCollectionViewFlowLayout

@property (readonly) NSRect selectedItemFrame;                                  // this property is bind to LWChannelGridItemDetailView.selectedItemFrame and uses LWSelectedItemFrameKeyPath constant
/// The item whose panel is open, or nil whilst none is.
@property (nonatomic, readonly, nullable) NSIndexPath *selectedIndexPath;

- (void)expandDetailViewAtIndexPath:(NSIndexPath *)indexPath
                         completion:(nullable LWChannelGridFlowLayoutAnimationCompletion)completion;
- (void)collapseDetailViewWithCompletion:(nullable LWChannelGridFlowLayoutAnimationCompletion)completion;

/**
 Carries the live section up out of the window, the grid below moving up in step and closing over it.

 The whole section travels, its header and the covers in it alike, and nothing is resized. The stream
 that has just gone offline is therefore still on screen whilst it leaves, rather than disappearing
 where it stands. It is also still in the grid, so the caller changes the data in the completion and
 calls -resetLiveSection afterwards.

 @param completion Run once the section is out of sight, on the main thread. May be nil.
 */
- (void)collapseLiveSectionWithCompletion:(nullable LWChannelGridFlowLayoutAnimationCompletion)completion;

/**
 Brings it back down from above, the grid below making room as it comes.

 The change to the channel list is made here rather than beforehand, because how far the section has to
 travel is exactly how much taller the change makes the grid, and that figure needs both sides of it.
 Made outside, the section would stand in place for the moment between the two.

 @param change     Puts the new list in place and reloads the grid.
 @param completion Run once the section has come to rest, on the main thread. May be nil.
 */
- (void)revealLiveSectionWithChange:(LWChannelGridFlowLayoutAnimationCompletion)change
                         completion:(nullable LWChannelGridFlowLayoutAnimationCompletion)completion;

/**
 The one item that is in the list but not to be seen yet, or nil.

 Its arrival is shown separately and a moment later, so until then it is given no opacity at all. It is
 the layout that decides this rather than the item itself: a collection view owns the visibility and the
 transform of its item views and puts both back on its next pass, and what it reads instead is this.
 */
@property (nonatomic, strong, nullable) NSIndexPath *itemArrivingOutOfSight;

/// Puts the grid back where the flow layout wants it, without travelling, for a grid being rebuilt.
- (void)resetLiveSection;

@end

/// How tall a section header stands whilst it is fully there.
FOUNDATION_EXPORT const CGFloat kSectionHeaderHeight;

/// How wide a podcast stands in the grid, which is also how wide its cover is drawn there.
FOUNDATION_EXPORT const CGFloat kGridItemWidth;

/**
 How wide a window has to be for exactly this many podcasts to stand in a row.

 The grid keeps its own measurements, so anything that wants to line up with a number of columns asks
 here rather than repeating them. The player does, for its smallest and its largest width.

 @param columns How many podcasts are to fit across.
 @return The width of the window, including the grid's inset on both sides.
 */
FOUNDATION_EXPORT CGFloat LWGridWindowWidthForColumns(NSUInteger columns);

FOUNDATION_EXPORT const CGFloat kDetailViewExpandedHeight;
FOUNDATION_EXPORT NSCollectionViewSupplementaryElementKind const LWCollectionElementKindItemDetail;
FOUNDATION_EXPORT NSString *const LWSelectedItemFrameKeyPath;

NS_ASSUME_NONNULL_END
