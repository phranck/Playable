//
//  Created by Frank Gregor on 24/03/2017.
//  Copyright © 2017 LAYERED. All rights reserved.
//

#import <MediaPlayer/MediaPlayer.h>

#import "LWPlayer.h"
#import "LWAirPlayOutput.h"
#import "LWAirPlayReceiver.h"
#import "LWPlaybackSession_Private.h"
#import "LWChannel.h"
#import "LWChannelManager.h"
#import "LWEpisode.h"
#import "NSUserDefaults+Playable.h"

#import "NSApplication+Tools.h"

const CGFloat kLWPlayerViewHeight = 73.0;
/// AirplayKit anchors the first frame this many seconds ahead, so speakers are that far behind the stream.
static const NSTimeInterval kSpeakerLead = 2.0;
NSNotificationName const LWPlayerDidChangeAirPlayVolumeNotification = @"LWPlayerDidChangeAirPlayVolumeNotification";

@interface LWPlayer ()
@property (nonatomic) NSUInteger artworkRevision;
@property (nonatomic, strong, nullable) LWAirPlayOutput *airPlayOutput;
@property (nonatomic, copy) NSArray<LWAirPlayReceiver *> *airPlayReceivers;
@property (nonatomic, copy) NSDictionary<NSString *, NSNumber *> *airPlaySpeakerVolumes;
@property (nonatomic, strong, nullable) NSNumber *airPlayGroupVolume;
@property (nonatomic, assign) PAVolumeMemory *airPlayVolumeMemory;
@end

@implementation LWPlayer

LW_SINGLETON(sharedInstance)

- (instancetype)initSingleton {
    self = [super init];
    if (!self) return nil;

    _airPlayReceivers = @[];
    _airPlaySpeakerVolumes = @{};
    let support = [NSFileManager.defaultManager URLsForDirectory:NSApplicationSupportDirectory
                                                         inDomains:NSUserDomainMask].firstObject;
    let file = [[support URLByAppendingPathComponent:@"Playable" isDirectory:YES]
                  URLByAppendingPathComponent:@"airplay-volumes.json"];
    PAResult memoryResult = PAResultOK;
    _airPlayVolumeMemory = pa_volume_memory_open(file.path.UTF8String,
        NSUserDefaults.standardUserDefaults.remembersAirPlaySpeakerVolume, &memoryResult);
    if (!_airPlayVolumeMemory) LWLogError(@"AirPlay volume memory: %@", @(pa_result_description(memoryResult)));

    return self;
}

- (void)dealloc {
    pa_volume_memory_close(_airPlayVolumeMemory);
}

// MARK: - Setup

// The stream URL comes from the backend and can be absent, so the channel is turned away before
// anything is built from it.
- (BOOL)canPlayChannel:(LWChannel *)channel {
    if (channel.streamURL) {
        return YES;
    }

    LWLogError(@"channel '%@' carries no stream URL", channel.name);
    [NSNotificationCenter.defaultCenter postNotificationName:LWPlayerErrorPlayingNotification
                                                      object:nil
                                                    userInfo:@{ kUserInfoPlayingChannelKey: channel }];
    return NO;
}

/// Name and cover come from here, so the bar and Control Center show what the grid shows.
- (LWChannel *)currentPodcast {
    if (!self.currentChannel) return nil;
    return [LWChannelManager.sharedManager podcastWithId:self.currentChannel.channelId] ?: self.currentChannel;
}

/// Whether a connection is open.
- (BOOL)isSounding {
    return (self.status == LWPlayerStatusPlaying || self.status == LWPlayerStatusWaiting);
}

/**
 Decides which registration a request for a podcast is about.

 @param podcast A podcast from the catalog, or a single registration, which is always its own answer.
 @return The connected registration whilst it can be heard or nothing else of the podcast is on air, and
         the one to listen to otherwise.
 */
- (LWChannel *)registrationToPlayOfPodcast:(LWChannel *)podcast {
    let connected = [podcast memberWithId:self.currentChannel.channelId];
    if (connected && (self.isSounding || connected.isLive || !podcast.isLive)) {
        return connected;
    }

    return podcast.playbackChannel;
}

- (void)setupPlayerWithChannel:(nonnull LWChannel *)podcast {
    let channel = [self registrationToPlayOfPodcast:podcast];
    if (![self canPlayChannel:channel]) {
        return;
    }

    let notificationCenter = NSNotificationCenter.defaultCenter;

    switch (self.status) {
        case LWPlayerStatusUndefined:
        case LWPlayerStatusEnded: {
            [self startChannel:channel];
            break;
        }

        case LWPlayerStatusPaused: {
            if (![self.currentChannel isEqual:channel]) {
                [self startChannel:channel];
                break;
            }

            [self resume];
            break;
        }

        default: {
            if ([self.currentChannel isEqual:channel]) {
                [self pause];
                break;
            }

            // Another channel whilst one is playing: the one that was on says so before the new one
            // starts, because the grid follows both.
            if (self.currentChannel) [notificationCenter postNotificationName:LWPlayerDidChangedChannelNotification
                                              object:nil
                                            userInfo:@{ kUserInfoReplacedChannelKey: self.currentChannel,
                                                        kUserInfoPlayingChannelKey: channel }];
            [self startChannel:channel];
            break;
        }
    }
}

