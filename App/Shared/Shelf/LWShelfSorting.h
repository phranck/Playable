//
//  LWShelfSorting.h
//  In which order the books stand.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <Foundation/Foundation.h>
#import "LWShelfPodcast.h"
#import "LWShelfRow.h"

NS_ASSUME_NONNULL_BEGIN

/// What the books are sorted by. The numbers are kept, so none of them ever changes.
typedef NS_ENUM(NSInteger, LWShelfOrderKind) {
    LWShelfOrderKindAlphabet,
    LWShelfOrderKindColor,
    /// As somebody arranged them by hand.
    LWShelfOrderKindOwn
};

/// Posted by an order on the main thread after it kept something: another kind or another place.
FOUNDATION_EXPORT NSNotificationName const LWShelfSortingDidChangeNotification;

/**
 Sorts the books of a shelf and remembers how somebody arranged them.

 The own order is a list for each of the two groups. It keeps the place of every podcast, also of one that is not in
 the shelf, so whoever returns stands where it stood. A podcast without a place stands at the end.

 A book that is carried changes the order at once, but nothing is kept until `-commit`. Main thread only.
 */
@interface LWShelfSorting : NSObject

/**
 The order as it was kept last.

 @param defaults Keeps it. `nil` keeps it in memory only.
 @return The order, the alphabet where nothing was kept.
 */
- (instancetype)initWithDefaults:(nullable NSUserDefaults *)defaults NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

/// What the books are sorted by. A new value is kept at once and ends whatever was not committed. The own order stays known meanwhile.
@property (nonatomic) LWShelfOrderKind kind;

/**
 The own order as a property list: the permanent IDs from left to right, under `left` and `right` for the two groups.

 This is what another device or a shared shelf needs to show the same order.
 */
@property (nonatomic, copy, readonly) NSDictionary<NSString *, NSArray<NSString *> *> *ownOrder;

/// Tells the color of a podcast's book as `0xRRGGBB`. Without it the color order is the alphabet.
@property (nonatomic, copy, nullable) uint32_t (^colorOfBook)(LWShelfPodcast *podcast);

/**
 Sorts podcasts.

 @param podcasts The podcasts in any order, each once.
 @return The same podcasts from left to right.
 */
- (NSArray<LWShelfPodcast *> *)sort:(NSArray<LWShelfPodcast *> *)podcasts;

/**
 The groups the own order puts books into.

 @param podcasts The podcasts in the shelf.
 @return An `LWShelfSide` for the `identifier` of each, or `nil` where the order leaves the groups to the row.
 */
- (nullable NSDictionary<NSString *, NSNumber *> *)sidesOfBooks:(NSArray<LWShelfPodcast *> *)podcasts;

/**
 What the own order calls each book: its `bookID`. Where podcasts share one, all but the first get a name of their own, so that each keeps its place.

 @param podcasts The podcasts in the shelf.
 @return A name for the `identifier` of each.
 */
- (NSDictionary<NSString *, NSString *> *)namesOfBooks:(NSArray<LWShelfPodcast *> *)podcasts;

/**
 Arranges the books by hand, which makes the order the own one. Podcasts outside the shelf stay beside their left neighbor.

 Every ID comes from `-namesOfBooks:`. The `identifier` of a podcast becomes another one once the server knows the podcast, or no longer does.

 @param left  The books in the left group, from left to right.
 @param right Those in the right group. Together they are all books in the shelf.
 @param moved The book that was moved. Its former neighbors do not follow it.
 */
- (void)arrangeLeft:(NSArray<NSString *> *)left right:(NSArray<NSString *> *)right moved:(NSString *)moved;

/// Keeps what was arranged.
- (void)commit;

/// Returns to what was kept last.
- (void)revert;

@end

NS_ASSUME_NONNULL_END
