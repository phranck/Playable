//
//  Created by Frank Gregor on 18/09/2026.
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWNotificationSound.h"
#import "NSUserDefaults+Playable.h"
#import "../../../Shared/Playback/LWNotificationSoundCatalog.h"

// Held for as long as it plays. An NSSound that nobody holds is deallocated as soon as the method that
// made it returns, and it stops in the middle.
static NSSound *playingSound = nil;

@interface LWNotificationSound ()
@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy) NSString *fileName;

/// Which folder of the bundle it comes from, or nil for one lying directly in the resources.
@property (nonatomic, copy, nullable) NSString *directory;

+ (nullable LWNotificationSound *)soundWithFileName:(nullable NSString *)fileName;
@end

@implementation LWNotificationSound

- (instancetype)initWithName:(NSString *)name fileName:(NSString *)fileName directory:(nullable NSString *)directory {
    self = [super init];
    if (!self) return nil;

    _name = [name copy];
    _fileName = [fileName copy];
    _directory = [directory copy];

    return self;
}

// MARK: - The sounds

+ (NSArray<LWNotificationSound *> *)availableSounds {
    static NSArray<LWNotificationSound *> *sounds = nil;
    static dispatch_once_t onceToken;

    dispatch_once(&onceToken, ^{
        sounds = LWNotificationSoundCatalog(^id(NSString *name, NSString *fileName, NSString * _Nullable directory) {
            return [[LWNotificationSound alloc] initWithName:name fileName:fileName directory:directory];
        });
    });

    return sounds;
}

// What a fresh installation hears. Named rather than taken by position, because the list is ordered by
// how the sounds sound and the first of them is whichever is darkest.
+ (LWNotificationSound *)defaultSound {
    return [LWNotificationSound soundWithFileName:LWDefaultNotificationSoundFileName] ?: LWNotificationSound.availableSounds.firstObject;
}

+ (LWNotificationSound *)selectedSoundForScope:(LWLiveAnnouncementScope)scope {
    let defaults = NSUserDefaults.standardUserDefaults;
    let storedFileName = (scope == LWLiveAnnouncementScopeFollowed
                          ? defaults.followedNotificationSoundFileName
                          : defaults.otherNotificationSoundFileName);

    return [LWNotificationSound soundWithFileName:storedFileName] ?: LWNotificationSound.defaultSound;
}

+ (void)setSelectedSound:(LWNotificationSound *)sound forScope:(LWLiveAnnouncementScope)scope {
    let defaults = NSUserDefaults.standardUserDefaults;

    if (scope == LWLiveAnnouncementScopeFollowed) {
        defaults.followedNotificationSoundFileName = sound.fileName;
        return;
    }

    defaults.otherNotificationSoundFileName = sound.fileName;
}

+ (nullable LWNotificationSound *)soundWithFileName:(nullable NSString *)fileName {
    if (!fileName) return nil;

    for (LWNotificationSound *sound in LWNotificationSound.availableSounds) {
        if ([sound.fileName isEqualToString:fileName]) {
            return sound;
        }
    }

    return nil;
}

// MARK: - Playing

- (void)play {
    let path = self.path;
    if (!path) {
        LWLogError(@"no file in the bundle for the notification sound '%@'", self.name);
        return;
    }

    // Whatever is still ringing from the last press goes first, so pressing twice does not leave two
    // sounds over one another.
    [playingSound stop];

    playingSound = [[NSSound alloc] initWithContentsOfFile:path byReference:NO];
    [playingSound play];
}

// MARK: - Private

- (nullable NSString *)path {
    if (self.directory) {
        return [NSBundle.mainBundle pathForResource:self.fileName ofType:LWNotificationSoundFileExtension inDirectory:self.directory];
    }

    return [NSBundle.mainBundle pathForResource:self.fileName ofType:LWNotificationSoundFileExtension];
}

@end
