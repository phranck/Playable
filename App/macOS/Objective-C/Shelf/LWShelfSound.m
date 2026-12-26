//
//  LWShelfSound.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWShelfSound.h"
#import "LWAirPlayOutput.h"
#import "LWAirPlayReceiver.h"
#import "LWAirPlaySpeakerSearch.h"
#import "LWChannel.h"
#import "LWPlayer.h"
#import "Macros.h"
#import "NSImage+Playable.h"
#import "NSUserDefaults+Playback.h"

NSString *const LWShelfThisMac = @"";

/// A speaker rounds its volume and is silent below 0.03. A report this close to what was asked for is no change.
static const float kRounding = 0.04F;

@interface LWShelfOutput ()
@property (nonatomic, copy) NSString *identifier, *name;
@property (nonatomic, copy, nullable) NSString *product, *failure, *briefFailure;
@property (nonatomic, getter=isOn) BOOL on;
@property (nonatomic, getter=isBusy) BOOL busy;
@property (nonatomic) float level;
@property (nonatomic) BOOL knowsLevel;
@end

@implementation LWShelfOutput
@end

@implementation LWShelfSound {
    LWPlayer *_player;
    LWAirPlaySpeakerSearch *_search;
    NSUserDefaults *_defaults;
    /// The volume of every output that is on, as the listener left it. Speakers that have not said theirs are missing.
    NSMutableDictionary<NSString *, NSNumber *> *_levels;
    /// The speakers that are on without a known volume.
    NSSet<NSString *> *_unknown;
    /// The volumes compared with the loudest one that is on. They outlast silence. The one of this Mac is above 1 where it
    /// is off and was louder, and missing until something is heard.
    NSMutableDictionary<NSString *, NSNumber *> *_shares;
    /// The speakers that have not confirmed the last volume yet.
    NSMutableSet<NSString *> *_unconfirmed;
    NSString *_busyOutput;
    /// Why the last switching failed, as a sentence and in a few words.
    NSString *_failure, *_briefFailure;
    /// The output that failed.
    NSString *_failedOutput;
}

- (instancetype)initWithPlayer:(LWPlayer *)player search:(LWAirPlaySpeakerSearch *)search defaults:(NSUserDefaults *)defaults {
    if (!(self = [super init])) return nil;

    _player = player;
    _search = search;
    _defaults = defaults;
    _levels = NSMutableDictionary.new;
    _shares = NSMutableDictionary.new;
    _unconfirmed = NSMutableSet.new;
    if (!player.currentChannel) player.localVolume = defaults.playerVolume;
    [self adoptLevels];

    @weakify(self);
    search.changeHandler = ^{ @strongify(self); [self publish]; };

    let center = NSNotificationCenter.defaultCenter;
    [center addObserver:self selector:@selector(podcastDidStart:) name:LWPlayerDidStartPlayingNotification object:nil];
    [center addObserver:self selector:@selector(follow) name:LWPlaybackDidChangeNotification object:player];
    [center addObserver:self selector:@selector(follow) name:LWPlayerDidChangeAirPlayDestinationNotification object:nil];
    [center addObserver:self selector:@selector(follow) name:LWPlayerDidChangeAirPlayVolumeNotification object:nil];
    [center addObserver:self selector:@selector(searchAgain) name:NSApplicationDidBecomeActiveNotification object:nil];
    return self;
}

- (void)publish { if (self.didChange) self.didChange(); }

- (void)follow {
    [self adoptLevels];
    [self publish];
}

// MARK: - Speakers

- (void)open {
    _failure = nil;
    [_search start];
}

- (void)close { [_search stop]; }

/// The listener may come back from System Settings, where the search was allowed.
- (void)searchAgain {
    if (_search.state == LWAirPlaySearchDenied) [_search start];
}

- (NSArray<LWAirPlayReceiver *> *)chosen { return _player.airPlayReceivers ?: @[]; }

/// Everything found, and what is in use without being found any more.
- (NSArray<LWAirPlayReceiver *> *)speakers {
    let speakers = [NSMutableOrderedSet<LWAirPlayReceiver *> orderedSetWithArray:_search.receivers];
    [speakers addObjectsFromArray:self.chosen];
    return speakers.array;
}

- (NSArray<LWShelfOutput *> *)outputs {
    let mac = [self outputWithIdentifier:LWShelfThisMac name:NSLocalizedString(@"This Mac", @"AirPlay destination")];
    mac.product = [LWAirPlayReceiver productNameForManufacturer:@"" model:NSImage.currentDeviceModel ?: @""];

    let outputs = [NSMutableArray<LWShelfOutput *> arrayWithObject:mac];
    for (LWAirPlayReceiver *speaker in self.speakers) {
        let output = [self outputWithIdentifier:speaker.identifier name:speaker.name];
        output.product = [speaker productNameFromResolvedNames:_search.productNames];
        [outputs addObject:output];
    }
    return outputs;
}

