//
//  LWShelfPlayerFixture.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWShelfPlayerFixture.h"
#import "LWTestServer.h"
#import "LWWebLoader.h"
#import <objc/message.h>

@interface LWQuietChannel : LWChannel
@property (nonatomic, copy) NSString *identifier;
@property (nonatomic) BOOL isOver;
@property (nonatomic, copy) NSString *chat;
@end

@implementation LWQuietChannel
@synthesize listenerCount = _quietListenerCount;
- (NSString *)channelId { return self.identifier; }
- (NSString *)name { return self.identifier; }
- (NSString *)creator { return @""; }
- (NSString *)textForField:(NSString *)field { return [field isEqualToString:@"chatUrl"] ? self.chat : nil; }
- (LWChannelState)state { return self.isOver ? LWChannelStateOffline : LWChannelStateLive; }
- (NSURL *)streamURL { return [NSURL URLWithString:@"https://example.invalid/live.mp3"]; }
- (NSURL *)feedURL { return nil; }
- (NSURL *)coverartURL { return nil; }
- (NSURL *)coverartThumbnail200URL { return nil; }
@end

@implementation LWQuietStream
- (void)play {}
- (void)stop {}
- (void)arrive { if (self.statusHandler) self.statusHandler(LWAudioStreamStatusPlaying, nil); }
- (void)runDry { if (self.statusHandler) self.statusHandler(LWAudioStreamStatusBuffering, nil); }
- (void)breakOff {
    let error = [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorNetworkConnectionLost userInfo:nil];
    if (self.statusHandler) self.statusHandler(LWAudioStreamStatusFailed, error);
}
@end

@implementation LWQuietEpisodeStream
- (instancetype)initWithURL:(NSURL *)url position:(NSTimeInterval)position loader:(LWWebLoader *)loader {
    if (!(self = [super initWithURL:url position:position loader:loader])) return nil;
    _calls = NSMutableArray.new;
    _place = position;
    return self;
}
- (void)play { [self.calls addObject:@"play"]; }
- (void)pause { [self.calls addObject:@"pause"]; }
- (void)stop { [self.calls addObject:@"stop"]; }
- (void)jumpTo:(NSTimeInterval)position {
    [self.calls addObject:@(position).stringValue];
    self.place = position;
}
- (NSTimeInterval)position { return self.place; }
- (NSTimeInterval)length { return self.measured; }
- (NSTimeInterval)guessedLength { return self.guessed; }
- (void)arrive { if (self.statusHandler) self.statusHandler(LWAudioStreamStatusPlaying, nil); }
- (void)breakOff {
    let error = [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorNetworkConnectionLost userInfo:nil];
    if (self.statusHandler) self.statusHandler(LWAudioStreamStatusFailed, error);
}
- (void)finish {
    self.place = self.measured;
    if (self.finishedHandler) self.finishedHandler();
}
@end

@implementation LWQuietLibrary
- (instancetype)init {
    let loader = [[LWWebLoader alloc] initWithConfiguration:LWTestServer.configuration isLocal:^BOOL(NSString *host) { return NO; }];
    let folder = [NSFileManager.defaultManager.temporaryDirectory URLByAppendingPathComponent:NSUUID.UUID.UUIDString];
    if (!(self = [super initWithFolder:folder loader:loader])) return nil;
    _noted = NSMutableArray.new;
    return self;
}
- (LWLibraryPodcast *)podcastWithID:(NSString *)identifier { return self.podcast; }
- (void)loadChaptersOfEpisode:(int64_t)number completion:(void (^)(NSArray<LWEpisodeChapter *> *))completion { completion(self.chapters ?: @[]); }
- (void)notePosition:(NSTimeInterval)position length:(NSTimeInterval)length ofEpisode:(LWEpisode *)episode {
    [self.noted addObject:@(position)];
    [episode takePosition:position length:length];
}
@end

@implementation LWQuietOutput {
    NSMutableDictionary<NSString *, NSNumber *> *_levels;
    NSMutableArray<void (^)(NSError *)> *_waiting;
    float _level;
}

- (void)report { if (self.volumeChangedHandler) self.volumeChangedHandler(self.speakerVolumes, self.groupVolume); }

- (void)openWithCompletionHandler:(void (^)(NSError *))handler {
    if (self.staysBusy) return;
    if (!self.refusal) {
        _levels = NSMutableDictionary.new;
        for (LWAirPlayReceiver *receiver in self.receivers) _levels[receiver.identifier] = @(_level);
    }
    handler(self.refusal);
}

- (void)addReceiver:(LWAirPlayReceiver *)receiver completionHandler:(void (^)(NSError *))handler {
    if (self.staysBusy) return;
    if (!self.refusal) _levels[receiver.identifier] = @(self.groupVolume.floatValue);
    handler(self.refusal);
}

- (void)removeReceiver:(LWAirPlayReceiver *)receiver completionHandler:(void (^)(NSError *))handler {
    if (!self.refusal) _levels[receiver.identifier] = nil;
    handler(self.refusal);
}

