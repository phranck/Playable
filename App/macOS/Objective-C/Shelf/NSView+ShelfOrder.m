//
//  NSView+ShelfOrder.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "NSView+ShelfOrder.h"
#import "Macros.h"

/// Adds the views below an element in the order of its children.
static void Gather(id<NSAccessibility> element, NSMutableArray<NSView *> *views) {
    for (id child in element.accessibilityChildren) {
        // The system lets the cell of a control speak for it.
        NSView *view = [child isKindOfClass:NSCell.class] ? ((NSCell *)child).controlView : [child isKindOfClass:NSView.class] ? child : nil;
        if (view && ![views containsObject:view]) [views addObject:view];
        if ([child respondsToSelector:@selector(accessibilityChildren)]) Gather(child, views);
    }
}

@implementation NSView (ShelfOrder)

- (NSArray *)shelfElementsInOrder {
    let views = [NSMutableArray<NSView *> new];
    for (NSView *view in self.subviews) if (!view.isHidden) [views addObject:view];
    // The middles of what stands in one line agree, whatever its height.
    [views sortWithOptions:NSSortStable usingComparator:^NSComparisonResult(NSView *a, NSView *b) {
        let first = round(NSMidY(a.frame)), second = round(NSMidY(b.frame));
        return first == second ? [@(NSMinX(a.frame)) compare:@(NSMinX(b.frame))] : first < second ? NSOrderedAscending : NSOrderedDescending;
    }];
    return NSAccessibilityUnignoredChildren(views);
}

- (NSArray<NSView *> *)shelfViewsInOrder {
    let views = [NSMutableArray<NSView *> new];
    Gather(self, views);
    return views;
}

@end
