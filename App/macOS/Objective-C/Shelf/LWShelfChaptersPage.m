//
//  LWShelfChaptersPage.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWShelfChaptersPage.h"
#import "LWEpisode.h"
#import "LWShelfLettering.h"
#import "LWShelfMotion.h"
#import "LWShelfPlayer.h"
#import "LWShelfPlayerWords.h"
#import "Macros.h"
#import "NSColor+Shelf.h"

static const CGFloat kFirstRow = 18, kRowHeight = 50, kRowPadding = 14, kRowRadius = 12;
static const CGFloat kLine = 23, kTimeWidth = 74;
static const CGFloat kBarTop = 39, kBarHeight = 3;
static const CGFloat kTimeAlpha = 0.65, kPastAlpha = 0.6, kRestAlpha = 0.13;

@implementation LWChapterRow {
    LWEpisodeChapter *_chapter;
    NSColor *_ground, *_ink;
    CALayer *_bar, *_fill;
}

- (instancetype)initWithChapter:(LWEpisodeChapter *)chapter {
    if (!(self = [super initWithFrame:NSZeroRect])) return nil;

    _chapter = chapter;
    self.accessibilityLabel = [NSString stringWithFormat:@"%@, %@", chapter.title, [LWShelfPlayerWords textOfTime:chapter.start]];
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

- (void)setFrameSize:(NSSize)size {
    [super setFrameSize:size];
    self.layer.cornerRadius = kRowRadius;
    LWShelfAtOnce(^{
        self->_bar.frame = CGRectMake(kRowPadding, kBarTop, MAX(0, size.width - 2 * kRowPadding), kBarHeight);
        self->_fill.bounds = self->_bar.bounds;
    });
    [self moveFill];
}

- (void)setGround:(NSColor *)ground ink:(NSColor *)ink {
    _ground = ground;
    _ink = ink;
    LWShelfAtOnce(^{
        self->_bar.backgroundColor = [ink colorWithAlphaComponent:kRestAlpha].CGColor;
        self->_fill.backgroundColor = ink.CGColor;
    });
    self.needsDisplay = YES;
}

- (void)showCurrent:(BOOL)isCurrent past:(BOOL)isPast {
    if (isCurrent == _isCurrent && isPast == _isPast) return;
    _isCurrent = isCurrent;
    _isPast = isPast;
    self.accessibilityValueDescription = isCurrent ? NSLocalizedString(@"Playing Now", @"VoiceOver value of a chapter") : nil;
    LWShelfAtOnce(^{ self->_bar.hidden = !isCurrent; });
    [self redraw];
}

- (void)setHeard:(double)heard {
    _heard = MIN(1, MAX(0, heard));
    [self moveFill];
}

- (void)moveFill { LWShelfAtOnce(^{ self->_fill.position = CGPointMake((self.heard - 1) * NSWidth(self->_bar.bounds), 0); }); }

- (void)drawRect:(NSRect)dirtyRect {
    let shape = [NSBezierPath bezierPathWithRoundedRect:self.bounds xRadius:kRowRadius yRadius:kRowRadius];
    let text = self.isCurrent ? _ink : NSColor.shelfTextColor;
    if (self.isCurrent) [_ground setFill];
    else [[text colorWithAlphaComponent:self.isPressed ? 0.1 : self.isLit ? 0.05 : 0] setFill];
    [shape fill];

    let strength = self.isPast ? kPastAlpha : 1;
    let time = [[LWShelfLettering alloc] initWithText:[LWShelfPlayerWords textOfTime:_chapter.start]
                                                 font:[NSFont monospacedDigitSystemFontOfSize:15 weight:NSFontWeightRegular] limit:kTimeWidth];
    [time drawAtLeft:kRowPadding middle:kLine color:[text colorWithAlphaComponent:kTimeAlpha * strength]];
    let title = [[LWShelfLettering alloc] initWithText:_chapter.title font:[NSFont systemFontOfSize:17 weight:LWShelfStrongWeight]
                                                 limit:NSWidth(self.bounds) - 2 * kRowPadding - kTimeWidth];
    [title drawAtLeft:kRowPadding + kTimeWidth middle:kLine color:[text colorWithAlphaComponent:strength]];
}

@end

@implementation LWShelfChaptersPage {
    LWShelfPlayer *_player;
    NSArray<LWEpisodeChapter *> *_shown;
}

- (instancetype)initWithPlayer:(LWShelfPlayer *)player {
    if (!(self = [super initWithTitle:LWShelfPlayerWords.chaptersPage])) return nil;

    _player = player;
    _shown = @[];
    _rows = @[];
    return self;
}

- (void)setGround:(NSColor *)ground ink:(NSColor *)ink {
    [super setGround:ground ink:ink];
    for (LWChapterRow *row in self.rows) [row setGround:ground ink:ink];
}

- (void)refresh {
    let chapters = _player.chapters;
    // Without chapters the page is on its way out and keeps what it shows.
    if (chapters.count && ![chapters isEqualToArray:_shown]) {
        let rows = [NSMutableArray<LWChapterRow *> new];
        for (LWEpisodeChapter *chapter in chapters) {
            let row = [[LWChapterRow alloc] initWithChapter:chapter];
            [row setGround:self.ground ink:self.ink];
            @weakify(self);
            row.action = ^{ @strongify(self); [self->_player jumpTo:chapter.start]; };
            [rows addObject:row];
        }
        _shown = chapters;
        _rows = rows;
        [self takeViews:rows];
    }
    [self refreshTime];
}

- (void)refreshTime {
    let current = _player.chapterIndex;
    if (_player.chapters != _shown && ![_player.chapters isEqualToArray:_shown]) return;

    for (NSUInteger i = 0; i < self.rows.count; i++) {
        let isCurrent = i == current;
        [self.rows[i] showCurrent:isCurrent past:current != NSNotFound && i < current];
        if (!isCurrent) continue;
        let end = i + 1 < _shown.count ? _shown[i + 1].start : _player.length;
        let length = end - _shown[i].start;
        self.rows[i].heard = length > 0 ? (_player.heardTime - _shown[i].start) / length : 0;
    }
}

- (CGFloat)layoutSheetFrom:(CGFloat)top width:(CGFloat)width {
    var y = top + kFirstRow;
    for (LWChapterRow *row in self.rows) {
        row.frame = NSMakeRect(LWPlayerPageMargin - kRowPadding, y, width + 2 * kRowPadding, kRowHeight);
        y += kRowHeight;
    }
    return y;
}

@end
