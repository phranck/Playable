#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN
@class LWChannel, LWPodcastCover;

/// One accessible navigation target for a grid tile or list row.
@interface LWPodcastCell : UICollectionViewCell

/// The controller matches cover positions by podcast identity across layout changes.
@property (nonatomic, readonly) LWPodcastCover *cover;

/**
 Moves the bound cover from its previous visible frame and fades in the new captions.
 @param origin Previous cover frame in the cover's superview, or `CGRectZero` for a new arrival.
 */
- (void)animateFromCoverFrame:(CGRect)origin;

/// Ends only layout effects when the cell leaves the screen or the layout changes again.
- (void)finishLayoutTransition;

/**
 Resolves one thumbnail size for both layouts, even on a narrow phone where the list cover is wider.
 @param edge Width of one grid column in points.
 @param scale Display scale of the collection view.
 @returns Physical pixels shared by prefetch and display.
 */
+ (NSUInteger)artworkPixelsForGridEdge:(CGFloat)edge scale:(CGFloat)scale;

/**
 Measures the text area for all three columns so adjacent covers start on the same baseline.
 @param traits Current content size category and legibility settings.
 @returns Height below the square artwork in points.
 */
+ (CGFloat)captionHeightForTraits:(UITraitCollection *)traits;

/**
 Reserves enough space for all four fields beside the list cover.
 @param traits Current content size category and legibility settings.
 @returns The larger of the cover and the text block, in points.
 */
+ (CGFloat)listHeightForTraits:(UITraitCollection *)traits;

/**
 Updates an existing cell without invalidating unchanged artwork.
 @param channel Published podcast at the current index path.
 @param favorite Whether to show and announce the subscription mark.
 @param list Show the creator and status beside the cover when true, otherwise use grid captions.
 @param revision Catalog publication that permits previously failed artwork to retry.
 */
- (void)showChannel:(LWChannel *)channel favorite:(BOOL)favorite list:(BOOL)list revision:(NSUInteger)revision;

@end
NS_ASSUME_NONNULL_END
