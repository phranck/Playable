//
//  Created by Frank Gregor on 01/03/2017.
//  Copyright © 2017 LAYERED. All rights reserved.
//

@import ParseCore;

@class LWChannel, LWUserManager;

@interface PFUser (Playable)

@property (nullable, nonatomic, readonly) NSArray<NSString *> *channelIds;

@property (nonatomic, readonly) BOOL hasSubscribedChannels;

/**
 Tells whether the listener follows a podcast through any of its registrations.
 @param channel Channel from the catalog.
 @returns `YES` when one registration is stored.
 */
- (BOOL)isSubscribedToChannel:(LWChannel *_Nonnull)channel;

/**
 Follows a podcast through its leading registration, or stops following it through all of them.
 @param channel Channel from the catalog. The change is stored even without a connection.
 */
- (void)toggleSubscriptionForChannel:(LWChannel *_Nonnull)channel;

/**
 Follows several podcasts at once and stores them together. Those already followed stay as they are.
 @param channels Channels from the catalog. The change is stored even without a connection.
 */
- (void)followChannels:(NSArray<LWChannel *> *_Nonnull)channels;

/**
 The listener's Gravatar, addressed by the SHA-256 of the lowercased email.
 @param pixels Requested edge of the square image.
 @returns An address that answers 404 without an image, or `nil` without an email address.
 */
- (nullable NSURL *)avatarURLWithPixels:(NSUInteger)pixels;

@end

NS_ASSUME_NONNULL_BEGIN

/// Main queue notification. Read the posting `LWPodcastFavorites` for selection and save status.
FOUNDATION_EXPORT NSNotificationName const LWPodcastFavoritesDidChangeNotification;

/// Shared favorite selection for the catalog, details and player. Use on the main queue.
@interface LWPodcastFavorites : NSObject

/**
 Observes identity changes without reading Parse before the scene configures it.
 @param users Owner of the current listener and first guest save.
 @param defaults Stores pending choices by saved user ID. Pass `nil` for an in-memory preview.
 @returns A shared selection, initially empty until `reload` or a session notification.
 */
- (instancetype)initWithUsers:(LWUserManager *)users defaults:(nullable NSUserDefaults *)defaults;
- (instancetype)init NS_UNAVAILABLE;

/// Latest selection of registrations, including unsaved edits. An empty set means no current favorites.
/// Ask `containsPodcast:` about a podcast, because any of its registrations can be stored.
@property (nonatomic, copy, readonly) NSSet<NSString *> *channelIDs;
/// Failure awaiting retry, including failure to obtain a guest ID. Otherwise `nil`.
@property (nonatomic, readonly, nullable) NSError *saveError;
/// True while at least one selection still needs confirmation. Initially false.
@property (nonatomic, readonly) BOOL hasPendingChanges;
/// Called after `toggleChannel:` adds a podcast. Removing, loading and saving never call it. `nil` by default.
@property (nonatomic, copy, nullable) dispatch_block_t didAddFavorite;

/**
 Tells whether the listener follows a podcast through any of its registrations, including unsaved edits.
 @param podcast Channel from the catalog, or `nil`.
 @returns `YES` when one registration is selected.
 */
- (BOOL)containsPodcast:(nullable LWChannel *)podcast;

/// Reads the current listener, overlays local edits and resumes interrupted work after launch.
- (void)reload;
/**
 Reverses the latest choice immediately and sends changes in order as soon as the listener has an ID.
 Following stores the leading registration. Unfollowing removes every stored registration of the podcast.
 @param channel Podcast from any catalog surface. Missing identifiers and absent listeners are ignored.
 */
- (void)toggleChannel:(LWChannel *)channel;
/// Retries the failed write or the guest's first save. Tapping again during a request has no effect.
- (void)retry;

@end
NS_ASSUME_NONNULL_END
