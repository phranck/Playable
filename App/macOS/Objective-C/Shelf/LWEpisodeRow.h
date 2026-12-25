//
//  LWEpisodeRow.h
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWEpisode.h"
#import "LWShelfControl.h"

NS_ASSUME_NONNULL_BEGIN

/// The height of a row, and how far its ground reaches beyond its letters on both sides, in points.
FOUNDATION_EXPORT const CGFloat LWEpisodeRowHeight, LWEpisodeRowPadding;

/// One episode in a list. A click is its `action`, the return key its `returnAction`.
@interface LWEpisodeRow : LWShelfControl

/// What the row shows, or `nil` for an empty one. Setting the same episode again shows its new values.
@property (nonatomic, strong, nullable) LWEpisode *episode;

/// What stands below the title, or `nil` for what the episode is about and its date.
@property (nonatomic, copy, nullable) NSString *line;

/// Whether the episode is the one on the second sheet. The row then has the color of the podcast.
@property (nonatomic, getter=isChosen) BOOL chosen;

/// Whether the episode plays right now, which VoiceOver tells.
@property (nonatomic, getter=isPlaying) BOOL playing;

/// Whether it cannot be played at the moment. It is pale then, but can still be read.
@property (nonatomic, getter=isPale) BOOL pale;

/**
 Colors the row for its podcast.

 @param ground The color of the podcast.
 @param ink    The lettering on it.
 */
- (void)setGround:(NSColor *)ground ink:(NSColor *)ink;

@end

NS_ASSUME_NONNULL_END