// MARK: - Audio Control

- (void)play {
    if (self.currentEpisode) return [self startEpisode:self.currentEpisode at:self.position];
    if (!self.currentChannel) {
        LWLogError(@"Before playing, please set a channel using 'setupPlayerWithChannel:'");
        return;
    }

    [self startChannel:self.currentChannel];
}

- (void)resume {
    if (self.currentEpisode) return [self resumeEpisode];
    if (!self.currentChannel) {
        LWLogError(@"Before playing, please set a channel using 'setupPlayerWithChannel:'");
        return;
    }

    // Opened afresh, because a live stream carried on without us. What comes back is the broadcast as
    // it stands now, not the moment it was left at.
    [self startChannel:self.currentChannel];

    [NSNotificationCenter.defaultCenter postNotificationName:LWPlayerDidResumePlayingNotification
                                                      object:nil
                                                    userInfo:@{ kUserInfoPlayingChannelKey: self.currentChannel }];
}

// There is no holding a live stream, so this closes the connection and keeps the channel. What it is
// not is a mute: a connection that stays open goes on using the line and goes on counting as a listener
// for a broadcast nobody is listening to. -resume opens it again, wherever the broadcast has got to.
- (void)pause {
    if (self.currentEpisode) {
        [super pause];
        [self.airPlayOutput discardHeldAudio];
        return;
    }
    if (!self.currentChannel) {
        LWLogInfo(@"Nothing to pause. The player isn't playing.");
        return;
    }

    [super pause];

    [NSNotificationCenter.defaultCenter postNotificationName:LWPlayerDidPausePlayingNotification
                                                      object:nil
                                                    userInfo:@{ kUserInfoPlayingChannelKey: self.currentChannel }];
}

- (void)stop {
    if (self.currentEpisode) return [super stop];
    if (!self.currentChannel) {
        LWLogInfo(@"Nothing to stop. The player isn't playing.");
        return;
    }

    let channel = self.currentChannel;

    [super stop];

    [NSNotificationCenter.defaultCenter postNotificationName:LWPlayerDidStopPlayingNotification
                                                      object:nil
                                                    userInfo:@{ kUserInfoPlayingChannelKey: channel }];
}

- (void)togglePlayback {
    if (self.status == LWPlayerStatusUndefined) return;

    if (self.offersPause) [self pause];
    else [self resume];
}

// MARK: - Custom Accessors

- (float)volume {
    if (self.airPlayOutput) {
        return self.airPlayGroupVolume ? self.airPlayGroupVolume.floatValue : self.airPlayOutput.volume;
    }
    return self.localVolume;
}

- (void)setVolume:(float)volume {
    if (self.airPlayOutput) {
        self.airPlayOutput.volume = volume;
    } else {
        self.localVolume = volume;
    }
}

- (void)setLoudness:(float)loudness {
    [super setLoudness:loudness];
    self.airPlayOutput.loudness = self.loudness;
}

// MARK: - Where the audio goes

- (void)setRemembersAirPlaySpeakerVolume:(BOOL)enabled {
    pa_volume_memory_set_enabled(self.airPlayVolumeMemory, enabled);
}

- (void)setAirPlayVolume:(float)volume forReceiverIdentifier:(NSString *)identifier
      completionHandler:(void (^)(NSError *))handler {
    let output = self.airPlayOutput;
    if (!output) {
        if (handler) handler([NSError errorWithDomain:LWAirPlayOutputErrorDomain
                                                code:LWAirPlayOutputErrorSessionEnded userInfo:nil]);
        return;
    }
    [output setVolume:volume forReceiverIdentifier:identifier completionHandler:handler];
}

- (BOOL)soundsHere { return !self.airPlayOutput || self.playsAlongSpeakers; }

- (void)setPlaysAlongSpeakers:(BOOL)playsAlongSpeakers {
    if (_playsAlongSpeakers == playsAlongSpeakers) return;

    _playsAlongSpeakers = playsAlongSpeakers;
    if (self.airPlayOutput) [self adoptAirPlayDestination];
}

