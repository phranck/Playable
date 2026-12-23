//
//  LWChannelGridContent.m
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWChannelGridContent.h"
#import "LWActivitySections.h"
#import "LWChannel.h"

@interface LWChannelGridContent ()
/// How many podcasts a collapsed last section keeps back.
@property (nonatomic, readonly) NSUInteger collapsedCount;
@end

@implementation LWChannelGridContent

- (instancetype)initWithChannels:(NSDictionary<NSNumber *, NSArray<LWChannel *> *> *)channels
               groupedByActivity:(BOOL)groupedByActivity
                     collapsible:(BOOL)collapsible
                  collapsedCount:(NSUInteger)collapsedCount {
    self = [super init];
    if (!self) return nil;

    let sections = [NSMutableDictionary<NSNumber *, NSArray<LWChannel *> *> dictionaryWithCapacity:LWActivitySectionCount];
    for (NSInteger section = 0; section < LWActivitySectionCount; section++) {
        sections[@(section)] = channels[@(section)] ?: @[];
    }

    _channels = [sections copy];
    _groupedByActivity = groupedByActivity;
    _collapsible = collapsible;
    _collapsedCount = collapsedCount;

    return self;
}

+ (instancetype)contentWithCatalog:(NSDictionary<NSNumber *, NSArray<LWChannel *> *> *)catalog {
    return [[self alloc] initWithChannels:catalog groupedByActivity:NO collapsible:NO collapsedCount:0];
}

+ (instancetype)contentByActivityWithCatalog:(NSDictionary<NSNumber *, NSArray<LWChannel *> *> *)catalog
                                         now:(NSDate *)now
                                   searching:(BOOL)searching
                         showsSilentPodcasts:(BOOL)showsSilentPodcasts {
    NSMutableDictionary<NSNumber *, NSArray<LWChannel *> *> *sections = [[LWActivitySections sectionsForCatalog:catalog now:now] mutableCopy];
    var collapsedCount = (NSUInteger)0;
    if (!searching && !showsSilentPodcasts) {
        collapsedCount = sections[@(LWActivitySectionSilent)].count;
        sections[@(LWActivitySectionSilent)] = @[];
    }

    return [[self alloc] initWithChannels:sections groupedByActivity:YES collapsible:!searching collapsedCount:collapsedCount];
}

- (NSUInteger)countInSection:(NSInteger)section {
    let shown = self.channels[@(section)].count;

    return (section == LWActivitySectionSilent ? shown + self.collapsedCount : shown);
}

- (instancetype)contentWithoutLiveChannels {
    NSMutableDictionary<NSNumber *, NSArray<LWChannel *> *> *channels = [self.channels mutableCopy];
    channels[@(LWActivitySectionOnAir)] = @[];

    return [[self.class alloc] initWithChannels:channels
                              groupedByActivity:self.groupedByActivity
                                    collapsible:self.collapsible
                                 collapsedCount:self.collapsedCount];
}

// Both lists are read by identifier, which is what makes two channels the same podcast. Expanding the last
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