- (LWShelfOutput *)outputWithIdentifier:(NSString *)identifier name:(NSString *)name {
    let output = LWShelfOutput.new;
    output.identifier = identifier;
    output.name = name;
    output.on = [self isOn:identifier];
    output.busy = [identifier isEqualToString:_busyOutput];
    output.level = _levels[identifier].floatValue;
    output.knowsLevel = _levels[identifier] != nil;
    output.failure = [identifier isEqualToString:_failedOutput] ? _failure : nil;
    output.briefFailure = output.failure ? _briefFailure : nil;
    return output;
}

- (BOOL)isOn:(NSString *)identifier { return _levels[identifier] || [_unknown containsObject:identifier]; }

- (BOOL)canSwitchOff { return _levels.count + _unknown.count > 1 && !_busyOutput; }

- (void)toggleOutput:(NSString *)identifier {
    let isOn = [self isOn:identifier];
    if (_busyOutput || (isOn && !self.canSwitchOff)) return;

    _failure = nil;
    if ([identifier isEqualToString:LWShelfThisMac]) {
        _player.playsAlongSpeakers = !isOn;
        [self follow];
        return;
    }

    let wanted = [NSMutableArray<LWAirPlayReceiver *> new];
    for (LWAirPlayReceiver *speaker in self.speakers) {
        let isChosen = [self.chosen containsObject:speaker];
        if ([speaker.identifier isEqualToString:identifier] ? !isOn : isChosen) [wanted addObject:speaker];
    }
    // This Mac goes on playing when the first speaker joins it.
    if (self.chosen.count == 0) _player.playsAlongSpeakers = YES;

    [self switchTo:wanted busy:identifier];
}

- (BOOL)reachesSpeakers { return self.chosen.count > 0; }
- (BOOL)canPlayOnlyHere { return self.reachesSpeakers && !_busyOutput; }

- (void)playOnlyHere {
    if (!self.canPlayOnlyHere) return;

    _failure = nil;
    [self switchTo:@[] busy:LWShelfThisMac];
}

/// Hands the sound to these speakers. The output that was pressed is busy until they answer.
- (void)switchTo:(NSArray<LWAirPlayReceiver *> *)wanted busy:(NSString *)identifier {
    _busyOutput = identifier;
    [self publish];
    @weakify(self);
    [_player setAirPlayReceivers:wanted completionHandler:^(NSError *error) {
        @strongify(self);
        [self didSwitchTo:wanted error:error];
    }];
}

- (void)didSwitchTo:(NSArray<LWAirPlayReceiver *> *)wanted error:(NSError *)error {
    _failedOutput = _busyOutput;
    _busyOutput = nil;
    if (error) {
        _failure = [_player messageForAirPlayError:error requestedReceivers:wanted];
        let joins = [[wanted valueForKey:@"identifier"] containsObject:_failedOutput];
        _briefFailure = !joins ? NSLocalizedString(@"Still connected", @"Player, below a speaker that could not be switched off, at most 17 letters")
                      : error.code == LWAirPlayOutputErrorPairingRefused ? NSLocalizedString(@"Access denied", @"Player, below a speaker that refused, at most 17 letters")
                      : NSLocalizedString(@"No connection", @"Player, on its display");
    }
    [self follow];
}

- (NSString *)note {
    if (_failure) return _failure;
    switch (_search.state) {
        case LWAirPlaySearchDenied:
            return NSLocalizedString(@"AirPlay needs access to the local network. Allow “Local Network” for Playable in System Settings to see your speakers.", @"Player, beside the speakers");
        case LWAirPlaySearchFailed:
            return NSLocalizedString(@"Playable can't look for AirPlay speakers right now.", @"Player, beside the speakers");
        case LWAirPlaySearchEmpty:
            return self.chosen.count ? nil : NSLocalizedString(@"There is no AirPlay speaker around.", @"Player, beside the speakers");
        case LWAirPlaySearchIdle:
        case LWAirPlaySearchRunning:
        case LWAirPlaySearchFound:
            return nil;
    }
}

- (NSString *)briefNote {
    if (!self.note) return nil;
    if (_failure) return _briefFailure;
    switch (_search.state) {
        case LWAirPlaySearchDenied: return NSLocalizedString(@"No network access", @"Player, beside the speakers, at most 17 letters");
        case LWAirPlaySearchFailed: return NSLocalizedString(@"Search failed", @"Player, beside the speakers, at most 17 letters");
        default: return NSLocalizedString(@"No speakers found", @"Player, beside the speakers, at most 17 letters");
    }
}

- (BOOL)settingsHelp { return !_failure && _search.state == LWAirPlaySearchDenied; }

// MARK: - Volume

