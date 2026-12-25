//
//  LWChannelGridContent.m
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWChannelGridContent.h"
#import "LWChannel.h"

@interface LWChannelGridContent ()
/// Whether the headings answer to a click at all, which they do outside a search.
@property (nonatomic, readonly, getter=isCollapsible) BOOL collapsible;

/// How many podcasts each collapsed section keeps back, keyed by its number. Nothing for any other section.
@property (nonatomic, copy, readonly) NSDictionary<NSNumber *, NSNumber *> *hiddenCounts;
@end

@implementation LWChannelGridContent

- (instancetype)initWithChannels:(NSDictionary<NSNumber *, NSArray<LWChannel *> *> *)channels
               groupedByActivity:(BOOL)groupedByActivity
                     collapsible:(BOOL)collapsible
                    hiddenCounts:(NSDictionary<NSNumber *, NSNumber *> *)hiddenCounts {
    self = [super init];
    if (!self) return nil;

    let sections = [NSMutableDictionary<NSNumber *, NSArray<LWChannel *> *> dictionaryWithCapacity:LWActivitySectionCount];
    for (NSInteger section = 0; section < LWActivitySectionCount; section++) {
        sections[@(section)] = channels[@(section)] ?: @[];
    }

    _channels = [sections copy];
    _groupedByActivity = groupedByActivity;
    _collapsible = collapsible;
    _hiddenCounts = [hiddenCounts copy];

    return self;
}

+ (instancetype)contentWithCatalog:(NSDictionary<NSNumber *, NSArray<LWChannel *> *> *)catalog {
    return [[self alloc] initWithChannels:catalog groupedByActivity:NO collapsible:NO hiddenCounts:@{}];
}

+ (instancetype)contentByActivityWithCatalog:(NSDictionary<NSNumber *, NSArray<LWChannel *> *> *)catalog
                                         now:(NSDate *)now
                                   searching:(BOOL)searching
                           collapsedSections:(NSIndexSet *)collapsedSections
                                       order:(LWActivityOrder)order {
    NSMutableDictionary<NSNumber *, NSArray<LWChannel *> *> *sections = [[LWActivitySections sectionsForCatalog:catalog now:now order:order] mutableCopy];
    let hiddenCounts = [NSMutableDictionary<NSNumber *, NSNumber *> dictionary];
    if (!searching) {
        [collapsedSections enumerateIndexesUsingBlock:^(NSUInteger section, BOOL *stop) {
            let count = sections[@(section)].count;
            if (count > 0) {
                hiddenCounts[@(section)] = @(count);
                sections[@(section)] = @[];
            }
        }];
    }

    return [[self alloc] initWithChannels:sections groupedByActivity:YES collapsible:!searching hiddenCounts:hiddenCounts];
}

- (NSUInteger)countInSection:(NSInteger)section {
    return self.channels[@(section)].count + self.hiddenCounts[@(section)].unsignedIntegerValue;
}

- (BOOL)canCollapseSection:(NSInteger)section {
    return self.isCollapsible && [LWActivitySections canCollapseSection:section];
}

- (BOOL)hidesPodcastsInSection:(NSInteger)section {
    return self.hiddenCounts[@(section)] != nil;
}

- (instancetype)contentWithoutLiveChannels {
    NSMutableDictionary<NSNumber *, NSArray<LWChannel *> *> *channels = [self.channels mutableCopy];
    channels[@(LWActivitySectionOnAir)] = @[];
    NSMutableDictionary<NSNumber *, NSNumber *> *hiddenCounts = [self.hiddenCounts mutableCopy];
    hiddenCounts[@(LWActivitySectionOnAir)] = nil;

    return [[self.class alloc] initWithChannels:channels
                              groupedByActivity:self.groupedByActivity
                                    collapsible:self.collapsible
                                   hiddenCounts:hiddenCounts];
}

- (BOOL)keepsOrderInContent:(LWChannelGridContent *)updated {
    for (NSInteger section = 0; section < LWActivitySectionCount; section++) {
        let before = [NSMutableOrderedSet<LWChannel *> orderedSetWithArray:self.channels[@(section)]];
        let after  = [NSMutableOrderedSet<LWChannel *> orderedSetWithArray:updated.channels[@(section)]];
        let staying = [before copy];
        [before intersectOrderedSet:after];
        [after intersectOrderedSet:staying];
        if (![before isEqualToOrderedSet:after]) {
            return NO;
        }
    }

    return YES;
}

// Both lists are read by identifier, which is what makes two channels the same podcast. Expanding a
// section compares several hundred of them, too many to search one list for each entry of the other.
- (void)compareWithContent:(LWChannelGridContent *)updated completion:(NS_NOESCAPE LWChannelGridContentDifference)completion {
    let itemsToDelete = [NSMutableSet<NSIndexPath *> set];
    let itemsToInsert = [NSMutableSet<NSIndexPath *> set];
    let itemsToMove   = [NSMutableDictionary<NSIndexPath *, NSIndexPath *> dictionary];

    for (NSInteger section = 0; section < LWActivitySectionCount; section++) {
        let before = [NSOrderedSet<LWChannel *> orderedSetWithArray:self.channels[@(section)]];
        let after  = [NSOrderedSet<LWChannel *> orderedSetWithArray:updated.channels[@(section)]];

        [before enumerateObjectsUsingBlock:^(LWChannel *channel, NSUInteger index, BOOL *stop) {
            let place = [NSIndexPath indexPathForItem:index inSection:section];
            let newIndex = [after indexOfObject:channel];
            if (newIndex == NSNotFound) {
                [itemsToDelete addObject:place];
            }
            else if (newIndex != index) {
                itemsToMove[place] = [NSIndexPath indexPathForItem:newIndex inSection:section];
            }
        }];

        [after enumerateObjectsUsingBlock:^(LWChannel *channel, NSUInteger index, BOOL *stop) {
            if (![before containsObject:channel]) {
                [itemsToInsert addObject:[NSIndexPath indexPathForItem:index inSection:section]];
            }
        }];
    }

    completion(itemsToDelete, itemsToInsert, itemsToMove);
}

@end
