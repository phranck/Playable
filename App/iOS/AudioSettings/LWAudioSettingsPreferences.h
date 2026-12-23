#import <Foundation/Foundation.h>
#import "NSUserDefaults+Playback.h"

NS_ASSUME_NONNULL_BEGIN

/// The two notification audiences have separate modes and sound files.
typedef NS_ENUM(NSInteger, LWAudioScope) {
    /// A followed podcast always sends at least a banner.
    LWAudioScopeFollowed,
    /// Other podcasts also allow turning the banner off.
    LWAudioScopeOther
};

/// These persisted values match `LWLiveAnnouncement` in the Mac target.
typedef NS_ENUM(NSInteger, LWAudioAnnouncement) {
    /// Suppress announcements for other podcasts only.
    LWAudioAnnouncementNone,
    /// Show a banner without sound. This is the default for other podcasts.
    LWAudioAnnouncementSilent,
    /// Include the chosen tone. This is the default for followed podcasts.
    LWAudioAnnouncementWithSound
};

/// A saved mode changed. The notification object is the injected defaults store.
FOUNDATION_EXPORT NSNotificationName const LWAudioAnnouncementModeDidChangeNotification;

/// Immutable bundle identity. Both scopes use the same catalog and default to Lyra.
@interface LWAudioSettingsSound : NSObject
/// Proper name in every language.
@property (nonatomic, copy, readonly) NSString *name;
/// Stable preference value without directory or extension.
@property (nonatomic, copy, readonly) NSString *fileName;
/// Relative path including the directory when present and the `.caf` extension.
@property (nonatomic, copy, readonly) NSString *resourcePath;
/// Darkest first, as in the Mac audio preferences.
@property (class, nonatomic, readonly) NSArray<LWAudioSettingsSound *> *sounds;
/// Only catalog entries are selectable.
- (instancetype)init NS_UNAVAILABLE;
@end

/// A dedicated main-thread preview output. No operation changes the podcast or its route.
@protocol LWAudioSettingsPreview <NSObject>
/// Invoke on the main thread when output changes. Cleared when the preview stops.
@property (nonatomic, copy, nullable) dispatch_block_t outputDidChange;
/**
 Checks availability before replacing an existing preview.
 @param sound Catalog entry to resolve without starting playback.
 @returns `NO` if the resource is missing.
 */
- (BOOL)hasResourceForSound:(LWAudioSettingsSound *)sound;
/**
 Starts one preview after the preceding preview has stopped.
 @param sound Resolved catalog entry. Never changes the selection.
 @returns Whether playback started.
 */
- (BOOL)startPreviewForSound:(LWAudioSettingsSound *)sound;
/// Stops only this preview. Safe after natural completion.
- (void)stopPreview;
@end

/// One injected defaults domain and one preview output shared by the audio pages.
@interface LWAudioSettingsPreferences : NSObject
/**
 Opens preferences without starting playback.
 @param defaults The same domain used for local podcast volume.
 @param preview Dedicated output or `nil` to omit the preview buttons.
 @returns Settings that read the current selections on demand.
 */
- (instancetype)initWithDefaults:(NSUserDefaults *)defaults preview:(nullable id<LWAudioSettingsPreview>)preview;
/// A caller must supply its own defaults domain.
- (instancetype)init NS_UNAVAILABLE;
/// Selects global or per-podcast storage. Defaults to per podcast and preserves all levels.
@property (nonatomic) LWPlayerVolumeLevelPersistenceBehaviour volumeMode;
/**
 Lists the permitted choices in display order.
 @param scope Followed or other podcasts.
 @returns The banner modes, preceded by `LWAudioAnnouncementNone` only for other podcasts.
 */
- (NSArray<NSNumber *> *)modesForScope:(LWAudioScope)scope;
/**
 Reads a saved mode, including the Mac fallback for a suppressed followed banner.
 @param scope Followed or other podcasts.
 @returns A supported mode, defaulting to sound for followed podcasts and silent for others.
 */
- (LWAudioAnnouncement)modeForScope:(LWAudioScope)scope;
/**
 Saves a permitted mode without clearing the tone.
 @param mode One of the values in `modesForScope:`. Unsupported requests are ignored.
 @param scope Audience whose next announcement changes.
 */
- (void)setMode:(LWAudioAnnouncement)mode forScope:(LWAudioScope)scope;
/**
 Resolves the selected file even while the mode is silent.
 @param scope Audience that owns the choice.
 @returns The matching tone or Lyra for an absent or unknown file name.
 */
- (LWAudioSettingsSound *)soundForScope:(LWAudioScope)scope;
/**
 Saves a file name only when the audience allows sound selection.
 @param sound Entry from `LWAudioSettingsSound.sounds`.
 @param scope Audience whose tone changes.
 */
- (void)setSound:(LWAudioSettingsSound *)sound forScope:(LWAudioScope)scope;
/// A preview control requires an injected output. Defaults to `NO` without one.
@property (nonatomic, readonly) BOOL canPreview;
/**
 Previews a tone independently of the notification mode and remembered selection.
 @param sound Entry from the ordered catalog.
 @returns `NO` if unavailable or unable to start. A missing resource leaves the prior preview alone.
 */
- (BOOL)previewSound:(LWAudioSettingsSound *)sound;
/// Ends the current preview on departure or output change without touching preferences.
- (void)stopPreview;
@end

NS_ASSUME_NONNULL_END
