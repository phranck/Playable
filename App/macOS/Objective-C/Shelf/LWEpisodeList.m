//
//  LWEpisodeList.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWEpisodeList.h"
#import "Macros.h"
#import "NSColor+Shelf.h"

@implementation LWEpisodeList {
    NSString *_name;
    NSColor *_ground, *_ink;
}

- (instancetype)initWithName:(NSString *)name {
    if (!(self = [super initWithColumns:1 cellSize:NSMakeSize(0, LWEpisodeRowHeight) gap:0 insets:NSEdgeInsetsMake(0, 0, LWEpisodeRowPadding, 0)
                                   cell:^{ return [[LWEpisodeRow alloc] initWithFrame:NSZeroRect]; }])) return nil;

    _name = [name copy];
    _ground = NSColor.shelfTextColor;
    _ink = NSColor.shelfPaperColor;
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(seenDidChange) name:NSViewBoundsDidChangeNotification object:self.contentView];
    return self;
}

- (void)seenDidChange { if (self.didScroll) self.didScroll(); }
- (NSString *)accessibilityLabel { return _name; }

- (id<NSCopying>)keyOfItem:(LWEpisode *)episode { return @(episode.number); }

- (void)showItem:(LWEpisode *)episode in:(LWEpisodeRow *)row {
    row.episode = episode;
    row.chosen = episode.number == self.chosen;
    row.playing = episode.number == self.playing;
    row.pale = self.isPale;
    [row setGround:_ground ink:_ink];
    @weakify(self);
    row.action = ^{ @strongify(self); if (self.choose) self.choose(episode); };
    row.returnAction = ^{ @strongify(self); if (self.play) self.play(episode); };
}

- (void)setChosen:(int64_t)chosen {
    if (chosen == _chosen) return;
    _chosen = chosen;
    [self refresh];
}

- (void)setPlaying:(int64_t)playing {
    if (playing == _playing) return;
    _playing = playing;
    [self refresh];
}

- (void)setPale:(BOOL)pale {
    if (pale == _pale) return;
    _pale = pale;
    [self refresh];
}

- (void)setGround:(NSColor *)ground ink:(NSColor *)ink {
    _ground = ground;
    _ink = ink;
    [self refresh];
}

- (NSUInteger)indexOfEpisode:(int64_t)number {
    if (!number) return NSNotFound;
    return [self.items indexOfObjectPassingTest:^BOOL(LWEpisode *episode, NSUInteger index, BOOL *stop) { return episode.number == number; }];
}

- (void)focusEpisodeAt:(NSUInteger)index {
    if (index >= self.items.count) return;

    let place = [self frameOf:index], seen = self.contentView.bounds;
    if (NSMinY(place) < NSMinY(seen)) [self showFrom:NSMinY(place)];
    else if (NSMaxY(place) > NSMaxY(seen)) [self showFrom:NSMaxY(place) - NSHeight(seen)];
    [self.window makeFirstResponder:[self cellAtIndex:index]];
}

+ (NSInteger)stepOfEvent:(NSEvent *)event {
    let others = NSEventModifierFlagCommand | NSEventModifierFlagOption | NSEventModifierFlagControl | NSEventModifierFlagShift;
    let key = event.charactersIgnoringModifiers;
    if (event.modifierFlags & others || key.length != 1) return 0;
    let letter = [key characterAtIndex:0];
    return letter == NSDownArrowFunctionKey ? 1 : letter == NSUpArrowFunctionKey ? -1 : 0;
}

/// The arrows go from one episode to the next instead of scrolling.
- (void)keyDown:(NSEvent *)event {
    let step = [LWEpisodeList stepOfEvent:event];
    if (step && self.step) self.step(step);
    else [super keyDown:event];
}

@end