- (void)setVolume:(float)volume forReceiverIdentifier:(NSString *)identifier completionHandler:(void (^)(NSError *))handler {
    void (^answer)(NSError *) = ^(NSError *error) {
        if (!error) for (NSString *member in identifier ? @[identifier] : self->_levels.allKeys) self->_levels[member] = @(volume);
        if (!error) [self report];
        if (handler) handler(error);
    };
    if (!self.holdsVolumes) return answer(nil);
    if (!_waiting) _waiting = NSMutableArray.new;
    [_waiting addObject:answer];
}

- (void)answer:(NSError *)error {
    void (^answer)(NSError *) = _waiting.firstObject;
    if (!answer) return;
    [_waiting removeObjectAtIndex:0];
    answer(error);
}

- (void)setVolume:(float)volume { _level = volume; }
- (float)volume { return _level; }
- (NSDictionary<NSString *, NSNumber *> *)speakerVolumes {
    let volumes = [NSMutableDictionary dictionaryWithDictionary:_levels ?: @{}];
    [volumes removeObjectsForKeys:self.silentSpeakers.allObjects ?: @[]];
    return volumes;
}
- (NSNumber *)groupVolume { return [_levels.allValues valueForKeyPath:@"@avg.self"]; }
- (void)writeBuffer:(AVAudioPCMBuffer *)buffer {}
- (NSUInteger)discardHeldAudio {
    if (!_discards) _discards = NSMutableArray.new;
    [_discards addObject:@(self.isMuted)];
    return 0;
}
- (void)close {}

@end

@implementation LWQuietPlayer {
    NSMutableArray<LWQuietStream *> *_streams;
    LWQuietOutput *_output;
}

/// Skips the singleton's setup, which opens the user's file of AirPlay volumes.
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wobjc-designated-initializers"
- (instancetype)init {
    struct objc_super session = { self, LWPlaybackSession.class };
    return ((id (*)(struct objc_super *, SEL))objc_msgSendSuper)(&session, @selector(init));
}
#pragma clang diagnostic pop

- (LWAudioStream *)streamForURL:(NSURL *)url {
    if (!_streams) _streams = NSMutableArray.new;
    [_streams addObject:[[LWQuietStream alloc] initWithURL:url]];
    return _streams.lastObject;
}

- (LWEpisodeStream *)streamForEpisode:(LWEpisode *)episode position:(NSTimeInterval)position {
    _lastEpisodeStream = [[LWQuietEpisodeStream alloc] initWithURL:episode.audio position:position loader:LWEpisodeStream.sharedLoader];
    _lastEpisodeStream.measured = 1000;
    _episodeStreams++;
    return _lastEpisodeStream;
}

- (LWAirPlayOutput *)outputForReceivers:(NSArray<LWAirPlayReceiver *> *)receivers {
    _output = [[LWQuietOutput alloc] initWithReceivers:receivers senderName:@"Tests"];
    _output.refusal = self.refusal;
    _output.staysBusy = self.connectsForever;
    _output.silentSpeakers = self.silentSpeakers;
    return _output;
}

- (NSArray<LWQuietStream *> *)streams { return _streams.copy ?: @[]; }
- (LWQuietStream *)lastStream { return _streams.lastObject; }
- (LWQuietOutput *)output { return _output; }

@end

@implementation LWQuietBrowser
- (void)start { self.starts++; }
- (void)stop { self.stops++; }
- (LWAirPlayBrowserProblem)problem { return self.refusal; }
- (NSDictionary<NSString *, NSString *> *)productNames { return self.resolvedNames ?: @{}; }
- (void)report:(NSArray<LWAirPlayReceiver *> *)receivers {
    if (self.receiversChangedHandler) self.receiversChangedHandler(receivers);
}
@end

LWChannel *LWQuietPodcast(NSString *identifier) {
    let channel = LWQuietChannel.new;
    channel.identifier = identifier;
    return channel;
}

void LWQuietChat(LWChannel *podcast, NSString *address) { ((LWQuietChannel *)podcast).chat = address; }

NSArray<LWEpisodeChapter *> *LWQuietChapters(NSArray<NSNumber *> *starts) {
    let chapters = [NSMutableArray<LWEpisodeChapter *> new];
    for (NSNumber *start in starts) {
        let title = [NSString stringWithFormat:@"Chapter %lu", chapters.count + 1];
        [chapters addObject:[[LWEpisodeChapter alloc] initWithStart:start.doubleValue title:title address:nil]];
    }
    return chapters;
}

LWEpisode *LWQuietEpisode(int64_t number) {
    let episode = LWEpisode.new;
    episode.number = number;
    episode.podcastID = @"podcast";
    episode.guid = @(number).stringValue;
    episode.title = [NSString stringWithFormat:@"Episode %lld", number];
    episode.audio = [NSURL URLWithString:[NSString stringWithFormat:@"https://example.invalid/%lld.mp3", number]];
    episode.persons = @[];
    episode.listed = YES;
    episode.duration = 1000;
    return episode;
}

void LWQuietEnd(LWChannel *podcast) { ((LWQuietChannel *)podcast).isOver = YES; }

void LWQuietBegin(LWChannel *podcast) { ((LWQuietChannel *)podcast).isOver = NO; }

LWAirPlayReceiver *LWQuietSpeaker(NSString *identifier, NSString *name) {
    return [[LWAirPlayReceiver alloc] initWithIdentifier:identifier name:name host:@"speaker.invalid" port:7000
                                                   model:@"One" manufacturer:@"Sonos"];
}
