//
//  LWLiveCard.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWLiveCard.h"
#import "LWCoverPalette.h"
#import "LWLiveBars.h"
#import "LWShelfLettering.h"
#import "LWShelfMotion.h"
#import "LWShelfPictures.h"
#import "LWShelfWords.h"
#import "Macros.h"
#import "NSColor+Shelf.h"
#import "NSTextField+Shelf.h"

const CGFloat LWLiveCardWidth = 414, LWLiveCardHeight = 96;

static const CGFloat kRadius = 16, kCoverEdge = 72, kInset = 12, kGap = 16, kBarsRight = 20;
static const CGFloat kLit = 0.06, kPressed = 0.13;

@implementation LWLiveCard {
    CALayer *_light, *_sign;
    LWLiveBars *_bars;
    NSTextField *_name, *_note;
    LWCoverColors _colors;
    /// The podcast and the book the colors were chosen for.
    NSString *_identifier, *_bookID;
    BOOL _isOver;
}

- (instancetype)initWithSource:(id<LWShelfSource>)source {
    self = [super initWithSize:NSMakeSize(LWLiveCardWidth, LWLiveCardHeight) source:source coverEdge:kCoverEdge radius:10];
    if (!self) return nil;

    self.layer.cornerRadius = self.hotspot.layer.cornerRadius = kRadius;
    [self.cover setFrameOrigin:NSMakePoint(kInset, kInset)];
    _light = CALayer.layer;
    _light.frame = self.bounds;
    _light.cornerRadius = kRadius;
    _light.zPosition = -1;
    _light.opacity = 0;
    _bars = LWLiveBars.layer;
    _bars.position = CGPointMake(LWLiveCardWidth - kBarsRight - LWLiveBars.size.width / 2, LWLiveCardHeight / 2);
    _sign = CALayer.layer;
    _sign.position = _bars.position;
    _sign.opacity = 0;
    for (CALayer *layer in @[_light, _bars, _sign]) [self.layer addSublayer:layer];

    _name = [NSTextField shelfLabelWithSize:20 weight:LWShelfStrongWeight color:NSColor.blackColor];
    _note = [NSTextField shelfLabelWithSize:14 weight:NSFontWeightRegular color:NSColor.blackColor];
    let left = kInset + kCoverEdge + kGap, width = LWLiveCardWidth - kBarsRight - LWLiveBars.size.width - kGap - left;
    [_name placeAtLeft:left top:25 width:width];
    [_note placeAtLeft:left top:50 width:width];
    for (NSTextField *line in @[_name, _note]) {
        line.accessibilityElement = NO;
        [self addSubview:line positioned:NSWindowBelow relativeTo:self.hotspot];
    }

    @weakify(self);
    self.cover.didArrive = ^{ @strongify(self); [self takeColorsOfCover]; };
    return self;
}

- (void)refresh {
    let podcast = self.podcast;
    let isOther = ![_name.stringValue isEqualToString:podcast.name] || ![_identifier isEqualToString:podcast.identifier];
    let isOtherBook = ![_bookID isEqualToString:podcast.bookID];
    _identifier = podcast.identifier;
    _bookID = podcast.bookID;
    if (!isOther && isOtherBook && self.cover.picture) [self takeColorsOfCover];
    else if (isOther || isOtherBook) [self showColors:[LWCoverPalette.sharedPalette colorsForPodcast:podcast.identifier name:podcast.name cover:NULL]];
    [super refresh];
    _name.stringValue = self.podcast.name;
    _note.stringValue = [LWShelfWords broadcastOfPodcast:self.podcast now:NSDate.date] ?: @"";
    [self showState];
}

/// Reading the colors out of a cover takes too long for the main thread.
- (void)takeColorsOfCover {
    let podcast = self.podcast;
    id cover = self.cover.picture;
    @weakify(self);
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        let colors = [LWCoverPalette.sharedPalette colorsForPodcast:podcast.identifier name:podcast.name cover:(__bridge CGImageRef)cover];
        dispatch_async(dispatch_get_main_queue(), ^{
            @strongify(self);
            if ([self.podcast.identifier isEqualToString:podcast.identifier]) [self showColors:colors];
        });
    });
}

- (void)showColors:(LWCoverColors)colors {
    _colors = colors;
    let ink = [NSColor colorWithShelfValue:colors.ink];
    LWShelfAtOnce(^{
        self.layer.backgroundColor = [NSColor colorWithShelfValue:colors.ground].CGColor;
        self->_light.backgroundColor = ink.CGColor;
        self->_bars.color = ink.CGColor;
    });
    _name.textColor = _note.textColor = ink;
    [self showSign];
}

- (void)showSign {
    let scale = self.window.backingScaleFactor ?: 2;
    id sign = [LWShelfPictures sign:self.isListening ? LWShelfSignPause : LWShelfSignPlay color:[NSColor colorWithShelfValue:_colors.ink] scale:scale];
    let size = [LWShelfPictures sizeOfPicture:sign scale:scale];
    LWShelfAtOnce(^{
        self->_sign.contents = sign;
        self->_sign.bounds = CGRectMake(0, 0, size.width, size.height);
    });
}

- (void)showState {
    let isAudible = LWShelfBroadcastIsAudible(self.podcast.broadcast);
    if (isAudible) {
        self.hotspot.accessibilityLabel = [NSString stringWithFormat:self.isListening ? NSLocalizedString(@"Pause %@", @"Round button on a spine")
                                                                                      : NSLocalizedString(@"Listen to %@ live", @"Round button on a spine"), self.podcast.name];
        self.hotspot.accessibilityHelp = [LWShelfWords labelOfPodcast:self.podcast now:NSDate.date];
    }
    _bars.swinging = isAudible && self.isAwake && !self.isListening;
    if (!_bars.isSwinging && !(self.isListening && self.isAwake)) [_bars showLevels:nil];
    // Under the pointer the sign tells what a click does.
    LWShelfFade(_sign, _isOver && isAudible, LWShelfFadeTime, 0);
    LWShelfFade(_bars, !(_isOver && isAudible), LWShelfFadeTime, 0);
}

- (void)setListening:(BOOL)listening {
    if (listening == _listening) return;

    _listening = listening;
    [self showSign];
    [self showState];
}

- (void)setAwake:(BOOL)awake {
    if (awake == _awake) return;

    _awake = awake;
    [self showState];
}

- (void)showLevels:(NSArray<NSNumber *> *)bands { if (self.isListening && self.isAwake) [_bars showLevels:bands]; }

- (void)pointerIsOver:(BOOL)isOver down:(BOOL)isDown {
    LWShelfFade(_light, isDown ? (float)kPressed : isOver ? (float)kLit : 0, LWShelfFadeTime, 0);
    if (isOver == _isOver) return;

    _isOver = isOver;
    [self showState];
}

@end
