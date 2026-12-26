//
//  LWPodcastCell.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWPodcastCell.h"
#import "LWShelfMotion.h"
#import "LWShelfMenu.h"
#import "LWShelfSheetView.h"
#import "LWShelfWords.h"
#import "Macros.h"

/// The dark ground that carries a white sign on any cover.
static const CGFloat kGroundStrength = 0.65;

/// From this opacity on a button on a cover counts as seen.
static const float kSeen = 0.5F;

/// A round button with a white edge, which stays visible on a dark cover.
@interface LWCoverButton : LWPillButton

- (instancetype)initWithEdge:(CGFloat)edge;

/// Shows another symbol.
- (void)showSign:(NSString *)name;

@end

@implementation LWCoverButton

- (instancetype)initWithEdge:(CGFloat)edge {
    if (!(self = [super initWithTitle:@"" height:edge])) return nil;

    self.fillColor = [NSColor colorWithCalibratedWhite:0 alpha:kGroundStrength];
    self.letteringColor = NSColor.whiteColor;
    self.layer.opacity = 0;
    return self;
}

/**
 A click goes to what is seen, so a button that is faded out leaves it to the cover below.

 What is on screen counts rather than what the button fades to. The cover loses the pointer to its button a moment before the button has it,
 and the button would otherwise vanish from below the pointer. The keyboard and VoiceOver do not ask here and reach it at any time.
 */
- (NSView *)hitTest:(NSPoint)point {
    return (self.layer.presentationLayer ?: self.layer).opacity < kSeen ? nil : [super hitTest:point];
}

- (void)showSign:(NSString *)name {
    let size = [NSImageSymbolConfiguration configurationWithPointSize:round(NSHeight(self.frame) * 0.42) weight:NSFontWeightRegular];
    self.icon = [[NSImage imageWithSystemSymbolName:name accessibilityDescription:nil] imageWithSymbolConfiguration:size];
}

- (void)drawRect:(NSRect)dirtyRect {
    [super drawRect:dirtyRect];
    [NSColor.whiteColor setStroke];
    [[NSBezierPath bezierPathWithOvalInRect:NSInsetRect(self.bounds, 0.5, 0.5)] stroke];
}

@end

@implementation LWPodcastCell {
    /// What is only seen below the pointer and the focus.
    NSMutableArray<LWCoverButton *> *_coverButtons;
    /// Whoever wears the blue frame of the keyboard.
    __weak LWShelfHotspot *_framed;
    /// The signs that are shown, so nothing is drawn again without need.
    NSString *_playSign, *_subscribeSign;
}

- (instancetype)initWithSize:(NSSize)size source:(id<LWShelfSource>)source coverEdge:(CGFloat)edge radius:(CGFloat)radius {
    if (!(self = [super initWithFrame:(NSRect) {NSZeroPoint, size}])) return nil;

    _source = source;
    _coverButtons = NSMutableArray.new;
    self.wantsLayer = YES;
    self.layer.masksToBounds = NO;
    _cover = [[LWPodcastCoverView alloc] initWithEdge:edge radius:radius];
    [self addSubview:_cover];
    _hotspot = [[LWShelfHotspot alloc] initWithFrame:self.bounds];
    _hotspot.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    _hotspot.layer.cornerRadius = radius;

    @weakify(self);
    _hotspot.action = ^{ @strongify(self); if (self.open && self.podcast) self.open(self.podcast.identifier); };
    [self followPointerOf:_hotspot];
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
    if (isOther) for (LWShelfHotspot *spot in [@[_hotspot] arrayByAddingObjectsFromArray:_coverButtons]) if (spot.isOver) [spot pointerIsOver:NO down:NO];
    if (podcast) [self refresh];
}

