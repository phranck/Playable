#import "LWNowPlaying.h"
#import <MediaPlayer/MPNowPlayingInfoCenter.h>
#import <MediaPlayer/MPRemoteCommand.h>

NS_ASSUME_NONNULL_BEGIN

/**
 Evaluates an event against the session at delivery time.
 @param command Exactly one of the remote command bits.
 @returns The result of handling this event for the bound podcast.
 */
typedef MPRemoteCommandHandlerStatus (^LWRemoteHandler)(LWRemoteCommands command);

/// Goes on elsewhere in the bound episode.
/// @param position The target in seconds.
/// @returns The result, a failure where there is no timeline.
typedef MPRemoteCommandHandlerStatus (^LWSeekHandler)(NSTimeInterval position);

/// Main-thread destination for a single player's metadata and transport commands.
@protocol LWNowPlayingOutput <NSObject>
/**
 Replaces this binding's targets without affecting other owners.
 @param handler Receives events for one selection. Passing `nil` removes the targets.
 */
- (void)setCommandHandler:(nullable LWRemoteHandler)handler;
/**
 Updates availability without installing a second handler.
 @param commands Supported actions in the current state, or zero to disable all of them.
 */
- (void)setEnabledCommands:(LWRemoteCommands)commands;
/**
 Replaces the entire item so absent fields never survive a switch.
 @param info Live metadata, or `nil` to clear the previous publication.
 */
- (void)setNowPlayingInfo:(nullable NSDictionary<NSString *, id> *)info;
/**
 States the transport explicitly, because macOS cannot derive it from the audio of an app.
 @param state Playing while the visible button offers Pause, or stopped once the item is gone.
 */
- (void)setPlaybackState:(MPNowPlayingPlaybackState)state;
@optional
/**
 Takes the target of `LWRemoteSeek`, just as `setCommandHandler:` takes everything else and always before it.
 @param handler Receives positions for one selection. Passing `nil` removes it.
 */
- (void)setSeekHandler:(nullable LWSeekHandler)handler;
@end

/// The observer needs no global media center or network client of its own.
@interface LWNowPlaying ()
/**
 Takes up an existing selection immediately and observes only this session's changes.
 @param player Main-thread owner of the stream and catalog selection.
 @param output Destination for metadata and source of remote actions.
 @param loader Shared cover scheduler or an isolated in-memory provider.
 @returns A binding that detaches its subscriptions on release without stopping the player.
 */
- (instancetype)initWithPlayer:(LWPlaybackSession<LWNowPlayingSession> *)player output:(id<LWNowPlayingOutput>)output
                        loader:(id<LWNowPlayingCovers>)loader;
@end
NS_ASSUME_NONNULL_END