/// Creates the group for these speakers without opening it.
- (LWAirPlayOutput *)outputForReceivers:(NSArray<LWAirPlayReceiver *> *)receivers {
    return [[LWAirPlayOutput alloc] initWithReceivers:receivers senderName:NSApplication.applicationName];
}

- (void)setAirPlayReceivers:(NSArray<LWAirPlayReceiver *> *)receivers completionHandler:(void (^)(NSError *))handler {
    if ([receivers isEqualToArray:self.airPlayReceivers]) {
        if (handler) handler(nil);
        return;
    }

    if (receivers.count == 0) {
        [self.airPlayOutput close];
        self.airPlayOutput = nil;
        self.airPlayReceivers = @[];
        [self adoptAirPlayDestination];
        if (handler) handler(nil);
        return;
    }

    let output = self.airPlayOutput;
    if (output) {
        let added = [receivers filteredArrayUsingPredicate:
            [NSPredicate predicateWithBlock:^BOOL(LWAirPlayReceiver *receiver, NSDictionary *bindings) {
                return ![self.airPlayReceivers containsObject:receiver];
            }]];
        let removed = [self.airPlayReceivers filteredArrayUsingPredicate:
            [NSPredicate predicateWithBlock:^BOOL(LWAirPlayReceiver *receiver, NSDictionary *bindings) {
                return ![receivers containsObject:receiver];
            }]];
        if (added.count == 1 && removed.count == 0) {
            [output addReceiver:added.firstObject completionHandler:^(NSError *error) {
                if (!error && self.airPlayOutput == output) {
                    self.airPlayReceivers = receivers;
                    [self adoptAirPlayDestination];
                }
                if (handler) handler(error);
            }];
            return;
        }
        if (removed.count == 1 && added.count == 0) {
            [output removeReceiver:removed.firstObject completionHandler:^(NSError *error) {
                if (!error && self.airPlayOutput == output) {
                    self.airPlayReceivers = receivers;
                    [self adoptAirPlayDestination];
                }
                if (handler) handler(error);
            }];
            return;
        }
        if (handler) handler([NSError errorWithDomain:LWAirPlayOutputErrorDomain
                                                code:LWAirPlayOutputErrorSenderFailed userInfo:nil]);
        return;
    }

    let newOutput = [self outputForReceivers:receivers];
    newOutput.volumeMemory = self.airPlayVolumeMemory;
    newOutput.volume = self.localVolume;

    // Both held weakly, because the output owns this block and would otherwise own itself through it.
    @weakify(self);
    @weakify(newOutput);
    newOutput.endedHandler = ^{
        @strongify(self);
        @strongify(newOutput);
        [self airPlayOutputDidEnd:newOutput];
    };
    newOutput.receiverLostHandler = ^(NSString *identifier) {
        @strongify(self);
        @strongify(newOutput);
        if (self.airPlayOutput != newOutput) return;
        self.airPlayReceivers = [self.airPlayReceivers filteredArrayUsingPredicate:
            [NSPredicate predicateWithBlock:^BOOL(LWAirPlayReceiver *receiver, NSDictionary *bindings) {
                return ![receiver.identifier isEqualToString:identifier];
            }]];
        if (self.airPlayReceivers.count == 0) {
            [newOutput close];
            self.airPlayOutput = nil;
        }
        [self adoptAirPlayDestination];
    };
    newOutput.volumeChangedHandler = ^(NSDictionary<NSString *, NSNumber *> *volumes, NSNumber *groupVolume) {
        @strongify(self);
        @strongify(newOutput);
        if (self.airPlayOutput == newOutput) [self adoptAirPlayVolumesFromOutput:newOutput];
    };

    // The audio is still on the Mac whilst pairing runs, so a receiver that refuses leaves
    // everything exactly as it was.
    [newOutput openWithCompletionHandler:^(NSError *error) {
        @strongify(self);

        if (error) {
            [newOutput close];

            if (handler) handler(error);
            return;
        }

        self.airPlayOutput = newOutput;
        self.airPlayReceivers = receivers;
        [self adoptAirPlayDestination];

        if (handler) handler(nil);
    }];
}

- (NSString *)messageForAirPlayError:(NSError *)error requestedReceivers:(NSArray<LWAirPlayReceiver *> *)requested {
    // Going back to this Mac whilst a speaker is still connecting ends the attempt on purpose.
    if (error.code == LWAirPlayOutputErrorSessionEnded) return nil;

    for (LWAirPlayReceiver *receiver in requested) {
        if ([self.airPlayReceivers containsObject:receiver]) continue;
        return error.code == LWAirPlayOutputErrorPairingRefused ? receiver.refusalMessage : receiver.connectionFailureMessage;
    }
    for (LWAirPlayReceiver *receiver in self.airPlayReceivers) {
        if (![requested containsObject:receiver]) return receiver.removalFailureMessage;
    }
    return nil;
}

