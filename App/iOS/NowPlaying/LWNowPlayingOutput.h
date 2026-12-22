#import "LWNowPlaying.h"
#import <MediaPlayer/MPRemoteCommand.h>

NS_ASSUME_NONNULL_BEGIN
@class LWArtworkLoader;

/// A single event selects one bit. The enabled set is empty while stopped.
typedef NS_OPTIONS(NSUInteger, LWRemoteCommands) {
    /// Rejoin a paused broadcast or explicitly retry a lost connection.
    LWRemotePlay = 1 << 0,
    /// Close a playing stream while keeping its podcast.
    LWRemotePause = 1 << 1,
    /// Perform the available primary action on a headset button press.
    LWRemoteToggle = 1 << 2,
    /// Discard the selection, including an unfinished connection.
    LWRemoteStop = 1 << 3
};

/**
 Evaluates an event against the session at delivery time.
 @param command Exactly one of the remote command bits.
 @returns The result of handling this event for the bound podcast.
 */
typedef MPRemoteCommandHandlerStatus (^LWRemoteHandler)(LWRemoteCommands command);

/// Main-thread destination for a single player's metadata and transport commands.
@protocol LWNowPlayingOutput <NSObject>
/**
 Replaces this binding's targets without affecting other owners.
 @param handler Receives events for one selection. Passing `nil` removes the targets.
 */
- (void)setCommandHandler:(nullable LWRemoteHandler)handler;
/**
 Updates availability without installing a second handler.
 @param commands Supported actions in the current state, or zero to disable all four.
 */
- (void)setEnabledCommands:(LWRemoteCommands)commands;
/**
 Replaces the entire item so absent fields never survive a switch.
 @param info Live metadata, or `nil` to clear the previous publication.
 */
- (void)setNowPlayingInfo:(nullable NSDictionary<NSString *, id> *)info;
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
- (instancetype)initWithPlayer:(LWLivePlayer *)player output:(id<LWNowPlayingOutput>)output loader:(LWArtworkLoader *)loader;
@end
NS_ASSUME_NONNULL_END
