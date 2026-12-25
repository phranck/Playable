//
//  LWPodcastTile.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWPodcastTile.h"
#import "LWMarkedLabel.h"
#import "LWShelfLettering.h"
#import "LWShelfMotion.h"
#import "LWShelfSearch.h"
#import "LWShelfWords.h"
#import "Macros.h"
#import "NSColor+Shelf.h"
#import "NSTextField+Shelf.h"

const CGFloat LWPodcastTileWidth = 92, LWPodcastTileHeight = 118;
const NSSize LWPodcastTileLeastSize = {176, 272};
const CGFloat LWPodcastTileReach = 8;

static const CGFloat kCoverRadius = 13;
static const CGFloat kNameTop = 95;
/// How far the mark reaches over the corner, how high it is and how much of the sheet surrounds it.
static const CGFloat kBadgeReach = 4, kBadgeHeight = 19, kBadgePadding = 7, kBadgeEdge = 2;
/// The larger tile: the radius of its cover, the room above it, and how far below it the name, the state and the button begin.
static const CGFloat kLargeRadius = 16, kLargeTop = 10, kLargeName = 9, kLargeState = 28, kLargeButton = 53;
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
    /// Only the larger tile has it, and it has no mark.
    NSTextField *_state;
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

- (instancetype)initWithButtonAndSource:(id<LWShelfSource>)source {
    let edge = LWPodcastTileLeastSize.width - 2 * LWPodcastTileReach;
    if (!(self = [super initWithSize:LWPodcastTileLeastSize source:source coverEdge:edge radius:kLargeRadius])) return nil;

    self.hotspot.layer.cornerRadius = kLargeRadius + LWPodcastTileReach;
    _name = [LWMarkedLabel shelfLabelWithSize:15 weight:LWShelfStrongWeight color:NSColor.shelfTextColor];
    _state = [NSTextField shelfLabelWithSize:13 weight:NSFontWeightRegular color:NSColor.shelfSecondaryTextColor];
    for (NSTextField *line in @[_name, _state]) {
        line.accessibilityElement = NO;
        [self addSubview:line positioned:NSWindowBelow relativeTo:self.hotspot];
    }
    [self addSubscribeButton];
    [self place];
    return self;
}

- (void)setFrameSize:(NSSize)size {
    [super setFrameSize:size];
    if (_state) [self place];
}

/// The larger tile: everything below the cover moves with its lower edge.
- (void)place {
    let edge = NSWidth(self.bounds) - 2 * LWPodcastTileReach, below = kLargeTop + edge;
    self.cover.frame = NSMakeRect(LWPodcastTileReach, kLargeTop, edge, edge);
    [_name placeAtLeft:LWPodcastTileReach top:below + kLargeName width:edge];
    [_state placeAtLeft:LWPodcastTileReach top:below + kLargeState width:edge];
    let button = self.subscribe.intrinsicContentSize;
    self.subscribe.frame = NSMakeRect(LWPodcastTileReach, below + kLargeButton, MIN(button.width, edge), button.height);
}

- (void)refresh {
    [super refresh];
    if (![_name.stringValue isEqualToString:self.podcast.name]) _name.stringValue = self.podcast.name;
    _name.markedRange = [LWShelfSearch rangeOfText:self.searchedText ?: @"" inName:self.podcast.name];
    if (_state) {
        let now = NSDate.date;
        _state.stringValue = [LWShelfWords stateOfPodcast:self.podcast now:now] ?: @"";
        self.hotspot.accessibilityHelp = [LWShelfWords factsOfPodcast:self.podcast now:now];
        self.subscribe.chosen = self.podcast.isSubscribed;
        [self place];
        return;
    }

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
