//
//  LWEpisodeList.h
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWEpisodeRow.h"
#import "LWShelfGrid.h"

NS_ASSUME_NONNULL_BEGIN

/// Shows any number of episodes one below the other. Its `items` are `LWEpisode`s.
@interface LWEpisodeList : LWShelfGrid

/// An empty list with the name VoiceOver says for it.
- (instancetype)initWithName:(NSString *)name NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithColumns:(NSUInteger)columns cellSize:(NSSize)size gap:(CGFloat)gap insets:(NSEdgeInsets)insets cell:(NSView *(^)(void))make NS_UNAVAILABLE;

/// The number of the episode on the second sheet and of the one that plays, or 0.
@property (nonatomic) int64_t chosen, playing;

/// Whether no episode can be played at the moment.
@property (nonatomic, getter=isPale) BOOL pale;

/// Called for a click on an episode, and for the return key.
@property (nonatomic, copy, nullable) void (^choose)(LWEpisode *episode), (^play)(LWEpisode *episode);

/// Called for the arrows up (`-1`) and down (`1`).
@property (nonatomic, copy, nullable) void (^step)(NSInteger step);

/// Called whenever the list was scrolled.
@property (nonatomic, copy, nullable) dispatch_block_t didScroll;

/// Colors the chosen row for its podcast.
- (void)setGround:(NSColor *)ground ink:(NSColor *)ink;

/**
 Tells where an episode stands.

 @param number The number of the episode.
 @return Its position in `items`, or `NSNotFound`.
 */
- (NSUInteger)indexOfEpisode:(int64_t)number;

/**
 Scrolls just as far as it takes to see an episode, and gives its row the keyboard focus.

 @param index Its position in `items`.
 */
- (void)focusEpisodeAt:(NSUInteger)index;

/**
 Tells which way an arrow key goes in a list.

 @param event The key press.
 @return `1` for down, `-1` for up, `0` for every other key and with ⌘, ⌥, ⌃ or ⇧.
 */
+ (NSInteger)stepOfEvent:(NSEvent *)event;

@end

NS_ASSUME_NONNULL_END
