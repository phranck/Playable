//
//  LWPodcastTile.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWPodcastTile.h"
#import "LWAppLanguage.h"
#import "LWMarkedLabel.h"
#import "LWShelfLettering.h"
#import "LWShelfMotion.h"
#import "LWShelfSearch.h"
#import "LWShelfWords.h"
#import "Macros.h"
#import "NSColor+Shelf.h"
#import "NSTextField+Shelf.h"

const CGFloat LWPodcastTileWidth = 92, LWPodcastTileHeight = 136;
const NSSize LWPodcastTileLeastSize = {176, 290};
const CGFloat LWPodcastTileReach = 8;

static const CGFloat kCoverRadius = 13;
/// How far below the cover the name and the followers begin.
static const CGFloat kNameGap = 3, kFollowersTop = 21, kFollowersSign = 11, kFollowersGap = 5;
/// The buttons on the smaller cover: their edges and how far down they begin on the smallest one, below the mark in the corner.
static const CGFloat kPlayEdge = 36, kPlayTop = 19, kSubscribeEdge = 26, kSubscribeTop = 61;
/// How far the mark reaches over the corner, how high it is and how much of the sheet surrounds it.
static const CGFloat kBadgeReach = 4, kBadgeHeight = 19, kBadgePadding = 7, kBadgeEdge = 2;
/// The larger tile: the radius of its cover, the room above it, and how far below it the name, the state, the followers and the button begin.
static const CGFloat kLargeRadius = 16, kLargeTop = 10, kLargeName = 9, kLargeState = 28, kLargeFollowers = 46, kLargeButton = 71;
static const CGFloat kLargePlayEdge = 52;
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
    LWMarkedLabel *_state, *_followers;
    /// The smaller tile has no room for the word, so a sign stands in for it.
    NSTextField *_number;
    NSImageView *_people;
    LWLiveBadge *_badge;
}

- (instancetype)initWithSource:(id<LWShelfSource>)source {
    self = [super initWithSize:NSMakeSize(LWPodcastTileWidth, LWPodcastTileHeight) source:source coverEdge:LWPodcastTileWidth radius:kCoverRadius];
    if (!self) return nil;

    _name = [LWMarkedLabel shelfLabelWithSize:13 weight:NSFontWeightRegular color:NSColor.shelfTextColor];
    [self addSubview:_name positioned:NSWindowBelow relativeTo:self.hotspot];
    [self addNumberOfFollowers];
    [self addPlayButtonWithEdge:kPlayEdge];
    [self addSubscribeButtonOnCoverWithEdge:kSubscribeEdge];
    [self place];
    return self;
}

- (void)addNumberOfFollowers {
    let size = [NSImageSymbolConfiguration configurationWithPointSize:kFollowersSign weight:NSFontWeightRegular];
    _people = [NSImageView imageViewWithImage:[[NSImage imageWithSystemSymbolName:@"person.2.fill" accessibilityDescription:nil] imageWithSymbolConfiguration:size]];
    _people.contentTintColor = NSColor.shelfSecondaryTextColor;
    _number = [NSTextField shelfLabelWithSize:12 weight:NSFontWeightRegular color:NSColor.shelfSecondaryTextColor];
    for (NSView *view in @[_people, _number]) {
        view.accessibilityElement = NO;
        [self addSubview:view positioned:NSWindowBelow relativeTo:self.hotspot];
    }
}

- (instancetype)initWithButtonAndSource:(id<LWShelfSource>)source {
    let edge = LWPodcastTileLeastSize.width - 2 * LWPodcastTileReach;
    if (!(self = [super initWithSize:LWPodcastTileLeastSize source:source coverEdge:edge radius:kLargeRadius])) return nil;

    self.hotspot.layer.cornerRadius = kLargeRadius + LWPodcastTileReach;
    _name = [LWMarkedLabel shelfLabelWithSize:15 weight:LWShelfStrongWeight color:NSColor.shelfTextColor];
    _state = [LWMarkedLabel shelfLabelWithSize:13 weight:NSFontWeightRegular color:NSColor.shelfSecondaryTextColor];
    _followers = [LWMarkedLabel shelfLabelWithSize:13 weight:NSFontWeightRegular color:NSColor.shelfSecondaryTextColor];
    for (LWMarkedLabel *line in @[_name, _state, _followers]) [self addSubview:line positioned:NSWindowBelow relativeTo:self.hotspot];
    [self addSubscribeButton];
    [self addPlayButtonWithEdge:kLargePlayEdge];
    [self place];
    return self;
}

