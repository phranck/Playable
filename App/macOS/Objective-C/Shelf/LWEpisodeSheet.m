//
//  LWEpisodeSheet.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWEpisodeSheet.h"
#import "LWEpisode.h"
#import "LWEpisodeText.h"
#import "LWEpisodeWords.h"
#import "LWPillButton.h"
#import "LWShelfHeading.h"
#import "LWShelfLettering.h"
#import "LWShelfPlayerWords.h"
#import "LWShelfScrollView.h"
#import "Macros.h"
#import "NSColor+Shelf.h"
#import "NSTextField+Shelf.h"

/// The margin on all sides, and the distances below the head, the buttons and the description.
static const CGFloat kMargin = 34, kTitleGap = 4, kButtonGap = 16, kTextGap = 24, kChaptersGap = 28;
static const CGFloat kTitleSize = 32;
static const CGFloat kRowHeight = 32, kRowPadding = 8, kRowRadius = 8, kTimeGap = 10, kLongestTime = 90;

/// A chapter. A click plays it from its beginning.
@interface LWEpisodeChapterRow : LWShelfControl
@property (nonatomic, strong) LWEpisodeChapter *chapter;
/// Where the title begins, the same for all chapters.
@property (nonatomic) CGFloat titleLeft;
@end

@implementation LWEpisodeChapterRow

+ (LWShelfLettering *)timeOf:(LWEpisodeChapter *)chapter {
    return [[LWShelfLettering alloc] initWithText:[LWShelfPlayerWords textOfTime:chapter.start]
                                             font:[NSFont monospacedDigitSystemFontOfSize:15 weight:NSFontWeightRegular] limit:kLongestTime];
}

- (NSString *)accessibilityLabel { return [NSString stringWithFormat:@"%@, %@", self.chapter.title, [LWShelfPlayerWords textOfTime:self.chapter.start]]; }

- (void)setFrameSize:(NSSize)size {
    [super setFrameSize:size];
    self.layer.cornerRadius = kRowRadius;
}

- (void)drawRect:(NSRect)dirtyRect {
    [[NSColor.shelfTextColor colorWithAlphaComponent:self.isPressed ? 0.1 : self.isLit ? 0.05 : 0] setFill];
    [[NSBezierPath bezierPathWithRoundedRect:self.bounds xRadius:kRowRadius yRadius:kRowRadius] fill];
    let middle = NSMidY(self.bounds);
    [[LWEpisodeChapterRow timeOf:self.chapter] drawAtLeft:kRowPadding middle:middle color:NSColor.shelfSecondaryTextColor];
    let title = [[LWShelfLettering alloc] initWithText:self.chapter.title font:[NSFont systemFontOfSize:16] limit:NSWidth(self.bounds) - self.titleLeft - kRowPadding];
    [title drawAtLeft:self.titleLeft middle:middle color:NSColor.shelfTextColor];
}

@end

@implementation LWEpisodeSheet {
    LWShelfScrollView *_scroll;
    NSTextField *_facts, *_title, *_chaptersTitle;
    LWShelfHeading *_heading;
    LWPillButton *_listenButton;
    LWEpisodeText *_text;
    NSArray<LWEpisodeChapterRow *> *_rows;
}

- (instancetype)initWithFrame:(NSRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;

    self.wantsLayer = YES;
    _rows = @[];
    _playable = YES;
    _facts = [NSTextField shelfLabelWithSize:15 weight:NSFontWeightRegular color:NSColor.shelfSecondaryTextColor];
    _title = [NSTextField shelfTextWithSize:kTitleSize color:NSColor.shelfTextColor];
    _title.accessibilityElement = NO;
    _chaptersTitle = [NSTextField shelfLabelWithSize:17 weight:LWShelfStrongWeight color:NSColor.shelfTextColor];
    _chaptersTitle.stringValue = NSLocalizedString(@"Chapters", @"Above the chapters of an episode");
    _listenButton = [[LWPillButton alloc] initWithTitle:self.titleOfListen height:LWPillHeightLarge];
    @weakify(self);
    _listenButton.action = ^{ @strongify(self); if (self.listen && self.episode) self.listen(self.episode); };
    _text = [LWEpisodeText new];
    _text.openLink = ^(NSURL *address) {
        @strongify(self);
        if (self.openLink) self.openLink(address);
        else [NSWorkspace.sharedWorkspace openURL:address];
    };
    _text.didGrow = ^{ @strongify(self); [self place]; };
    _scroll = [LWShelfScrollView new];
    for (NSView *view in @[_facts, _title, _listenButton, _text, _chaptersTitle]) [_scroll.documentView addSubview:view];
    [self addSubview:_scroll];
    let shadow = [NSShadow new];
    shadow.shadowColor = [NSColor colorWithWhite:0 alpha:0.4];
    shadow.shadowOffset = NSMakeSize(4, -3);
    shadow.shadowBlurRadius = 8;
    self.shadow = shadow;
    [self takeHeading:@""];
    [self colorGround];
    return self;
}

- (BOOL)isFlipped { return YES; }
/// A press beside everything belongs to the sheet and not to the shelf behind it.
- (void)mouseDown:(NSEvent *)event {}

- (void)viewDidChangeEffectiveAppearance {
    [super viewDidChangeEffectiveAppearance];
    [self colorGround];
}

- (void)colorGround {
    [self.effectiveAppearance performAsCurrentDrawingAppearance:^{ self.layer.backgroundColor = NSColor.shelfSheetColor.CGColor; }];
}

- (void)setGround:(NSColor *)ground ink:(NSColor *)ink {
    _listenButton.fillColor = ground;
    _listenButton.letteringColor = ink;
}

