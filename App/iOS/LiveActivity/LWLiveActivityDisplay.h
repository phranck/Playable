#import <UIKit/UIKit.h>
#import "LWNowPlayingSession.h"

NS_ASSUME_NONNULL_BEGIN

/// One translated snapshot for the card. Two snapshots with the same values are equal and need no update.
@interface LWLiveActivityContent : NSObject
/// Identifier of the connected registration.
@property (nonatomic, copy) NSString *podcast;
/// Name of the podcast.
@property (nonatomic, copy) NSString *title;
/// Creator, or a notice while connecting and after a lost connection.
@property (nonatomic, copy, nullable) NSString *detail;
/// Broadcast state in capitals.
@property (nonatomic, copy, nullable) NSString *badge;
/// Fill behind the broadcast state.
@property (nonatomic, strong, nullable) UIColor *badgeColor;
/// Formatted number of listeners.
@property (nonatomic, copy) NSString *listeners;
/// The same number with its unit.
@property (nonatomic, copy) NSString *listenersLabel;
/// Main colors of the cover, `nil` without one.
@property (nonatomic, copy, nullable) NSArray<UIColor *> *colors;
/// File name of the cover in the shared folder.
@property (nonatomic, copy, nullable) NSString *cover;
/// Origin of the running clock, `nil` while it stands still.
@property (nonatomic, strong, nullable) NSDate *startedAt;
/// Reading of a clock that stopped, `nil` while running or connecting.
@property (nonatomic, copy, nullable) NSString *stoppedClock;
/// `LWRemotePause`, `LWRemotePlay` or zero while only Stop is possible.
@property (nonatomic) LWRemoteCommands primaryCommand;
/// Translated name of the primary command.
@property (nonatomic, copy, nullable) NSString *primaryTitle;
/// Translated name of the Stop button.
@property (nonatomic, copy) NSString *stopTitle;
@end

/**
 Receives a tap on the card.
 @param command Exactly one of the remote command bits.
 @param podcast Identifier the card showed at that time.
 */
typedef void (^LWLiveActivityHandler)(LWRemoteCommands command, NSString *podcast);

/// Shows at most one card. Tests record the calls instead of reaching the system.
NS_SWIFT_UI_ACTOR
@protocol LWLiveActivityDisplay <NSObject>
/// Called on the main thread for every tap.
@property (nonatomic, copy, nullable) LWLiveActivityHandler commandHandler;
/**
 Starts the card or updates the visible one.
 @param content Complete snapshot.
 @returns `NO` if the system allows no card right now, for example because the app is in the background or
 Live Activities are switched off. The same content may be offered again later.
 */
- (BOOL)showContent:(LWLiveActivityContent *)content;
/// Removes the card at once. Safe to repeat.
- (void)hide;
@end

NS_ASSUME_NONNULL_END