- (void)refresh {
    [self.cover showPodcast:self.podcast source:self.source];
    self.hotspot.accessibilityLabel = [LWShelfWords labelOfPodcast:self.podcast now:NSDate.date];
    if (_play) [self refreshPlay];
    if (!_subscribe) return;

    let title = self.podcast.isSubscribed ? NSLocalizedString(@"Subscribed", @"Button on a front") : NSLocalizedString(@"Subscribe", @"Button on a front");
    if ([_coverButtons containsObject:(LWCoverButton *)_subscribe]) {
        // It offers what can be done, not what is.
        let sign = self.podcast.isSubscribed ? @"hand.thumbsdown.fill" : @"hand.thumbsup.fill";
        if (![sign isEqualToString:_subscribeSign]) [(LWCoverButton *)_subscribe showSign:_subscribeSign = sign];
    }
    else if (![_subscribe.title isEqualToString:title]) _subscribe.title = title;
    _subscribe.toolTip = [LWShelfWords actionOfSubscriptionTo:self.podcast];
    _subscribe.accessibilityLabel = [NSString stringWithFormat:@"%@, %@", title, self.podcast.name];
}

- (void)refreshPlay {
    let isListening = [self.source.listeningID isEqualToString:self.podcast.identifier];
    _play.hidden = !LWShelfBroadcastIsAudible(self.podcast.broadcast);
    let sign = isListening ? @"pause.fill" : @"play.fill";
    if (![sign isEqualToString:_playSign]) [(LWCoverButton *)_play showSign:_playSign = sign];
    _play.accessibilityLabel = [NSString stringWithFormat:isListening ? NSLocalizedString(@"Pause %@", @"Round button on a spine")
                                                                      : NSLocalizedString(@"Listen to %@ live", @"Round button on a spine"), self.podcast.name];
    _play.toolTip = _play.accessibilityLabel;
}

// MARK: - Buttons

- (void)addPlayButtonWithEdge:(CGFloat)edge {
    let play = [[LWCoverButton alloc] initWithEdge:edge];
    _play = play;
    @weakify(self);
    play.action = ^{
        @strongify(self);
        if (self.podcast) [self.source toggleListening:self.podcast.identifier];
    };
    [self addCoverButton:play];
}

- (void)addSubscribeButton {
    [self addSubscribeButton:[[LWPillButton alloc] initWithTitle:NSLocalizedString(@"Subscribe", @"Button on a front") height:LWPillHeight]];
    [self addSubview:_subscribe];
}

- (void)addSubscribeButtonOnCoverWithEdge:(CGFloat)edge {
    let button = [[LWCoverButton alloc] initWithEdge:edge];
    [self addSubscribeButton:button];
    [self addCoverButton:button];
}

- (void)addCoverButton:(LWCoverButton *)button {
    [_coverButtons addObject:button];
    [self followPointerOf:button];
    @weakify(self);
    for (LWShelfHotspot *spot in @[_hotspot, button]) {
        @weakify(spot);
        spot.frameDidChange = ^(BOOL isShown) {
            @strongify(self, spot);
            if (isShown) self->_framed = spot;
            else if (self->_framed == spot) self->_framed = nil;
            [self showCoverButtons];
        };
    }
    [self addSubview:button];
}

/// The cover and its buttons react as one, although each button takes the pointer from the area below it.
- (void)followPointerOf:(LWShelfHotspot *)spot {
    @weakify(self, spot);
    spot.look = ^(BOOL over, BOOL down) {
        @strongify(self, spot);
        [self pointerIsOver:self.isBelowPointer down:down && spot == self.hotspot];
        [self showCoverButtons];
    };
}

- (BOOL)isBelowPointer {
    if (_hotspot.isOver) return YES;
    for (LWCoverButton *button in _coverButtons) if (button.isOver) return YES;
    return NO;
}

- (void)showCoverButtons {
    let isShown = self.isBelowPointer || _framed;
    for (LWCoverButton *button in _coverButtons) LWShelfFade(button.layer, isShown, LWShelfFadeTime, 0);
}

- (void)addSubscribeButton:(LWPillButton *)button {
    _subscribe = button;
    @weakify(self);
    _subscribe.action = ^{
        @strongify(self);
        if (self.podcast) [self.source toggleSubscription:self.podcast.identifier];
    };
}

- (void)pointerIsOver:(BOOL)isOver down:(BOOL)isDown {}

/// A scroll view above would take the arrows for itself.
- (void)keyDown:(NSEvent *)event {
    if (![LWShelfSheetOf(self) moveFocusWithEvent:event]) [super keyDown:event];
}

@end