- (void)setFrameSize:(NSSize)size {
    [super setFrameSize:size];
    if (_name) [self place];
}

/// The cover is as wide as the tile allows, and everything below it moves with its lower edge.
- (void)place {
    if (!_state) {
        let width = NSWidth(self.bounds), lower = (width - LWPodcastTileWidth) / 2;
        self.cover.frame = NSMakeRect(0, 0, width, width);
        [_name placeAtLeft:0 top:width + kNameGap width:width];
        let sign = ceil(_people.image.size.width), left = sign + kFollowersGap;
        [_number placeAtLeft:left top:width + kFollowersTop width:width - left];
        _people.frame = NSMakeRect(0, NSMidY(_number.frame) - kFollowersSign, sign, 2 * kFollowersSign);
        self.play.frame = NSMakeRect((width - kPlayEdge) / 2, lower + kPlayTop, kPlayEdge, kPlayEdge);
        self.subscribe.frame = NSMakeRect((width - kSubscribeEdge) / 2, lower + kSubscribeTop, kSubscribeEdge, kSubscribeEdge);
        [_badge setFrameOrigin:NSMakePoint(width + kBadgeReach + kBadgeEdge - NSWidth(_badge.frame), -kBadgeReach - kBadgeEdge)];
        return;
    }

    let edge = NSWidth(self.bounds) - 2 * LWPodcastTileReach, below = kLargeTop + edge;
    self.cover.frame = NSMakeRect(LWPodcastTileReach, kLargeTop, edge, edge);
    [_name placeAtLeft:LWPodcastTileReach top:below + kLargeName width:edge];
    [_state placeAtLeft:LWPodcastTileReach top:below + kLargeState width:edge];
    [_followers placeAtLeft:LWPodcastTileReach top:below + kLargeFollowers width:edge];
    let cover = self.cover.frame;
    self.play.frame = NSMakeRect(NSMidX(cover) - kLargePlayEdge / 2, NSMidY(cover) - kLargePlayEdge / 2, kLargePlayEdge, kLargePlayEdge);
    let button = self.subscribe.intrinsicContentSize;
    self.subscribe.frame = NSMakeRect(LWPodcastTileReach, below + kLargeButton, MIN(button.width, edge), button.height);
}

- (void)refresh {
    [super refresh];
    if (self.isFaded) self.play.hidden = YES;
    if (![_name.stringValue isEqualToString:self.podcast.name]) _name.stringValue = self.podcast.name;
    _name.markedRange = [LWShelfSearch rangeOfText:self.searchedText ?: @"" inName:self.podcast.name];
    if (_state) {
        let now = NSDate.date;
        _state.stringValue = [LWShelfWords stateOfPodcast:self.podcast now:now] ?: @"";
        _followers.stringValue = [LWShelfWords followersOfPodcast:self.podcast] ?: @"";
        self.hotspot.accessibilityHelp = [LWShelfWords factsOfPodcast:self.podcast now:now];
        self.subscribe.chosen = self.podcast.isSubscribed;
        [self place];
        return;
    }

    let followers = self.podcast.followers;
    _number.stringValue = followers > 0 ? [LWAppLanguage textOfNumber:@(followers) style:NSNumberFormatterDecimalStyle] : @"";
    _number.hidden = _people.hidden = followers <= 0;
    self.hotspot.accessibilityHelp = [LWShelfWords factsOfPodcast:self.podcast now:NSDate.date];
    let isLive = LWShelfBroadcastIsAudible(self.podcast.broadcast);
    if (isLive && !_badge) {
        _badge = [LWLiveBadge new];
        [self addSubview:_badge positioned:NSWindowBelow relativeTo:self.hotspot];
        [self place];
    }
    _badge.hidden = !isLive;
}

- (void)pointerIsOver:(BOOL)isOver down:(BOOL)isDown { [self.cover raise:isOver animated:!self.prefersNoMotion]; }

- (void)setFaded:(BOOL)faded {
    if (faded == _faded) return;

    _faded = faded;
    self.hotspot.hidden = self.subscribe.hidden = faded;
    self.play.hidden = faded || !LWShelfBroadcastIsAudible(self.podcast.broadcast);
    LWShelfFade(self.layer, faded ? kFaded : 1, self.window && !self.isHidden ? kFilterTime : 0, 0);
}

@end
