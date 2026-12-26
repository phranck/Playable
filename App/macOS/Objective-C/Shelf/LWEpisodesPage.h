//
//  LWEpisodesPage.h
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWEpisode.h"
#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

/// What the glued-on sheet of a front shows: the filters, the episodes and the years of a podcast.
@interface LWEpisodesPage : NSView

/**
 A page without episodes.

 @param name The name of the podcast, which VoiceOver says for the list.
 @return The page.
 */
- (instancetype)initWithName:(NSString *)name NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithFrame:(NSRect)frame NS_UNAVAILABLE;
- (nullable instancetype)initWithCoder:(NSCoder *)coder NS_UNAVAILABLE;

/// Every episode, the latest first, or `nil` until they are there.
@property (nonatomic, copy, nullable) NSArray<LWEpisode *> *episodes;

/// The episodes that pass the filter. One that stops passing it stays until somebody filters again.
@property (nonatomic, copy, readonly) NSArray<LWEpisode *> *shownEpisodes;

/// The filter: 0 for all, 1 for those nobody has heard, 2 for the started ones.
@property (nonatomic) NSInteger filter;

/// Since when the feed cannot be read, or `nil`.
@property (nonatomic, copy, nullable) NSDate *staleSince;

/// The number of the episode on the second sheet and of the one that plays, or 0.
@property (nonatomic) int64_t chosen, playing;

/// Whether no episode can be played at the moment.
@property (nonatomic, getter=isPale) BOOL pale;

/// Called for a click on an episode and with the arrows. `isStep` tells the arrows, which never close anything.
@property (nonatomic, copy, nullable) void (^choose)(LWEpisode *episode, BOOL isStep);

/// Called for the return key.
@property (nonatomic, copy, nullable) void (^play)(LWEpisode *episode);

/// Colors the page for its podcast.
- (void)setGround:(NSColor *)ground ink:(NSColor *)ink;

/// Takes over how far an episode was heard. Only its row changes.
- (void)noteListeningTo:(LWEpisode *)episode;

/**
 Goes to another episode, or with nothing chosen to the first one in sight.

 @param step `1` for the next one down, `-1` for the one above.
 */
- (void)stepBy:(NSInteger)step;

/// Plays the chosen episode. `NO` without one.
- (BOOL)playChosen;

/// Gives the keyboard focus to the row of an episode, where it is in sight.
- (void)focusEpisode:(int64_t)number;

/// Writes everything anew in the language of the app.
- (void)translate;

@end

NS_ASSUME_NONNULL_END
