//
//  LWShelfScrollView.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWShelfScrollView.h"
#import "LWShelfSheetView.h"
#import "Macros.h"
#import "NSView+ShelfOrder.h"

@interface LWShelfScrollDocument : NSView
@end

@implementation LWShelfScrollDocument
- (BOOL)isFlipped { return YES; }
/// Cells are used again in any order.
- (NSArray *)accessibilityChildren { return self.shelfElementsInOrder; }
@end

@implementation LWShelfScrollView

- (instancetype)initWithFrame:(NSRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;

    self.drawsBackground = NO;
    self.hasVerticalScroller = YES;
    self.scrollerStyle = NSScrollerStyleOverlay;
    self.autohidesScrollers = YES;
    self.automaticallyAdjustsContentInsets = NO;
    self.horizontalScrollElasticity = NSScrollElasticityNone;
    self.documentView = [LWShelfScrollDocument new];
    return self;
}

- (NSString *)accessibilityLabel { return LWShelfSheetOf(self).heading.accessibilityLabel ?: super.accessibilityLabel; }

/// A mouse with a wheel would otherwise bring the wide scrollers back.
- (void)setScrollerStyle:(NSScrollerStyle)style { [super setScrollerStyle:NSScrollerStyleOverlay]; }

- (void)setContentHeight:(CGFloat)height {
    _contentHeight = height;
    [self fit];
}

- (void)setFrameSize:(NSSize)size {
    [super setFrameSize:size];
    [self fit];
}

- (void)fit { [self.documentView setFrameSize:NSMakeSize(self.contentSize.width, MAX(self.contentHeight, self.contentSize.height))]; }

- (void)completeRows {}

- (BOOL)turnPageDown:(BOOL)isDown {
    let seen = self.contentView.bounds;
    let last = NSHeight(self.documentView.frame) - NSHeight(seen);
    let top = MAX(0, MIN(last, NSMinY(seen) + (isDown ? 1 : -1) * NSHeight(seen)));
    if (top == NSMinY(seen)) return NO;

    [self.contentView scrollToPoint:NSMakePoint(0, top)];
    [self reflectScrolledClipView:self.contentView];
    return YES;
}

@end
