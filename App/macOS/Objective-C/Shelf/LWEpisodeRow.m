//
//  LWEpisodeRow.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWEpisodeRow.h"
#import "LWEpisodeWords.h"
#import "LWShelfLettering.h"
#import "LWShelfMotion.h"
#import "Macros.h"
#import "NSColor+Shelf.h"

const CGFloat LWEpisodeRowHeight = 58, LWEpisodeRowPadding = 12;
static const CGFloat kRadius = 12;
/// The middles of the capital letters of both lines. The length stands on the line of the title.
static const CGFloat kTitle = 20.5, kTime = 21.5, kLine = 39.5;
static const CGFloat kBarTop = 50, kBarHeight = 3;
/// The room between the title and the length.
static const CGFloat kGap = 14;
static const CGFloat kLineAlpha = 0.75, kHeardAlpha = 0.64, kPaleAlpha = 0.5, kBarAlpha = 0.12;

@implementation LWEpisodeRow {
    NSColor *_ground, *_ink;
    CALayer *_bar, *_fill;
}

- (instancetype)initWithFrame:(NSRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;

    _ground = NSColor.shelfTextColor;
    _ink = NSColor.shelfPaperColor;
    _bar = CALayer.layer;
    _bar.cornerRadius = kBarHeight / 2;
    _bar.masksToBounds = YES;
    _bar.hidden = YES;
    _fill = CALayer.layer;
    _fill.anchorPoint = CGPointZero;
    [_bar addSublayer:_fill];
    [self.layer addSublayer:_bar];
    return self;
}

- (NSAccessibilityRole)accessibilityRole { return NSAccessibilityRowRole; }
- (NSString *)accessibilityLabel { 
    if (!self.episode) return nil;
    let label = [LWEpisodeWords labelOfEpisode:self.episode];
    return self.line.length ? [NSString stringWithFormat:@"%@, %@", label, self.line] : label;
}
- (NSString *)accessibilityValueDescription { return self.isPlaying ? NSLocalizedString(@"Playing Now", @"VoiceOver value of a chapter") : nil; }
- (BOOL)isAccessibilitySelected { return self.isChosen; }

- (NSArray<NSAccessibilityCustomAction *> *)accessibilityCustomActions {
    if (!self.returnAction) return nil;
    let name = self.isPlaying ? NSLocalizedString(@"Pause", @"Button on a front") : NSLocalizedString(@"Listen", @"Button of an episode");
    @weakify(self);
    return @[[[NSAccessibilityCustomAction alloc] initWithName:name handler:^BOOL{ @strongify(self); if (self.returnAction) self.returnAction(); return YES; }]];
}

- (void)setFrameSize:(NSSize)size {
    [super setFrameSize:size];
    self.layer.cornerRadius = kRadius;
    [self placeBar];
}

- (void)placeBar {
    let episode = self.episode;
    let isStarted = episode.position > 0 && episode.duration > 0;
    LWShelfAtOnce(^{
        self->_bar.hidden = !isStarted;
        self->_bar.frame = CGRectMake(LWEpisodeRowPadding, kBarTop, MAX(0, NSWidth(self.bounds) - 2 * LWEpisodeRowPadding), kBarHeight);
        self->_fill.bounds = self->_bar.bounds;
        let part = isStarted ? MIN(1, episode.position / episode.duration) : 0;
        self->_fill.position = CGPointMake((part - 1) * NSWidth(self->_bar.bounds), 0);
    });
    [self colorBar];
}

- (void)colorBar {
    let text = self.isChosen ? _ink : NSColor.shelfTextColor;
    [self.effectiveAppearance performAsCurrentDrawingAppearance:^{
        LWShelfAtOnce(^{
            self->_bar.backgroundColor = [text colorWithAlphaComponent:self.isChosen ? 2 * kBarAlpha : kBarAlpha].CGColor;
            self->_fill.backgroundColor = text.CGColor;
        });
    }];
}

