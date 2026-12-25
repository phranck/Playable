//
//  LWChannelGridContent.h
//  What the grid shows at one moment, and what separates it from the next.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <Foundation/Foundation.h>
#import "LWActivitySections.h"

NS_ASSUME_NONNULL_BEGIN

@class LWChannel;

/**
 What one list has that the other has not, and what has merely moved.

 @param itemsToDelete Where podcasts are leaving, in the list as it stands.
 @param itemsToInsert Where podcasts are arriving, in the list being put in place.
 @param itemsToMove   For podcasts that stay in their section but change places: where each one is now,
                      against where it is going.
 */
typedef void(^LWChannelGridContentDifference)(NSSet<NSIndexPath *> *itemsToDelete,
                                              NSSet<NSIndexPath *> *itemsToInsert,
                                              NSDictionary<NSIndexPath *, NSIndexPath *> *itemsToMove);

/**
 The podcasts of every section, immutable.

 There are always as many sections as the complete catalog needs. The favorites fill the first two, live
 and offline, and leave the others empty, so switching between them never adds or removes a section.

 AppKit ends the app over a batch update that disagrees with the number of items. A collapsed section
 therefore holds no items at all, whilst `-countInSection:` still knows how many podcasts belong to it.
 */
@interface LWChannelGridContent : NSObject

/// The items of each section, keyed by its number.
@property (nonatomic, copy, readonly) NSDictionary<NSNumber *, NSArray<LWChannel *> *> *channels;

/// Whether the sections are those of `LWActivitySection` rather than live and offline.
@property (nonatomic, readonly, getter=isGroupedByActivity) BOOL groupedByActivity;

/**
 @param catalog Live and offline podcasts, as the channel manager filters them.
 @return Two sections in the order of the catalog.
 */
+ (instancetype)contentWithCatalog:(NSDictionary<NSNumber *, NSArray<LWChannel *> *> *)catalog;

/**
 @param catalog           Live and offline podcasts, as the channel manager filters them.
 @param now               The moment activity is measured from.
 @param searching         Whether a search narrowed the catalog, which expands every section.
 @param collapsedSections The values of `LWActivitySection` that are collapsed outside a search.
 @param order             How the podcasts of every section are sorted, in a search as well.
 @return The sections of `LWActivitySections`.
 */
+ (instancetype)contentByActivityWithCatalog:(NSDictionary<NSNumber *, NSArray<LWChannel *> *> *)catalog
                                         now:(NSDate *)now
                                   searching:(BOOL)searching
                           collapsedSections:(NSIndexSet *)collapsedSections
                                       order:(LWActivityOrder)order;

- (instancetype)init NS_UNAVAILABLE;

/// How many podcasts belong to a section, collapsed or not.
- (NSUInteger)countInSection:(NSInteger)section;

/// Whether a click on the heading collapses or expands this section. A search always shows what it found.
- (BOOL)canCollapseSection:(NSInteger)section;

/// Whether a section keeps its podcasts behind its heading.
- (BOOL)hidesPodcastsInSection:(NSInteger)section;

/// The same content whilst nothing is live, for the step in which a podcast has left one section and not yet reached the other.
- (instancetype)contentWithoutLiveChannels;

/// Whether the podcasts that stay in their section follow each other as before, whatever arrives or leaves between them.
- (BOOL)keepsOrderInContent:(LWChannelGridContent *)updated;

/// Works out what a batch update has to be told to get from this content to another.
- (void)compareWithContent:(LWChannelGridContent *)updated completion:(NS_NOESCAPE LWChannelGridContentDifference)completion;

@end

NS_ASSUME_NONNULL_END
