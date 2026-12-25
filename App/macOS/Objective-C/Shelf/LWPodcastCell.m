//
//  LWPodcastCell.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWPodcastCell.h"
#import "LWShelfMenu.h"
#import "LWShelfSheetView.h"
#import "LWShelfWords.h"
#import "Macros.h"

@implementation LWPodcastCell

- (instancetype)initWithSize:(NSSize)size source:(id<LWShelfSource>)source coverEdge:(CGFloat)edge radius:(CGFloat)radius {
    if (!(self = [super initWithFrame:(NSRect) {NSZeroPoint, size}])) return nil;

    _source = source;
    self.wantsLayer = YES;
    self.layer.masksToBounds = NO;
    _cover = [[LWPodcastCoverView alloc] initWithEdge:edge radius:radius];
    [self addSubview:_cover];
    _hotspot = [[LWShelfHotspot alloc] initWithFrame:self.bounds];
    _hotspot.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    _hotspot.layer.cornerRadius = radius;

    @weakify(self);
    _hotspot.action = ^{ @strongify(self); if (self.open && self.podcast) self.open(self.podcast.identifier); };
    _hotspot.look = ^(BOOL over, BOOL down) { @strongify(self); [self pointerIsOver:over down:down]; };
    _hotspot.contextMenu = ^NSMenu *{
        @strongify(self);
        return self.podcast ? [LWShelfMenu menuForPodcast:self.podcast source:self.source] : nil;
    };
    [self addSubview:_hotspot];
    return self;
}

- (BOOL)isFlipped { return YES; }

- (BOOL)prefersNoMotion { return LWShelfSheetOf(self).prefersNoMotion; }

- (void)setPodcast:(LWShelfPodcast *)podcast {
    let isOther = ![podcast.identifier isEqualToString:_podcast.identifier];
    _podcast = podcast;
    if (isOther && _hotspot.isOver) [_hotspot pointerIsOver:NO down:NO];
    if (podcast) [self refresh];
}

- (void)refresh {
    [self.cover showPodcast:self.podcast source:self.source];
    self.hotspot.accessibilityLabel = [LWShelfWords labelOfPodcast:self.podcast now:NSDate.date];
    if (!_subscribe) return;

    let title = self.podcast.isSubscribed ? NSLocalizedString(@"Subscribed", @"Button on a front") : NSLocalizedString(@"Subscribe", @"Button on a front");
    if (![_subscribe.title isEqualToString:title]) _subscribe.title = title;
    _subscribe.toolTip = [LWShelfWords actionOfSubscriptionTo:self.podcast];
    _subscribe.accessibilityLabel = [NSString stringWithFormat:@"%@, %@", title, self.podcast.name];
}

- (void)addSubscribeButton {
    _subscribe = [[LWPillButton alloc] initWithTitle:NSLocalizedString(@"Subscribe", @"Button on a front") height:LWPillHeight];
    @weakify(self);
    _subscribe.action = ^{
        @strongify(self);
        if (self.podcast) [self.source toggleSubscription:self.podcast.identifier];
    };
    [self addSubview:_subscribe];
}

- (void)pointerIsOver:(BOOL)isOver down:(BOOL)isDown {}

/// A scroll view above would take the arrows for itself.
- (void)keyDown:(NSEvent *)event {
    if (![LWShelfSheetOf(self) moveFocusWithEvent:event]) [super keyDown:event];
}

@end
