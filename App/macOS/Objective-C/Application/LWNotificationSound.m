//
//  Created by Frank Gregor on 18/09/2026.
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWNotificationSound.h"
#import "NSUserDefaults+Podlive.h"

// Where the sounds sit in the bundle. They are a folder reference in the project, so they keep their
// folder rather than lying loose amongst the other resources.
static NSString *const kSoundsDirectory = @"Notification Sounds";

static NSString *const kSoundFileExtension = @"caf";

// What plays until somebody chooses otherwise. It sits in the middle of the list, so it is neither the
// deepest nor the sharpest of them, and it carries over a room without cutting through it.
static NSString *const kDefaultSoundFileName = @"notification-sound-02";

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

    // Names of their own rather than words to be translated, as the system sounds have, and the order
    // is the one the ear hears rather than the one the alphabet gives: darkest first, brightest last.
    // Somebody looking for a sound is looking for a kind of sound, and a list of invented names sorted
    // by their first letter helps with that not at all.
    //
    // The order comes from the zero crossings of each file, which is a rough measure of where its
    // energy sits, and the figures are in the issue. Titan is the deepest and longest, Sirius the
    // brightest and shortest, and Lyra, which is the one in force until somebody chooses, sits between
    // them.
    dispatch_once(&onceToken, ^{
        sounds = @[
            [[LWNotificationSound alloc] initWithName:@"Titan" fileName:@"notification-sound-12" directory:kSoundsDirectory],
            [[LWNotificationSound alloc] initWithName:@"Luna" fileName:@"notification-sound-05" directory:kSoundsDirectory],
            [[LWNotificationSound alloc] initWithName:@"Atlas" fileName:@"notification-sound-09" directory:kSoundsDirectory],
            [[LWNotificationSound alloc] initWithName:@"Mira" fileName:@"notification-sound-03" directory:kSoundsDirectory],
            [[LWNotificationSound alloc] initWithName:@"Hydra" fileName:@"notification-sound-16" directory:kSoundsDirectory],
            [[LWNotificationSound alloc] initWithName:@"Orion" fileName:@"notification-sound-06" directory:kSoundsDirectory],
            [[LWNotificationSound alloc] initWithName:@"Juno" fileName:@"notification-sound-01" directory:kSoundsDirectory],
            [[LWNotificationSound alloc] initWithName:@"Vela" fileName:@"notification-sound-07" directory:kSoundsDirectory],
            [[LWNotificationSound alloc] initWithName:@"Lyra" fileName:@"notification-sound-02" directory:kSoundsDirectory],
            [[LWNotificationSound alloc] initWithName:@"Rhea" fileName:@"notification-sound-15" directory:kSoundsDirectory],
            [[LWNotificationSound alloc] initWithName:@"Carina" fileName:@"notification-sound-14" directory:kSoundsDirectory],
            [[LWNotificationSound alloc] initWithName:@"Nova" fileName:@"notification-sound-10" directory:kSoundsDirectory],
            [[LWNotificationSound alloc] initWithName:@"Thea" fileName:@"notification-sound-04" directory:kSoundsDirectory],
            [[LWNotificationSound alloc] initWithName:@"Aurora" fileName:@"quite-impressed" directory:nil],
            [[LWNotificationSound alloc] initWithName:@"Iris" fileName:@"notification-sound-08" directory:kSoundsDirectory],
            [[LWNotificationSound alloc] initWithName:@"Vega" fileName:@"notification-sound-11" directory:kSoundsDirectory],
            [[LWNotificationSound alloc] initWithName:@"Sirius" fileName:@"notification-sound-13" directory:kSoundsDirectory],
        ];
    });

    return sounds;
}

// What a fresh installation hears. Named rather than taken by position, because the list is ordered by
// how the sounds sound and the first of them is whichever is darkest.
+ (LWNotificationSound *)defaultSound {
    return [LWNotificationSound soundWithFileName:kDefaultSoundFileName] ?: LWNotificationSound.availableSounds.firstObject;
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
        return [NSBundle.mainBundle pathForResource:self.fileName ofType:kSoundFileExtension inDirectory:self.directory];
    }

    return [NSBundle.mainBundle pathForResource:self.fileName ofType:kSoundFileExtension];
}

@end
