#import "LWNowPlayingOutput.h"
#import <MediaPlayer/MPNowPlayingInfoCenter.h>
#import <MediaPlayer/MPRemoteCommandCenter.h>
#import <MediaPlayer/MPRemoteCommandEvent.h>

/// The sole adapter to the process-wide media centers. An idle binding acquires neither center.
@interface LWSystemNowPlaying : NSObject <LWNowPlayingOutput>
@end

@implementation LWSystemNowPlaying {
    /// Maps each supported action to its system command for the current selection only.
    NSDictionary<NSNumber *, MPRemoteCommand *> *_commands;
    /// Each opaque target belongs to exactly one command. Initially empty.
    NSMutableDictionary<NSNumber *, id> *_targets;
    /// Belongs to the same selection as the targets.
    LWSeekHandler _seek;
}

- (void)setSeekHandler:(LWSeekHandler)handler { _seek = [handler copy]; }

- (void)setCommandHandler:(LWRemoteHandler)handler {
    for (NSNumber *key in _targets) {
        [_commands[key] removeTarget:_targets[key]];
    }
    _targets = nil;
    _commands = nil;
    if (!handler) return;

    /// Only the Mac plays episodes, which have a timeline, and only the iPhone has neighboring podcasts.
    MPRemoteCommandCenter *center = MPRemoteCommandCenter.sharedCommandCenter;
    _commands = @{
        @(LWRemotePlay): center.playCommand,
        @(LWRemotePause): center.pauseCommand,
        @(LWRemoteToggle): center.togglePlayPauseCommand,
        @(LWRemoteStop): center.stopCommand,
#if TARGET_OS_IOS
        @(LWRemoteNext): center.nextTrackCommand,
        @(LWRemotePrevious): center.previousTrackCommand
#else
        @(LWRemoteSkipBack): center.skipBackwardCommand,
        @(LWRemoteSkipAhead): center.skipForwardCommand,
        @(LWRemoteSeek): center.changePlaybackPositionCommand
#endif
    };
#if TARGET_OS_OSX
    center.skipBackwardCommand.preferredIntervals = @[@(LWSkipBackTime)];
    center.skipForwardCommand.preferredIntervals = @[@(LWSkipAheadTime)];
#endif
    LWSeekHandler seek = _seek;
    _targets = NSMutableDictionary.new;
    for (NSNumber *key in _commands) {
        _targets[key] = [_commands[key] addTargetWithHandler:^MPRemoteCommandHandlerStatus(MPRemoteCommandEvent *event) {
            if ([event isKindOfClass:MPChangePlaybackPositionCommandEvent.class]) {
                return seek ? seek(((MPChangePlaybackPositionCommandEvent *)event).positionTime) : MPRemoteCommandHandlerStatusCommandFailed;
            }
            return handler(key.unsignedIntegerValue);
        }];
    }
}

- (void)setEnabledCommands:(LWRemoteCommands)commands {
    for (NSNumber *key in _commands) {
        /// A metadata update can leave every transport action unchanged.
        MPRemoteCommand *command = _commands[key];
        /// Only actions valid for the current transport state should be tappable.
        BOOL enabled = (commands & key.unsignedIntegerValue) != 0;
        if (command.isEnabled != enabled) command.enabled = enabled;
    }
}

- (void)setNowPlayingInfo:(NSDictionary<NSString *, id> *)info {
    MPNowPlayingInfoCenter.defaultCenter.nowPlayingInfo = info;
}

/// iOS follows the audio session instead.
- (void)setPlaybackState:(MPNowPlayingPlaybackState)state {
#if TARGET_OS_OSX
    MPNowPlayingInfoCenter.defaultCenter.playbackState = state;
#endif
}
@end

@implementation LWNowPlaying (System)
- (instancetype)initWithPlayer:(LWPlaybackSession<LWNowPlayingSession> *)player loader:(id<LWNowPlayingCovers>)loader {
    return [self initWithPlayer:player output:LWSystemNowPlaying.new loader:loader];
}
@end
