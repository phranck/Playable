//
//  LWPodcastRow.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWPodcastRow.h"
#import "LWMarkedLabel.h"
#import "LWShelfLettering.h"
#import "LWShelfMotion.h"
#import "LWShelfPlayerWords.h"
#import "LWShelfSearch.h"
#import "LWShelfWords.h"
#import "Macros.h"
#import "NSColor+Shelf.h"
#import "NSTextField+Shelf.h"

const CGFloat LWPodcastRowHeight = 90, LWPodcastRowHeightCompact = 62;
const CGFloat LWPodcastRowReach = 12;

static const CGFloat kEdge = 68, kEdgeCompact = 46;
static const CGFloat kPlayEdge = 40, kPlayEdgeCompact = 30;
static const CGFloat kGap = 16;
static const CGFloat kGroundRadius = 16;
static const CGFloat kGroundRest = 0.05, kGroundPressed = 0.09;

@implementation LWPodcastRow {
    LWMarkedLabel *_name, *_text, *_facts;
    CALayer *_ground;
    BOOL _isCompact;
}

- (instancetype)initWithWidth:(CGFloat)width source:(id<LWShelfSource>)source compact:(BOOL)isCompact {
    let height = isCompact ? LWPodcastRowHeightCompact : LWPodcastRowHeight;
    self = [super initWithSize:NSMakeSize(width, height) source:source coverEdge:isCompact ? kEdgeCompact : kEdge radius:isCompact ? 9 : 12];
    if (!self) return nil;

    _isCompact = isCompact;
    self.hotspot.layer.cornerRadius = kGroundRadius;
    _ground = CALayer.layer;
    _ground.cornerRadius = kGroundRadius;
    _ground.opacity = 0;
    _ground.zPosition = -1;
    [self.layer addSublayer:_ground];

    _name = [LWMarkedLabel shelfLabelWithSize:isCompact ? 15 : 17 weight:LWShelfStrongWeight color:NSColor.shelfTextColor];
    _text = [LWMarkedLabel shelfLabelWithSize:14 weight:NSFontWeightRegular color:NSColor.shelfSecondaryTextColor];
    _facts = [LWMarkedLabel shelfLabelWithSize:14 weight:NSFontWeightRegular color:NSColor.shelfSecondaryTextColor];
    for (LWMarkedLabel *line in @[_name, _text, _facts]) [self addSubview:line positioned:NSWindowBelow relativeTo:self.hotspot];

    [self addSubscribeButton];
    [self addPlayButtonWithEdge:isCompact ? kPlayEdgeCompact : kPlayEdge];
    [self place];
    return self;
}

- (void)setFrameSize:(NSSize)size {
    [super setFrameSize:size];
    LWShelfAtOnce(^{ self->_ground.frame = self.bounds; });
    [self place];
}

- (void)place {
    if (!self.subscribe) return;

    let height = NSHeight(self.bounds), edge = NSHeight(self.cover.frame);
    [self.cover setFrameOrigin:NSMakePoint(LWPodcastRowReach, (height - edge) / 2)];
    let cover = self.cover.frame;
    let play = NSHeight(self.play.frame);
    self.play.frame = NSMakeRect(NSMidX(cover) - play / 2, NSMidY(cover) - play / 2, play, play);
    let button = self.subscribe.intrinsicContentSize;
    let right = NSWidth(self.bounds) - LWPodcastRowReach - button.width;
    self.subscribe.frame = NSMakeRect(right, (height - button.height) / 2, button.width, button.height);

    let left = NSMaxX(self.cover.frame) + kGap, width = right - kGap - left;
    var y = (height - (_text.isHidden ? 20 : _facts.isHidden ? 40 : 60)) / 2 - 1;
    for (LWMarkedLabel *line in @[_name, _text, _facts]) {
        if (line.isHidden) continue;
        [line placeAtLeft:left top:y width:width];
        y += line == _name ? 22 : 20;
    }
}

- (void)refresh {
    [super refresh];
    let podcast = self.podcast;
    if (![_name.stringValue isEqualToString:podcast.name]) _name.stringValue = podcast.name;
    _name.markedRange = [LWShelfSearch rangeOfText:self.searchedText ?: @"" inName:podcast.name];
    // A description may have several paragraphs, and only the beginning has room.
    let words = [podcast.text substringToIndex:[podcast.text rangeOfComposedCharacterSequencesForRange:NSMakeRange(0, MIN(podcast.text.length, 200U))].length];
    let text = [[words componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] componentsJoinedByString:@" "];
    let facts = [LWShelfWords factsOfPodcast:podcast now:NSDate.date];
    _text.stringValue = _isCompact ? [self creatorAndListeners] : text;
    _facts.stringValue = _isCompact ? @"" : facts;
    if (!_isCompact && !text.length) {
        _text.stringValue = facts;
        _facts.stringValue = @"";
    }
    _text.hidden = !_text.stringValue.length;
    _facts.hidden = !_facts.stringValue.length;
    self.hotspot.accessibilityHelp = [@[_text.stringValue, _facts.stringValue] componentsJoinedByString:@". "];

    if (_isCompact) {
        // Nothing in the search is subscribed yet, so its dark button invites. In Browse it tells what is in the shelf already.
        self.subscribe.fillColor = podcast.isSubscribed ? nil : NSColor.shelfTextColor;
        self.subscribe.letteringColor = podcast.isSubscribed ? nil : NSColor.shelfPaperColor;
    }
    else self.subscribe.chosen = podcast.isSubscribed;
    [self place];
}

/// The little that fits into a compact row. Whoever is on air also tells how many listen.
- (NSString *)creatorAndListeners {
    let listeners = [LWShelfPlayerWords textOfListeners:self.podcast.listeners];
    if (!listeners.length) return self.podcast.creator;
    return self.podcast.creator.length ? [@[self.podcast.creator, listeners] componentsJoinedByString:@", "] : listeners;
}

- (void)pointerIsOver:(BOOL)isOver down:(BOOL)isDown {
    [self.effectiveAppearance performAsCurrentDrawingAppearance:^{
        LWShelfAtOnce(^{ self->_ground.backgroundColor = [NSColor.shelfTextColor colorWithAlphaComponent:isDown ? kGroundPressed : kGroundRest].CGColor; });
    }];
    LWShelfFade(_ground, isOver, LWShelfFadeTime, 0);
}

@end