// MARK: - What is shown

- (NSString *)titleOfListen {
    return self.isPlaying ? NSLocalizedString(@"Pause", @"Button on a front") : NSLocalizedString(@"Listen", @"Button of an episode");
}

- (void)setPlaying:(BOOL)playing {
    if (playing == _playing) return;
    _playing = playing;
    _listenButton.title = self.titleOfListen;
    [self place];
}

- (void)setPlayable:(BOOL)playable {
    _playable = playable;
    _listenButton.enabled = playable;
    for (LWEpisodeChapterRow *row in _rows) row.enabled = playable;
}

- (void)takeHeading:(NSString *)name {
    let hadFocus = self.window && self.window.firstResponder == _heading;
    [_heading removeFromSuperview];
    _heading = [[LWShelfHeading alloc] initWithText:name];
    [_scroll.documentView addSubview:_heading positioned:NSWindowBelow relativeTo:nil];
    _scroll.accessibilityLabel = name;
    if (hadFocus) [self.window makeFirstResponder:_heading];
}

- (void)showName:(NSString *)name text:(NSString *)text links:(NSArray<LWEpisodeLink *> *)links {
    _title.attributedStringValue = [[NSAttributedString alloc] initWithString:name attributes:@{
        NSFontAttributeName: [NSFont systemFontOfSize:kTitleSize weight:0.45], NSKernAttributeName: @(-0.8), NSForegroundColorAttributeName: NSColor.shelfTextColor
    }];
    [self takeHeading:name];
    [_text showText:text links:links];
    [self showChapters:@[]];
    [_scroll.contentView scrollToPoint:NSZeroPoint];
    [_scroll reflectScrolledClipView:_scroll.contentView];
}

- (void)showEpisode:(LWEpisode *)episode {
    _episode = episode;
    _facts.stringValue = [LWEpisodeWords factsOfEpisode:episode];
    [self showName:episode.title text:episode.text ?: @"" links:episode.links ?: @[]];
}

- (void)noteListeningTo:(LWEpisode *)episode {
    if (!self.episode || self.episode.number != episode.number) return;
    [self.episode takeListeningOf:episode];
    let facts = [LWEpisodeWords factsOfEpisode:self.episode];
    if ([facts isEqualToString:_facts.stringValue]) return;
    _facts.stringValue = facts;
    [self place];
}

- (void)showText:(NSString *)text name:(NSString *)name {
    _episode = nil;
    _facts.stringValue = @"";
    [self showName:name text:text links:@[]];
}

- (void)showChapters:(NSArray<LWEpisodeChapter *> *)chapters {
    for (LWEpisodeChapterRow *row in _rows) [row removeFromSuperview];
    let rows = [NSMutableArray<LWEpisodeChapterRow *> new];
    var widest = 0.0;
    for (LWEpisodeChapter *chapter in self.episode ? chapters : @[]) {
        let row = [[LWEpisodeChapterRow alloc] initWithFrame:NSZeroRect];
        row.chapter = chapter;
        row.enabled = self.isPlayable;
        @weakify(self);
        row.action = ^{ @strongify(self); if (self.playFrom && self.episode) self.playFrom(self.episode, chapter.start); };
        widest = MAX(widest, [LWEpisodeChapterRow timeOf:chapter].width);
        [_scroll.documentView addSubview:row];
        [rows addObject:row];
    }
    for (LWEpisodeChapterRow *row in rows) row.titleLeft = kRowPadding + ceil(widest) + kTimeGap;
    _rows = rows;
    [self place];
}

// MARK: - Places

- (void)setFrameSize:(NSSize)size {
    let isNew = !NSEqualSizes(size, self.frame.size);
    [super setFrameSize:size];
    _scroll.frame = self.bounds;
    if (!isNew) return;
    [self place];
    let path = CGPathCreateWithRect(self.bounds, NULL);
    self.layer.shadowPath = path;
    CGPathRelease(path);
}

- (void)place {
    let width = NSWidth(self.bounds) - 2 * kMargin;
    if (width <= 0) return;

    var top = kMargin;
    _facts.hidden = !_facts.stringValue.length;
    if (!_facts.isHidden) top = [_facts placeAtLeft:kMargin top:top - 3 width:width] + kTitleGap;
    top = [_title placeAtLeft:kMargin top:top width:width];
    _heading.frame = NSMakeRect(kMargin, kMargin, width, top - kMargin);
    _listenButton.hidden = !self.episode;
    if (self.episode) {
        let size = _listenButton.intrinsicContentSize;
        _listenButton.frame = NSMakeRect(kMargin, top + kButtonGap, MIN(width, size.width), size.height);
        top = NSMaxY(_listenButton.frame);
    }
    let height = [_text heightForWidth:width];
    _text.frame = NSMakeRect(kMargin, top + kTextGap, width, height);
    if (height > 0) top = NSMaxY(_text.frame);
    // The end of a long text follows a moment later. What stands below it waits, so that nothing moves.
    let hasChapters = _rows.count && _text.isWhole;
    _chaptersTitle.hidden = !hasChapters;
    for (LWEpisodeChapterRow *row in _rows) row.hidden = !hasChapters;
    if (hasChapters) {
        top = [_chaptersTitle placeAtLeft:kMargin top:top + kChaptersGap width:width] + 6;
        for (LWEpisodeChapterRow *row in _rows) {
            row.frame = NSMakeRect(kMargin - kRowPadding, top, width + 2 * kRowPadding, kRowHeight);
            row.needsDisplay = YES;
            top += kRowHeight;
        }
    }
    _scroll.contentHeight = top + kMargin;
}

@end