/**
 Points the stream at whichever destination is in force.

 Called after every change of destination and after every stream is built, because the stream is made
 afresh for each podcast and after each pause whilst the speaker stays chosen.
 */
- (void)routeStreamToDestination {
    let output = self.airPlayOutput;
    output.loudness = self.loudness;

    if (output) {
        self.stream.audioHandler = ^(AVAudioPCMBuffer *buffer) {
            [output writeBuffer:buffer];
        };
    }
    else {
        self.stream.audioHandler = nil;
    }
    self.stream.localOutputSilenced = !self.soundsHere;
    if (self.currentEpisode) ((LWEpisodeStream *)self.stream).latency = output ? kSpeakerLead : 0;
    self.stream.localOutputDelay = output && self.soundsHere ? kSpeakerLead : 0;

    // Whether there is a stream to route at all is the thing that is easy to miss: the destination
    // is chosen against the player, and the stream is made afresh for each podcast.
    LWLogInfo(@"the audio now goes to %@, with %@",
              (output ? [self.airPlayReceivers valueForKey:@"name"] : @"this Mac"),
              (self.stream ? @"a stream to route" : @"no stream yet"));
}

- (void)adoptAirPlayDestination {
    [self routeStreamToDestination];
    [self adoptAirPlayVolumesFromOutput:self.airPlayOutput];

    [NSNotificationCenter.defaultCenter postNotificationName:LWPlayerDidChangeAirPlayDestinationNotification
                                                      object:nil];
}

- (void)adoptAirPlayVolumesFromOutput:(LWAirPlayOutput *)output {
    self.airPlaySpeakerVolumes = output.speakerVolumes ?: @{};
    self.airPlayGroupVolume = output.groupVolume;
    [NSNotificationCenter.defaultCenter postNotificationName:LWPlayerDidChangeAirPlayVolumeNotification
                                                      object:nil];
}

// The group ended: every member is gone or the sender failed. The audio comes home rather than
// stopping, and the row is told, because nobody chose this.
- (void)airPlayOutputDidEnd:(LWAirPlayOutput *)output {
    if (self.airPlayOutput != output) {
        return;
    }

    LWLogInfo(@"the AirPlay group %@ ended", [self.airPlayReceivers valueForKey:@"name"]);

    [output close];
    self.airPlayOutput = nil;
    self.airPlayReceivers = @[];

    [self adoptAirPlayDestination];
}

/// The Mac clock and transport controls include the connection phase.
- (BOOL)timesConnection { return YES; }

/// Drop samples still waiting for the group after the old stream has closed.
- (LWAudioStream *)streamForURL:(NSURL *)url {
    [self.airPlayOutput discardHeldAudio];
    return [super streamForURL:url];
}

- (LWEpisodeStream *)streamForEpisode:(LWEpisode *)episode position:(NSTimeInterval)position {
    [self.airPlayOutput discardHeldAudio];
    return [super streamForEpisode:episode position:position];
}

- (void)startEpisode:(LWEpisode *)episode at:(NSTimeInterval)position {
    let channel = self.currentChannel;
    self.artworkRevision++;
    [super startEpisode:episode at:position];
    // Whoever follows broadcasts knows no episodes. For them the live playback is over.
    if (channel) [NSNotificationCenter.defaultCenter postNotificationName:LWPlayerDidStopPlayingNotification object:nil
                                                                 userInfo:@{ kUserInfoPlayingChannelKey: channel }];
}

- (void)jumpTo:(NSTimeInterval)position {
    [super jumpTo:position];
    if (self.currentEpisode) [self.airPlayOutput discardHeldAudio];
}

/// Preserve the existing Mac observer order and the destination across stream changes.
- (void)startChannel:(LWChannel *)channel {
    self.artworkRevision++;
    [super startChannel:channel];
    [NSNotificationCenter.defaultCenter postNotificationName:LWPlayerDidStartPlayingNotification
                                                      object:nil
                                                    userInfo:@{ kUserInfoPlayingChannelKey: channel }];
}

/// The Mac delegate closes the player on stream loss. Without one the channel stays, so the failure is
/// also published like every other transition.
- (void)playbackFailed:(NSError *)error {
    if ([self.delegate respondsToSelector:@selector(playerDidFailWithError:)]) {
        [self.delegate playerDidFailWithError:error];
    }
    if (self.currentChannel) {
        [NSNotificationCenter.defaultCenter postNotificationName:LWPlayerErrorPlayingNotification
                                                          object:nil
                                                        userInfo:@{ kUserInfoPlayingChannelKey: self.currentChannel }];
    }
    [super playbackFailed:error];
}

- (void)clockTick {
    [self.delegate playerCurrentPlayingTime:self.elapsed];
}

@end