/// Takes over what somebody else changed, such as the menu bar or the speaker itself.
- (void)adoptLevels {
    // The Mac plays alone again, so the next speaker decides anew.
    if (self.chosen.count == 0 && !_busyOutput) _player.playsAlongSpeakers = NO;

    let known = [NSMutableDictionary<NSString *, NSNumber *> new];
    let unknown = [NSMutableSet<NSString *> new];
    if (_player.soundsHere) known[LWShelfThisMac] = @(_player.localVolume);
    for (LWAirPlayReceiver *speaker in self.chosen) {
        let reported = _player.airPlaySpeakerVolumes[speaker.identifier];
        let left = _levels[speaker.identifier];
        let isOurs = left && (!reported || [_unconfirmed containsObject:speaker.identifier] ||
                              fabsf(reported.floatValue - left.floatValue) < kRounding);
        known[speaker.identifier] = isOurs ? left : reported;
        if (!known[speaker.identifier]) [unknown addObject:speaker.identifier];
    }
    _unknown = unknown;
    if ([known isEqualToDictionary:_levels]) return;

    let isOtherChoice = ![[NSSet setWithArray:known.allKeys] isEqualToSet:[NSSet setWithArray:_levels.allKeys]];
    _levels = known;
    // Another choice of outputs turns nothing. Only from here on does this Mac follow them.
    if (isOtherChoice && !_player.soundsHere) [_shares removeObjectForKey:LWShelfThisMac];
    [self compareLevels];
    [self fitThisMac];
}

/// While this Mac is off, it follows the others in silence and in the same ratio, because the same number is loud on one
/// device and hardly heard on another. So it does not come back too loud, not even when the only speaker is lost.
- (void)fitThisMac {
    if (_player.soundsHere || !_levels.count) return;

    let loudest = self.level;
    if (!_shares[LWShelfThisMac]) {
        if (loudest > 0) _shares[LWShelfThisMac] = @(_player.localVolume / loudest);
        return;
    }
    let level = MIN(loudest * _shares[LWShelfThisMac].floatValue, 1);
    if (level == _player.localVolume) return;
    _player.localVolume = level;
    [self keepLevel:level];
}

/// Remembers the ratio of the volumes, except in silence, which has none.
- (void)compareLevels {
    let loudest = self.level;
    if (loudest <= 0) return;

    [_levels enumerateKeysAndObjectsUsingBlock:^(NSString *identifier, NSNumber *level, BOOL *stop) {
        self->_shares[identifier] = @(level.floatValue / loudest);
    }];
}

- (BOOL)knowsLevel { return _levels.count > 0; }

- (float)level { return [[_levels.allValues valueForKeyPath:@"@max.self"] floatValue]; }

- (void)setLevel:(float)level {
    let wanted = MIN(MAX(level, 0), 1);
    for (NSString *identifier in _levels.allKeys) {
        [self apply:wanted * (_shares[identifier] ?: @1).floatValue to:identifier];
    }
    [self fitThisMac];
    [self publish];
}

- (void)setLevel:(float)level ofOutput:(NSString *)identifier {
    // A fader that a hand has just let go still has to hear that its volume is unknown.
    if (!_levels[identifier]) return [self publish];

    [self apply:MIN(MAX(level, 0), 1) to:identifier];
    [self compareLevels];
    [self fitThisMac];
    [self publish];
}

- (void)apply:(float)level to:(NSString *)identifier {
    _levels[identifier] = @(level);
    if (![identifier isEqualToString:LWShelfThisMac]) {
        if (![_unconfirmed containsObject:identifier]) [self sendLevelTo:identifier];
        return;
    }

    _player.localVolume = level;
    [self keepLevel:level];
}

/// One request at a time for each speaker. What changes meanwhile follows with the next one.
- (void)sendLevelTo:(NSString *)identifier {
    let level = _levels[identifier];
    if (!level) return;

    [_unconfirmed addObject:identifier];
    @weakify(self);
    [_player setAirPlayVolume:level.floatValue forReceiverIdentifier:identifier completionHandler:^(NSError *error) {
        @strongify(self);
        if (!self) return;
        if (error) LWLogError(@"the AirPlay volume could not be changed: %@", error.localizedDescription);
        [self->_unconfirmed removeObject:identifier];
        // A newer volume follows even if this one failed.
        if (![self->_levels[identifier] ?: level isEqualToNumber:level]) return [self sendLevelTo:identifier];
        if (!error) return;
        // What the speaker did not take gives way to what it said last. It says nothing now, because nothing changed there.
        [self->_levels removeObjectForKey:identifier];
        [self follow];
    }];
}

// MARK: - Keeping the volume of this Mac

- (void)keepLevel:(float)level {
    if (_defaults.volumeLevelPersistenceBehaviour == LWPlayerVolumeLevelPersistenceBehaviourGlobal) _defaults.playerVolume = level;
    else if (_player.currentChannel) [_defaults setPlayerVolume:level forChannelId:_player.currentChannel.channelId];
}

- (void)podcastDidStart:(NSNotification *)note {
    LWChannel *channel = note.userInfo[kUserInfoPlayingChannelKey];
    if (channel != _player.currentChannel || _defaults.volumeLevelPersistenceBehaviour != LWPlayerVolumeLevelPersistenceBehaviourPerChannel) return;
    // Whoever listens elsewhere keeps the volume of this moment.
    if (!_player.soundsHere) return;

    _player.localVolume = [_defaults playerVolumeForChannelId:channel.channelId];
    [self follow];
}

@end
