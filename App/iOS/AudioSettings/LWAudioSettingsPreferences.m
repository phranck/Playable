#import "LWAudioSettingsPreferences.h"
#import "../../Shared/Playback/LWNotificationSoundCatalog.h"

NSNotificationName const LWAudioAnnouncementModeDidChangeNotification = @"LWAudioAnnouncementModeDidChangeNotification";

/// The Mac keeps followed tones under the original single sound key.
static NSString *const LWFollowedSoundKey = @"NotificationSound";
/// Other podcasts have their own tone even when announcements are off.
static NSString *const LWOtherSoundKey = @"OtherNotificationSound";
/// Followed podcasts default to a notification with sound.
static NSString *const LWFollowedModeKey = @"FollowedLiveAnnouncement";
/// Other podcasts default to a silent notification.
static NSString *const LWOtherModeKey = @"OtherLiveAnnouncement";

@implementation LWAudioSettingsSound

/**
 Derives the preference value from the actual bundle path.
 @param name Language-independent display name.
 @param path Relative resource path, including the extension.
 @returns A tone that requires no file access to display.
 */
- (instancetype)initWithName:(NSString *)name path:(NSString *)path {
    self = [super init];
    if (!self) return nil;
    _name = name.copy;
    _resourcePath = path.copy;
    _fileName = path.lastPathComponent.stringByDeletingPathExtension;
    return self;
}

/// Build the shared choices once so both pages retain the same sound identities.
+ (NSArray<LWAudioSettingsSound *> *)sounds {
    /// A single immutable list gives each choice a stable identity across pages.
    static NSArray<LWAudioSettingsSound *> *sounds = nil;
    /// The catalog is shared across installations, but no selection is cached.
    static dispatch_once_t once = 0;
    dispatch_once(&once, ^{
        sounds = LWNotificationSoundCatalog(^id(NSString *name, NSString *fileName, NSString * _Nullable directory) {
            /// A root resource has no directory component in its relative path.
            NSString *file = [fileName stringByAppendingPathExtension:LWNotificationSoundFileExtension];
            return [[self alloc] initWithName:name path:directory ? [directory stringByAppendingPathComponent:file] : file];
        });
    });
    return sounds;
}
@end

/// The player owns the actual levels. This object only switches their storage policy.
@interface LWAudioSettingsPreferences ()
/// Injected domain shared with the local player.
@property (nonatomic, strong) NSUserDefaults *defaults;
/// Optional output dedicated to this presentation.
@property (nonatomic, strong, nullable) id<LWAudioSettingsPreview> preview;
@end

@implementation LWAudioSettingsPreferences

- (instancetype)initWithDefaults:(NSUserDefaults *)defaults preview:(id<LWAudioSettingsPreview>)preview {
    self = [super init];
    if (!self) return nil;
    _defaults = defaults;
    _preview = preview;
    return self;
}

- (LWPlayerVolumeLevelPersistenceBehaviour)volumeMode {
    return self.defaults.volumeLevelPersistenceBehaviour == LWPlayerVolumeLevelPersistenceBehaviourGlobal
        ? LWPlayerVolumeLevelPersistenceBehaviourGlobal : LWPlayerVolumeLevelPersistenceBehaviourPerChannel;
}

- (void)setVolumeMode:(LWPlayerVolumeLevelPersistenceBehaviour)mode {
    if (mode == LWPlayerVolumeLevelPersistenceBehaviourGlobal || mode == LWPlayerVolumeLevelPersistenceBehaviourPerChannel) {
        self.defaults.volumeLevelPersistenceBehaviour = mode;
    }
}

- (NSArray<NSNumber *> *)modesForScope:(LWAudioScope)scope {
    return scope == LWAudioScopeFollowed ? @[@(LWAudioAnnouncementSilent), @(LWAudioAnnouncementWithSound)]
        : @[@(LWAudioAnnouncementNone), @(LWAudioAnnouncementSilent), @(LWAudioAnnouncementWithSound)];
}

- (LWAudioAnnouncement)modeForScope:(LWAudioScope)scope {
    /// A previously suppressed followed announcement still delivers a silent banner.
    BOOL followed = scope == LWAudioScopeFollowed;
    /// Distinguish an absent preference from the explicit zero value.
    id stored = [self.defaults objectForKey:followed ? LWFollowedModeKey : LWOtherModeKey];
    if (followed && [stored isEqual:@(LWAudioAnnouncementNone)]) return LWAudioAnnouncementSilent;
    if ([stored isKindOfClass:NSNumber.class] && [[self modesForScope:scope] containsObject:stored]) return [stored integerValue];
    return followed ? LWAudioAnnouncementWithSound : LWAudioAnnouncementSilent;
}

- (void)setMode:(LWAudioAnnouncement)mode forScope:(LWAudioScope)scope {
    if (![[self modesForScope:scope] containsObject:@(mode)]) return;
    [self.defaults setInteger:mode forKey:scope == LWAudioScopeFollowed ? LWFollowedModeKey : LWOtherModeKey];
    [NSNotificationCenter.defaultCenter postNotificationName:LWAudioAnnouncementModeDidChangeNotification object:self.defaults];
}

- (LWAudioSettingsSound *)soundForScope:(LWAudioScope)scope {
    /// A stale file name must not become a resource path.
    NSString *stored = [self.defaults stringForKey:scope == LWAudioScopeFollowed ? LWFollowedSoundKey : LWOtherSoundKey];
    /// A catalog with no Lyra still has a valid first entry.
    LWAudioSettingsSound *fallback = LWAudioSettingsSound.sounds.firstObject;
    for (LWAudioSettingsSound *sound in LWAudioSettingsSound.sounds) {
        if ([sound.fileName isEqualToString:stored]) return sound;
        if ([sound.fileName isEqualToString:LWDefaultNotificationSoundFileName]) fallback = sound;
    }
    return fallback;
}

- (void)setSound:(LWAudioSettingsSound *)sound forScope:(LWAudioScope)scope {
    if ([self modeForScope:scope] != LWAudioAnnouncementWithSound || ![LWAudioSettingsSound.sounds containsObject:sound]) return;
    [self.defaults setObject:sound.fileName forKey:scope == LWAudioScopeFollowed ? LWFollowedSoundKey : LWOtherSoundKey];
}

- (BOOL)canPreview { return self.preview != nil; }

- (BOOL)previewSound:(LWAudioSettingsSound *)sound {
    if (![LWAudioSettingsSound.sounds containsObject:sound] || ![self.preview hasResourceForSound:sound]) return NO;
    [self stopPreview];
    /// The output must not retain the settings or restart audio on another destination.
    __weak LWAudioSettingsPreferences *owner = self;
    self.preview.outputDidChange = ^{ [owner stopPreview]; };
    if ([self.preview startPreviewForSound:sound]) return YES;
    [self stopPreview];
    return NO;
}

- (void)stopPreview {
    if (!self.preview.outputDidChange) return;
    self.preview.outputDidChange = nil;
    [self.preview stopPreview];
}
@end
