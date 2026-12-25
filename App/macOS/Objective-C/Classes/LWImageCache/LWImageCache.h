//
//  Created by Frank Gregor on 24/02/2017.
//  Copyright © 2017 LAYERED. All rights reserved.
//


@class LWChannel, LWWebLoader;

typedef void (^LWImageAsyncPrefetchHandler)(__weak NSImage *_Nullable cachedImage);
typedef void (^LWImageAsyncLoadCompletion)(NSImage *_Nullable fetchedImage, BOOL isCached);


// MARK: - NSImage+AsyncLoading
@interface NSImage (AsyncLoading)
+ (void)loadFromURL:(NSURL *_Nonnull)imageURL placeholderImage:(NSImage *_Nonnull)placeholderImage prefetchHandler:(nonnull LWImageAsyncPrefetchHandler)prefetchHandler fetchCompletion:(nonnull LWImageAsyncLoadCompletion)fetchCompletion;
@end

// MARK: - NSImage+ChannelCover

/**
 A podcast's cover, from wherever it is kept best.

 The cover the podcast names in its own feed comes first, and StudioLink's cover stands in where the feed
 names none, does not answer, or names a picture that will not load. The first time a podcast is ever drawn
 its feed is looked up, and its cover shows the placeholder for two seconds at the most. After that the
 answer is kept on disk and the feed is asked again in the background. A cover with transparent areas gets
 white or black behind it, whichever its motif stands out against.

 A cover is decoded at the size it is drawn at and kept in memory per size, so the grid holds its covers
 at grid size and only a podcast somebody opens holds a larger one.
 */
@interface NSImage (ChannelCover)

/**
 Loads a podcast's cover, showing the placeholder until it arrives.

 @param channel          The podcast.
 @param pointEdge        The edge the cover is drawn at, in points.
 @param placeholderImage Handed to `prefetchHandler` where the cover is not in memory yet.
 @param prefetchHandler  Called first, on the main queue, with the cover from memory or the placeholder.
 @param fetchCompletion  Called on the main queue once a cover has been fetched. Not called where the
                         cover came from memory, nor where none of its sources answered with an image.
 */
+ (void)loadCoverOfChannel:(LWChannel *_Nonnull)channel drawnAt:(CGFloat)pointEdge placeholderImage:(NSImage *_Nonnull)placeholderImage prefetchHandler:(nonnull LWImageAsyncPrefetchHandler)prefetchHandler fetchCompletion:(nonnull LWImageAsyncLoadCompletion)fetchCompletion;

/**
 Names the cover a podcast has right now. A new cover arrives under a new address and has a new key.

 @param channel   The podcast.
 @param pointEdge The edge the cover is drawn at, in points.
 @return The key its cover is kept under in memory.
 */
+ (NSString *_Nonnull)keyOfCoverOfChannel:(LWChannel *_Nonnull)channel drawnAt:(CGFloat)pointEdge;

@end

// MARK: - LWImageCache

/**
 What the shelf, the player and the menu bar panel draw their covers from.

 Two tiers, and only one of them is ours. The bytes are kept by the system's own HTTP cache, which knows
 what the server said about them and asks again only when it has to. What this class holds is the
 expensive half: images already decoded, and decoded no larger than they are ever drawn.
 */
@interface LWImageCache : NSObject

+ (nonnull instancetype)sharedInstance;

/**
 A cover already decoded, or nothing.

 Asked before anything is fetched, so a cover scrolling back into view is drawn from what is already
 there rather than fetched again.

 @param imageKey The image's URL as a string.
 @return The image, or nil where it is not in memory.
 */
- (NSImage *_Nullable)cachedImageInMemoryForKey:(NSString *_Nonnull)imageKey;

// MARK: - Covers named by a feed

/**
 Loads the cover of a podcast that is known by its feed only.

 The address was written by a stranger, so it is held to the same rules as the feed itself.

 @param address    The address the feed names.
 @param pointEdge  The edge the cover is drawn at, in points.
 @param completion Called on the main queue, never before this returns, with nil where there is no usable picture.
 */
- (void)loadFeedCover:(NSURL *_Nonnull)address drawnAt:(CGFloat)pointEdge completion:(void (^_Nonnull)(NSImage *_Nullable cover))completion;

/**
 Names the cover of a feed in memory.

 @param address   The address the feed names.
 @param pointEdge The edge the cover is drawn at, in points.
 @return The key for `cachedImageInMemoryForKey:`.
 */
- (NSString *_Nonnull)keyOfFeedCover:(NSURL *_Nonnull)address drawnAt:(CGFloat)pointEdge;

/// What loads the covers of feeds. Without one the app's own is made. Tests hand in another.
@property (nonatomic, strong, null_resettable) LWWebLoader *feedCoverLoader;

@end
