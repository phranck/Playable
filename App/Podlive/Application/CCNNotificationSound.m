//
//  Created by Frank Gregor on 18/09/2026.
//  Copyright © 2026 cocoa:naut. All rights reserved.
//

#import "CCNNotificationSound.h"
#import "NSUserDefaults+Podlive.h"

// Where the sounds sit in the bundle. They are a folder reference in the project, so they keep their
// folder rather than lying loose amongst the other resources.
static NSString *const kSoundsDirectory = @"Notification Sounds";

static NSString *const kSoundFileExtension = @"caf";

// Held for as long as it plays. An NSSound that nobody holds is deallocated as soon as the method that
// made it returns, and it stops in the middle.
static NSSound *playingSound = nil;

@interface CCNNotificationSound ()
@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy) NSString *fileName;

/// Which folder of the bundle it comes from, or nil for one lying directly in the resources.
@property (nonatomic, copy, nullable) NSString *directory;
@end

@implementation CCNNotificationSound

- (instancetype)initWithName:(NSString *)name fileName:(NSString *)fileName directory:(nullable NSString *)directory {
    self = [super init];
    if (!self) return nil;

    _name = [name copy];
    _fileName = [fileName copy];
    _directory = [directory copy];

    return self;
}

// MARK: - The sounds

+ (NSArray<CCNNotificationSound *> *)availableSounds {
    static NSArray<CCNNotificationSound *> *sounds = nil;
    static dispatch_once_t onceToken;

    // Names of their own rather than words to be translated, as the system sounds have. Each one was
    // picked to suit what it sounds like: Vega is the brightest of them, Titan the deepest and longest,
    // Iris the quickest, and Aurora is the sound Podlive has always used.
    //
    // Aurora leads because it is the one in force until somebody chooses, and the rest follow in
    // alphabetical order, which is the only order a list of twelve invented names can be searched in.
    dispatch_once(&onceToken, ^{
        sounds = @[
            [[CCNNotificationSound alloc] initWithName:@"Aurora" fileName:@"quite-impressed" directory:nil],
            [[CCNNotificationSound alloc] initWithName:@"Atlas" fileName:@"notification-sound-09" directory:kSoundsDirectory],
            [[CCNNotificationSound alloc] initWithName:@"Iris" fileName:@"notification-sound-08" directory:kSoundsDirectory],
            [[CCNNotificationSound alloc] initWithName:@"Juno" fileName:@"notification-sound-01" directory:kSoundsDirectory],
            [[CCNNotificationSound alloc] initWithName:@"Luna" fileName:@"notification-sound-05" directory:kSoundsDirectory],
            [[CCNNotificationSound alloc] initWithName:@"Lyra" fileName:@"notification-sound-02" directory:kSoundsDirectory],
            [[CCNNotificationSound alloc] initWithName:@"Mira" fileName:@"notification-sound-03" directory:kSoundsDirectory],
            [[CCNNotificationSound alloc] initWithName:@"Nova" fileName:@"notification-sound-10" directory:kSoundsDirectory],
            [[CCNNotificationSound alloc] initWithName:@"Orion" fileName:@"notification-sound-06" directory:kSoundsDirectory],
            [[CCNNotificationSound alloc] initWithName:@"Thea" fileName:@"notification-sound-04" directory:kSoundsDirectory],
            [[CCNNotificationSound alloc] initWithName:@"Titan" fileName:@"notification-sound-12" directory:kSoundsDirectory],
            [[CCNNotificationSound alloc] initWithName:@"Vega" fileName:@"notification-sound-11" directory:kSoundsDirectory],
            [[CCNNotificationSound alloc] initWithName:@"Vela" fileName:@"notification-sound-07" directory:kSoundsDirectory],
        ];
    });

    return sounds;
}

+ (CCNNotificationSound *)selectedSound {
    let storedFileName = NSUserDefaults.standardUserDefaults.notificationSoundFileName;

    for (CCNNotificationSound *sound in CCNNotificationSound.availableSounds) {
        if ([sound.fileName isEqualToString:storedFileName]) {
            return sound;
        }
    }

    return CCNNotificationSound.availableSounds.firstObject;
}

+ (void)setSelectedSound:(CCNNotificationSound *)selectedSound {
    NSUserDefaults.standardUserDefaults.notificationSoundFileName = selectedSound.fileName;
}

// MARK: - Playing

- (void)play {
    let path = self.path;
    if (!path) {
        CCNLogError(@"no file in the bundle for the notification sound '%@'", self.name);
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
