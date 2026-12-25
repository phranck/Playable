//
//  LWPodcastTile.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWPodcastTile.h"
#import "LWMarkedLabel.h"
#import "LWShelfLettering.h"
#import "LWShelfMotion.h"
#import "LWShelfSearch.h"
#import "Macros.h"
#import "NSColor+Shelf.h"
#import "NSTextField+Shelf.h"

const CGFloat LWPodcastTileWidth = 92, LWPodcastTileHeight = 118;

static const CGFloat kCoverRadius = 13;
static const CGFloat kNameTop = 95;
/// How far the mark reaches over the corner, how high it is and how much of the sheet surrounds it.
static const CGFloat kBadgeReach = 4, kBadgeHeight = 19, kBadgePadding = 7, kBadgeEdge = 2;
static const float kFaded = 0.1F;
static const NSTimeInterval kFilterTime = 0.3;

/// The word "Live" on red.
@interface LWLiveBadge : NSView
@end

@implementation LWLiveBadge {
    LWShelfLettering *_word;
}

- (instancetype)init {
    if (!(self = [super initWithFrame:NSZeroRect])) return nil;

    _word = [[LWShelfLettering alloc] initWithText:NSLocalizedString(@"Live", @"State of a podcast") font:[NSFont systemFontOfSize:12 weight:LWShelfStrongWeight]
                                             limit:LWPodcastTileWidth];
    [self setFrameSize:NSMakeSize(ceil(_word.width) + 2 * (kBadgePadding + kBadgeEdge), kBadgeHeight + 2 * kBadgeEdge)];
    self.accessibilityElement = NO;
    return self;
}

- (BOOL)isFlipped { return YES; }

- (void)drawRect:(NSRect)dirtyRect {
    let inside = NSInsetRect(self.bounds, kBadgeEdge, kBadgeEdge);
    [NSColor.shelfSheetColor setFill];
    [[NSBezierPath bezierPathWithRoundedRect:self.bounds xRadius:NSHeight(self.bounds) / 2 yRadius:NSHeight(self.bounds) / 2] fill];
    [NSColor.shelfBadgeColor setFill];
    [[NSBezierPath bezierPathWithRoundedRect:inside xRadius:kBadgeHeight / 2 yRadius:kBadgeHeight / 2] fill];
    [_word drawAtLeft:(NSWidth(self.bounds) - _word.width) / 2 middle:NSMidY(self.bounds) color:NSColor.whiteColor];
}

@end

@implementation LWPodcastTile {
    LWMarkedLabel *_name;
    LWLiveBadge *_badge;
}

- (instancetype)initWithSource:(id<LWShelfSource>)source {
    self = [super initWithSize:NSMakeSize(LWPodcastTileWidth, LWPodcastTileHeight) source:source coverEdge:LWPodcastTileWidth radius:kCoverRadius];
    if (!self) return nil;

    _name = [LWMarkedLabel shelfLabelWithSize:13 weight:NSFontWeightRegular color:NSColor.shelfTextColor];
    _name.accessibilityElement = NO;
    [_name placeAtLeft:0 top:kNameTop width:LWPodcastTileWidth];
    [self addSubview:_name positioned:NSWindowBelow relativeTo:self.hotspot];
    return self;
}

- (void)refresh {
    [super refresh];
    if (![_name.stringValue isEqualToString:self.podcast.name]) _name.stringValue = self.podcast.name;
    _name.markedRange = [LWShelfSearch rangeOfText:self.searchedText ?: @"" inName:self.podcast.name];

    let isLive = LWShelfBroadcastIsAudible(self.podcast.broadcast);
    if (isLive && !_badge) {
        _badge = [LWLiveBadge new];
        [_badge setFrameOrigin:NSMakePoint(LWPodcastTileWidth + kBadgeReach + kBadgeEdge - NSWidth(_badge.frame), -kBadgeReach - kBadgeEdge)];
        [self addSubview:_badge positioned:NSWindowBelow relativeTo:self.hotspot];
    }
    _badge.hidden = !isLive;
}

- (void)pointerIsOver:(BOOL)isOver down:(BOOL)isDown { [self.cover raise:isOver animated:!self.prefersNoMotion]; }

- (void)setFaded:(BOOL)faded {
    if (faded == _faded) return;

    _faded = faded;
    self.hotspot.hidden = faded;
    LWShelfFade(self.layer, faded ? kFaded : 1, self.window && !self.isHidden ? kFilterTime : 0, 0);
}

@end
