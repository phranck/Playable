//
//  Created by Frank Gregor on 18/09/2026.
//  Copyright © 2026 LAYERED. All rights reserved.
//

NS_ASSUME_NONNULL_BEGIN

/**
 One of the sounds Playable plays when a podcast goes live, and the means of choosing between them.

 The choice is built and kept, but it is not offered: the row that shows it in the Audio settings is
 commented out, because macOS cannot carry it through. The system has a single alert sound for every
 notification on the machine and ignores the sound a push names, which was measured in each place
 `UNNotificationSound` documents and in each supported format, and a notification service extension,
 the one mechanism that could replace the sound before delivery, is killed by the system before it is
 ever asked. Issue #16 holds the measurements.

 What remains true is the part the system leaves alone: whilst Playable is running it can play a sound
 itself, and that is what this class does. On iOS the whole feature works as documented, which is why
 the sounds and their names are kept rather than thrown away.
 */
@interface LWNotificationSound : NSObject

/// The sounds are the ones the app ships with, so they are taken from `availableSounds` rather than made.
- (instancetype)init NS_UNAVAILABLE;

/// Every sound that can be chosen, ordered by how bright it is: darkest first, brightest last.
@property (class, nonatomic, readonly) NSArray<LWNotificationSound *> *availableSounds;

/// What plays whilst nobody has chosen anything, in either scope.
@property (class, nonatomic, readonly) LWNotificationSound *defaultSound;

/**
 The sound chosen for one kind of podcast.

 The two scopes are stored apart, so a podcast somebody follows and a podcast they do not can sound
 different from each other.

 @param scope Which of the two the sound is for.
 @return What was chosen, or `defaultSound` where nothing has been.
 */
+ (LWNotificationSound *)selectedSoundForScope:(LWLiveAnnouncementScope)scope;

/// Stores the choice for that scope.
+ (void)setSelectedSound:(LWNotificationSound *)sound forScope:(LWLiveAnnouncementScope)scope;

/// What the settings show. A name of its own rather than a translated word, the way the system sounds
/// are named, so it reads the same in every language.
@property (nonatomic, readonly) NSString *name;

/// The file it plays, without its extension. This is what gets stored, so the list can be reordered
/// without changing anybody's choice.
@property (nonatomic, readonly) NSString *fileName;

/// Plays it once, so somebody choosing can hear what they are choosing.
- (void)play;

@end

NS_ASSUME_NONNULL_END
