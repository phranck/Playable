//
//  LWEpisodeSheet.h
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <AppKit/AppKit.h>

@class LWEpisode, LWEpisodeChapter;

NS_ASSUME_NONNULL_BEGIN

/**
 The second sheet of a podcast: one episode, or the whole description of the podcast.

 It has a ground of its own and rolls where it is not high enough.
 */
@interface LWEpisodeSheet : NSView

/// Where VoiceOver begins.
@property (nonatomic, readonly) NSView *heading;

/// The episode that is shown, or `nil`.
@property (nonatomic, strong, readonly, nullable) LWEpisode *episode;

/// Whether that episode plays right now.
@property (nonatomic, getter=isPlaying) BOOL playing;

/// Whether it can be played at the moment.
@property (nonatomic, getter=isPlayable) BOOL playable;

/// Called for the button that plays the episode or pauses it.
@property (nonatomic, copy, nullable) void (^listen)(LWEpisode *episode);

/// Called for a chapter, with the place where it begins in seconds.
@property (nonatomic, copy, nullable) void (^playFrom)(LWEpisode *episode, NSTimeInterval start);

/// Called for a link. Without it the browser opens it.
@property (nonatomic, copy, nullable) void (^openLink)(NSURL *address);

/// Colors the sheet for its podcast.
- (void)setGround:(NSColor *)ground ink:(NSColor *)ink;

/**
 Shows an episode from its beginning, still without its chapters.

 @param episode The episode with its description.
 */
- (void)showEpisode:(LWEpisode *)episode;

/**
 Shows the chapters below the description.

 @param chapters The chapters in their order.
 */
- (void)showChapters:(NSArray<LWEpisodeChapter *> *)chapters;

/// Takes over how far an episode was heard, if it is the one shown.
/// @param episode The episode with its new position.
- (void)noteListeningTo:(LWEpisode *)episode;

/**
 Shows a text in place of an episode.

 @param text The text.
 @param name What stands above it.
 */
- (void)showText:(NSString *)text name:(NSString *)name;

@end

NS_ASSUME_NONNULL_END