- (void)viewDidChangeEffectiveAppearance {
    [super viewDidChangeEffectiveAppearance];
    [self colorBar];
    self.needsDisplay = YES;
}

- (void)setEpisode:(LWEpisode *)episode {
    _episode = episode;
    [self placeBar];
    self.needsDisplay = YES;
}

- (void)setLine:(NSString *)line {
    _line = [line copy];
    self.needsDisplay = YES;
}

- (void)setChosen:(BOOL)chosen {
    if (chosen == _chosen) return;
    _chosen = chosen;
    [self colorBar];
    [self redraw];
}

- (void)setPale:(BOOL)pale {
    if (pale == _pale) return;
    _pale = pale;
    [self redraw];
}

- (void)setGround:(NSColor *)ground ink:(NSColor *)ink {
    _ground = ground;
    _ink = ink;
    [self colorBar];
    self.needsDisplay = YES;
}

- (void)drawRect:(NSRect)dirtyRect {
    let text = self.isChosen ? _ink : NSColor.shelfTextColor;
    if (self.isChosen) [_ground setFill];
    else [[text colorWithAlphaComponent:self.isPressed ? 0.1 : self.isLit ? 0.05 : 0] setFill];
    [[NSBezierPath bezierPathWithRoundedRect:self.bounds xRadius:kRadius yRadius:kRadius] fill];
    let episode = self.episode;
    if (!episode) return;

    // Whoever asks for more contrast tells a heard episode by the weight of its title.
    let isStrong = NSWorkspace.sharedWorkspace.accessibilityDisplayShouldIncreaseContrast;
    let isHeard = episode.isHeard && episode.position <= 0 && !self.isChosen;
    let strength = self.isPale ? kPaleAlpha : 1;
    NSColor *(^color)(CGFloat) = ^NSColor *(CGFloat alpha) { return [text colorWithAlphaComponent:(isStrong ? 1 : alpha) * strength]; };
    let lineColor = color(isHeard ? kHeardAlpha : kLineAlpha);
    let small = [NSFont monospacedDigitSystemFontOfSize:13.5 weight:NSFontWeightRegular];
    let right = NSWidth(self.bounds) - LWEpisodeRowPadding, room = right - LWEpisodeRowPadding;

    let time = [[LWShelfLettering alloc] initWithText:[LWEpisodeWords timeOfEpisode:episode] font:small limit:room / 2];
    [time drawAtLeft:right - time.width middle:kTime color:lineColor];
    let title = [[LWShelfLettering alloc] initWithText:episode.title font:[NSFont systemFontOfSize:16 weight:isHeard ? NSFontWeightRegular : LWShelfStrongWeight]
                                                 limit:room - (time.width > 0 ? time.width + kGap : 0)];
    [title drawAtLeft:LWEpisodeRowPadding middle:kTitle color:color(isHeard ? kHeardAlpha : 1)];
    // The date has to be seen, however long the sentence before it is.
    [self drawLineWithFont:small room:room color:lineColor];
}

- (void)drawLineWithFont:(NSFont *)font room:(CGFloat)room color:(NSColor *)color {
    let whole = self.line ?: [LWEpisodeWords lineOfEpisode:self.episode];
    var line = [[LWShelfLettering alloc] initWithText:whole font:font limit:CGFLOAT_MAX];
    if (line.width <= room || self.line || !self.episode.date) {
        if (line.width > room) line = [[LWShelfLettering alloc] initWithText:whole font:font limit:room];
        [line drawAtLeft:LWEpisodeRowPadding middle:kLine color:color];
        return;
    }
    let date = [[LWShelfLettering alloc] initWithText:[LWEpisodeWords textOfDate:self.episode.date] font:font limit:room];
    let summary = [[LWShelfLettering alloc] initWithText:self.episode.summary font:font limit:room - date.width - kGap];
    [summary drawAtLeft:LWEpisodeRowPadding middle:kLine color:color];
    [date drawAtLeft:LWEpisodeRowPadding + room - date.width middle:kLine color:color];
}

@end
