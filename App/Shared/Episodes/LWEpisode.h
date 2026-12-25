//
//  LWEpisode.h
//  What Playable knows about one episode.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// A link in the description of an episode.
@interface LWEpisodeLink : NSObject
/// The text of the link, or the address where it has none.
@property (nonatomic, copy, readonly) NSString *title;
/// Always `http` or `https`.
@property (nonatomic, copy, readonly) NSURL *address;

/// @param title   The text of the link.
/// @param address Where it leads.
/// @return The link.
- (instancetype)initWithTitle:(NSString *)title address:(NSURL *)address NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;
@end

/// A chapter the feed itself contains.
@interface LWEpisodeChapter : NSObject
/// Where it begins, in seconds.
@property (nonatomic, readonly) NSTimeInterval start;
@property (nonatomic, copy, readonly) NSString *title;
/// What the chapter is about, or `nil`.
@property (nonatomic, copy, readonly, nullable) NSURL *address;

/// @param start   Where it begins, in seconds.
/// @param title   The name of the chapter.
/// @param address What it is about, or `nil`.
/// @return The chapter.
- (instancetype)initWithStart:(NSTimeInterval)start title:(NSString *)title address:(nullable NSURL *)address NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;
@end

/// One episode at one moment. Whoever receives it only reads it.
@interface LWEpisode : NSObject

/// The number of the episode on this device. It stays the same for as long as the episode is stored.
@property (nonatomic) int64_t number;

/// The permanent ID of its podcast.
@property (nonatomic, copy) NSString *podcastID;

/// What the feed calls the episode. Together with `podcastID` it means the same episode on every device.
@property (nonatomic, copy) NSString *guid;

/// Never empty. An episode without a title has the name of its podcast.
@property (nonatomic, copy) NSString *title;

/// The first sentence of its description, or empty.
@property (nonatomic, copy) NSString *summary;

/// When it was published, or `nil` where the feed names no date anybody can believe.
@property (nonatomic, copy, nullable) NSDate *date;

/// Its length in seconds as it was measured while playing, or else as the feed names it. 0 where neither is known.
@property (nonatomic) NSTimeInterval duration;

/// The file to listen to.
@property (nonatomic, copy) NSURL *audio;

/// The size of the file in bytes as the feed names it, or 0.
@property (nonatomic) int64_t audioBytes;

/// Its page, or `nil`.
@property (nonatomic, copy, nullable) NSURL *website;

/// Its own cover, or `nil` where it has that of the podcast.
@property (nonatomic, copy, nullable) NSURL *cover;

/// Whether the feed still names the episode. One that disappeared from it stays here.
@property (nonatomic, getter=isListed) BOOL listed;

/// The names of who takes part. Empty where the feed names nobody.
@property (nonatomic, copy) NSArray<NSString *> *persons;

// MARK: - What was listened to

/// Where to go on listening, in seconds. 0 for an episode that was not started or was heard to its end.
@property (nonatomic) NSTimeInterval position;

/// Whether it was heard to its end once. That stays, also when it is played again.
@property (nonatomic, getter=isHeard) BOOL heard;

/**
 Notes how far the episode was played.

 The first seconds are no beginning. In its last minute, or the last twentieth of a short one, it counts as heard.

 @param position Where it stopped, in seconds. Anything that is no time counts as the start.
 @param length   Its measured length in seconds, or 0 where it is unknown. Without one it never counts as heard, because a feed may be wrong.
 */
- (void)takePosition:(NSTimeInterval)position length:(NSTimeInterval)length;

/// Takes over what was listened to and the length from another object of the same episode.
/// @param other The one that knows better.
- (void)takeListeningOf:(LWEpisode *)other;

// MARK: - Only from `-[LWPodcastLibrary loadEpisode:completion:]`

/// The description as plain text, or `nil` in a list.
@property (nonatomic, copy, nullable) NSString *text;

/// The links of the description, or `nil` in a list.
@property (nonatomic, copy, nullable) NSArray<LWEpisodeLink *> *links;

/// The chapters that stand in the feed itself in their order, or `nil` in a list.
@property (nonatomic, copy, nullable) NSArray<LWEpisodeChapter *> *chapters;

/// A file with chapters, as `podcast:chapters` names it. `nil` in a list and where there is none.
@property (nonatomic, copy, nullable) NSURL *chaptersFile;

/// A finished transcript, as `podcast:transcript` names it. `nil` in a list and where there is none.
@property (nonatomic, copy, nullable) NSURL *transcript;

/// The media type of `transcript` in lowercase, or `nil`.
@property (nonatomic, copy, nullable) NSString *transcriptType;

@end

NS_ASSUME_NONNULL_END
