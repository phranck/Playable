#import "LWPlaybackAudioSession.h"
#import <AVFAudio/AVAudioSession.h>

NS_ASSUME_NONNULL_BEGIN

/// The subset of `AVAudioSession` used for playback. Tests supply a detached notification sender.
@protocol LWPlaybackAudioDevice <NSObject>
/// Compare previous outputs with this route to distinguish an input loss from an output loss.
@property (nonatomic, readonly) AVAudioSessionRouteDescription *currentRoute;
/// Configures playback without opening the microphone or mixing other sessions.
- (BOOL)setCategory:(AVAudioSessionCategory)category mode:(AVAudioSessionMode)mode
 routeSharingPolicy:(AVAudioSessionRouteSharingPolicy)policy options:(AVAudioSessionCategoryOptions)options error:(NSError **)error;
/// Lets the system interrupt output on disconnect before the player receives the route change.
- (BOOL)setPrefersInterruptionOnRouteDisconnect:(BOOL)preferred error:(NSError **)error;
/// Only deactivation may notify other sessions that they can resume.
- (BOOL)setActive:(BOOL)active withOptions:(AVAudioSessionSetActiveOptions)options error:(NSError **)error;
@end

/// A private center and device allow full notification delivery without touching system audio.
@interface LWPlaybackAudioSession ()
/**
 Binds operations and notifications to the same device without activating it.
 @param device Test session or `nil` to obtain the shared session on the first playback request.
 @param center The notification center used by this device.
 @param handler Main-thread destination for playback events.
 @returns An idle adapter scoped to this device and center.
 */
- (instancetype)initWithDevice:(nullable id<LWPlaybackAudioDevice>)device center:(NSNotificationCenter *)center
                  eventHandler:(LWPlaybackAudioEventHandler)handler;
@end

NS_ASSUME_NONNULL_END
