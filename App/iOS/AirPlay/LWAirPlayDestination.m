#import "LWAirPlayDestination.h"
#import "LWAirPlayBrowser.h"
#import "LWAirPlayOutput.h"
#import "LWAirPlayReceiver.h"
#import "NSUserDefaults+Playback.h"

NSNotificationName const LWAirPlayDestinationDidChangeNotification = @"LWAirPlayDestinationDidChangeNotification";

/// Speakers usually answer within a second. After this time an empty list is worth a message.
static const NSTimeInterval LWSearchPatience = 6;
/// Speaker levels stay apart from the local ones, which use `PlayerVolume`.
static NSString *const LWSpeakerVolumeKey = @"AirPlayVolume";
/// Stands for the whole group where levels are kept by speaker identifier.
static NSString *const LWGroupKey = @"";

/// The confirmed output and a connection being set up are separate, so a refusal changes nothing audible.
@interface LWAirPlayDestination ()
/// Volume preference and saved speaker levels.
@property (nonatomic, strong) NSUserDefaults *defaults;
/// Exists only while the sheet is open.
@property (nonatomic, strong, nullable) LWAirPlayBrowser *browser;
/// Turns a silent search into a message.
@property (nonatomic, strong, nullable) NSTimer *patience;
/// Latest set reported by the current search.
@property (nonatomic, copy) NSArray<LWAirPlayReceiver *> *found;
/// Carries the sound. Absent while this iPhone plays.
@property (nonatomic, strong, nullable) LWAirPlayOutput *output;
/// Still pairing or taking its saved level. Never receives audio.
@property (nonatomic, strong, nullable) LWAirPlayOutput *candidate;
@property (nonatomic, copy) NSArray<LWAirPlayReceiver *> *selected;
@property (nonatomic, strong, nullable) LWAirPlayReceiver *pending;
@property (nonatomic) LWAirPlaySearch search;
/// Podcast whose levels are in force. Initially `nil`.
@property (nonatomic, copy, nullable) NSString *channelId;
/// The newest level per speaker that has not been sent.
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSNumber *> *queued;
/// Speakers with a level on its way.
@property (nonatomic, strong) NSMutableSet<NSString *> *writing;
@end

@implementation LWAirPlayDestination

- (instancetype)initWithDefaults:(NSUserDefaults *)defaults {
    self = [super init];
    if (!self) return nil;
    _defaults = defaults;
    _found = @[];
    _selected = @[];
    _queued = NSMutableDictionary.new;
    _writing = NSMutableSet.new;
    return self;
}

- (void)dealloc {
    [_patience invalidate];
    [_browser stop];
    [_candidate close];
    [_output close];
}

- (LWAirPlayBrowser *)makeBrowser { return LWAirPlayBrowser.new; }

- (LWAirPlayOutput *)makeOutputForReceiver:(LWAirPlayReceiver *)receiver {
    /// Speakers show this name as the source.
    NSString *name = [NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleName"];
    return [[LWAirPlayOutput alloc] initWithReceiver:receiver senderName:name ?: @"Playable"];
}

- (void)publish {
    [NSNotificationCenter.defaultCenter postNotificationName:LWAirPlayDestinationDidChangeNotification object:self];
}

/// Move the audio before any view reads the new state.
- (void)publishRoute {
    if (self.routeChanged) self.routeChanged();
    [self publish];
}

/**
 Leave the state consistent before the sheet presents an alert.
 @param failure Reason for the message.
 @param names Affected speakers.
 */
- (void)reportFailure:(LWAirPlayFailure)failure names:(NSArray<NSString *> *)names {
    if (self.failureHandler) self.failureHandler(failure, [NSListFormatter localizedStringByJoiningStrings:names]);
}

- (BOOL)isActive { return self.output != nil; }

// MARK: - Search

- (NSArray<LWAirPlayReceiver *> *)receivers {
    NSMutableArray<LWAirPlayReceiver *> *all = [self.found mutableCopy];
    for (LWAirPlayReceiver *receiver in self.selected) if (![all containsObject:receiver]) [all addObject:receiver];
    if (self.pending && ![all containsObject:self.pending]) [all addObject:self.pending];
    return [all sortedArrayUsingComparator:^(LWAirPlayReceiver *left, LWAirPlayReceiver *right) {
        /// Two speakers can share a name. The identifier keeps their rows from trading places.
        NSComparisonResult order = [left.name localizedStandardCompare:right.name];
        return order == NSOrderedSame ? [left.identifier compare:right.identifier] : order;
    }];
}

- (NSString *)productNameForReceiver:(LWAirPlayReceiver *)receiver {
    return [receiver productNameFromResolvedNames:self.browser.productNames];
}

- (void)startDiscovery {
    if (self.browser && self.search != LWAirPlaySearchDenied && self.search != LWAirPlaySearchFailed) return;
    [self endSearch];
    LWAirPlayBrowser *browser = [self makeBrowser];
    self.browser = browser;
    self.search = LWAirPlaySearchRunning;
    /// The browser owns this block. A report from an earlier search must not reach a later one.
    __weak typeof(self) weakSelf = self;
    __weak LWAirPlayBrowser *weakBrowser = browser;
    browser.receiversChangedHandler = ^(NSArray<LWAirPlayReceiver *> *receivers) {
        LWAirPlayBrowser *source = weakBrowser;
        if (source && weakSelf.browser == source) [weakSelf adoptFound:receivers];
    };
    self.patience = [NSTimer scheduledTimerWithTimeInterval:LWSearchPatience repeats:NO block:^(NSTimer *timer) {
        [weakSelf searchStayedEmpty];
    }];
    [browser start];
    if (browser.problem != LWAirPlayBrowserProblemNone) [self adoptFound:@[]];
    else [self publish];
}

- (void)stopDiscovery {
    if (!self.browser) return;
    [self endSearch];
    [self publish];
}

/// Release the browser first. Its last report has nobody to go to.
- (void)endSearch {
    [self.patience invalidate];
    self.patience = nil;
    self.browser.receiversChangedHandler = nil;
    [self.browser stop];
    self.browser = nil;
    self.found = @[];
    self.search = LWAirPlaySearchIdle;
}

/**
 A search can be refused after it has started, so every report carries the reason along.
 @param receivers Complete set of visible speakers.
 */
- (void)adoptFound:(NSArray<LWAirPlayReceiver *> *)receivers {
    self.found = receivers;
    if (self.browser.problem == LWAirPlayBrowserProblemDenied) self.search = LWAirPlaySearchDenied;
    else if (self.browser.problem == LWAirPlayBrowserProblemFailed) self.search = LWAirPlaySearchFailed;
    else if (receivers.count) self.search = LWAirPlaySearchFound;
    else self.search = self.patience ? LWAirPlaySearchRunning : LWAirPlaySearchEmpty;
    if (self.search != LWAirPlaySearchRunning) {
        [self.patience invalidate];
        self.patience = nil;
    }
    [self publish];
}

- (void)searchStayedEmpty {
    self.patience = nil;
    if (self.search != LWAirPlaySearchRunning) return;
    self.search = LWAirPlaySearchEmpty;
    [self publish];
}

// MARK: - Destination

- (void)toggleReceiver:(LWAirPlayReceiver *)receiver {
    if (self.pending) return;
    if ([self.selected containsObject:receiver]) {
        if (self.selected.count == 1) [self returnToPhone];
        else [self removeReceiver:receiver];
    } else if (self.output) {
        [self addReceiver:receiver];
    } else {
        [self connectReceiver:receiver];
    }
}

- (void)returnToPhone {
    LWAirPlayOutput *output = self.output, *candidate = self.candidate;
    if (!output && !candidate) return;
    self.output = nil;
    self.candidate = nil;
    self.pending = nil;
    self.selected = @[];
    [self.queued removeAllObjects];
    [self.writing removeAllObjects];
    if (output) [self publishRoute];
    else [self publish];
    [candidate close];
    [output close];
}

/**
 Pair and restore the saved level before the first sound, while the current destination plays on.
 @param receiver First speaker of a new group.
 */
- (void)connectReceiver:(LWAirPlayReceiver *)receiver {
    LWAirPlayOutput *output = [self makeOutputForReceiver:receiver];
    self.candidate = output;
    self.pending = receiver;
    [self observeOutput:output];
    [self publish];
    __weak typeof(self) weakSelf = self;
    __weak LWAirPlayOutput *weakOutput = output;
    [output openWithCompletionHandler:^(NSError *error) {
        LWAirPlayDestination *destination = weakSelf;
        LWAirPlayOutput *output = weakOutput;
        /// Returning to this iPhone has already closed an abandoned connection.
        if (!output || destination.candidate != output) return;
        if (error) {
            [destination abandonCandidateWithFailure:[destination failureForError:error receiver:receiver]];
            return;
        }
        NSString *scope = destination.scope;
        [destination restoreReceivers:@[receiver] output:output completion:^{
            LWAirPlayDestination *destination = weakSelf;
            LWAirPlayOutput *output = weakOutput;
            if (!output || destination.candidate != output) return;
            destination.candidate = nil;
            destination.pending = nil;
            destination.output = output;
            destination.selected = @[receiver];
            [destination publishRoute];
            /// The listener can change the podcast during the last round trip.
            if (scope != destination.scope && ![scope isEqual:destination.scope]) [destination restoreSelection];
        }];
    }];
}

/// The output owns these blocks, so neither may keep it or the destination alive.
- (void)observeOutput:(LWAirPlayOutput *)output {
    __weak typeof(self) weakSelf = self;
    __weak LWAirPlayOutput *weakOutput = output;
    output.endedHandler = ^{ [weakSelf outputEnded:weakOutput]; };
    output.receiverLostHandler = ^(NSString *identifier) { [weakSelf output:weakOutput lostIdentifier:identifier]; };
    output.volumeChangedHandler = ^(NSDictionary<NSString *, NSNumber *> *volumes, NSNumber *group) {
        LWAirPlayOutput *source = weakOutput;
        if (source && weakSelf.output == source) [weakSelf publish];
    };
}

- (void)addReceiver:(LWAirPlayReceiver *)receiver {
    LWAirPlayOutput *output = self.output;
    self.pending = receiver;
    [self publish];
    __weak typeof(self) weakSelf = self;
    __weak LWAirPlayOutput *weakOutput = output;
    [output addReceiver:receiver completionHandler:^(NSError *error) {
        LWAirPlayDestination *destination = weakSelf;
        LWAirPlayOutput *output = weakOutput;
        if (!output || destination.output != output) return;
        destination.pending = nil;
        if (!error) {
            destination.selected = [destination.selected arrayByAddingObject:receiver];
            [destination restoreReceivers:@[receiver] output:output completion:^{ [weakSelf publish]; }];
        }
        [destination publish];
        if (error) [destination reportFailure:[destination failureForError:error receiver:receiver] names:@[receiver.name]];
    }];
}

- (void)removeReceiver:(LWAirPlayReceiver *)receiver {
    LWAirPlayOutput *output = self.output;
    self.pending = receiver;
    [self publish];
    __weak typeof(self) weakSelf = self;
    [output removeReceiver:receiver completionHandler:^(NSError *error) {
        LWAirPlayDestination *destination = weakSelf;
        if (!destination || destination.output != output) return;
        destination.pending = nil;
        if (!error) destination.selected = [destination selectedWithoutIdentifier:receiver.identifier];
        /// The other members can drop out while this one is being removed.
        if (!destination.selected.count) {
            [destination returnToPhone];
            return;
        }
        [destination publish];
        if (error) [destination reportFailure:LWAirPlayFailureRemoval names:@[receiver.name]];
    }];
}

- (NSArray<LWAirPlayReceiver *> *)selectedWithoutIdentifier:(NSString *)identifier {
    return [self.selected filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(LWAirPlayReceiver *receiver, NSDictionary *bindings) {
        return ![receiver.identifier isEqualToString:identifier];
    }]];
}

/// A refusal names the setting behind it as far as the kind of device tells.
- (LWAirPlayFailure)failureForError:(NSError *)error receiver:(LWAirPlayReceiver *)receiver {
    BOOL refused = [error.domain isEqualToString:LWAirPlayOutputErrorDomain] && error.code == LWAirPlayOutputErrorPairingRefused;
    if (!refused) return LWAirPlayFailureConnection;
    switch (receiver.accessControl) {
        case LWAirPlayAccessControlMac:     return LWAirPlayFailureRejectedByMac;
        case LWAirPlayAccessControlHome:    return LWAirPlayFailureRejectedByHome;
        case LWAirPlayAccessControlUnknown: return LWAirPlayFailureRejected;
    }
}

/// Only the attempt disappears. Whatever played before still plays.
- (void)abandonCandidateWithFailure:(LWAirPlayFailure)failure {
    LWAirPlayOutput *candidate = self.candidate;
    NSString *name = self.pending.name;
    self.candidate = nil;
    self.pending = nil;
    [candidate close];
    [self publish];
    [self reportFailure:failure names:@[name]];
}

/// The sender can report the same end twice. The first report has already cleared the output.
- (void)outputEnded:(LWAirPlayOutput *)output {
    if (!output) return;
    if (output == self.candidate) {
        [self abandonCandidateWithFailure:LWAirPlayFailureConnection];
    } else if (output == self.output) {
        NSArray<NSString *> *names = [self.selected valueForKey:@"name"];
        [self returnToPhone];
        [self reportFailure:LWAirPlayFailureLost names:names];
    }
}

- (void)output:(LWAirPlayOutput *)output lostIdentifier:(NSString *)identifier {
    if (!output) return;
    if (output == self.candidate) {
        [self outputEnded:output];
        return;
    }
    if (output != self.output) return;
    NSArray<LWAirPlayReceiver *> *remaining = [self selectedWithoutIdentifier:identifier];
    if (remaining.count == self.selected.count) return;
    if (!remaining.count) {
        [self outputEnded:output];
        return;
    }
    NSMutableArray<LWAirPlayReceiver *> *lost = [self.selected mutableCopy];
    [lost removeObjectsInArray:remaining];
    self.selected = remaining;
    [self.queued removeObjectForKey:identifier];
    [self publish];
    [self reportFailure:LWAirPlayFailureLost names:[lost valueForKey:@"name"]];
}

// MARK: - Volume

- (NSNumber *)volumeForIdentifier:(NSString *)identifier {
    return identifier ? self.output.speakerVolumes[identifier] : self.output.groupVolume;
}

- (BOOL)isAdjustingIdentifier:(NSString *)identifier {
    NSString *key = identifier ?: LWGroupKey;
    return self.queued[key] || [self.writing containsObject:key];
}

- (void)setVolume:(float)volume forIdentifier:(NSString *)identifier {
    if (!isfinite(volume) || ![self volumeForIdentifier:identifier]) return;
    self.queued[identifier ?: LWGroupKey] = @(MIN(MAX(volume, 0), 1));
    [self sendQueuedVolumeForKey:identifier ?: LWGroupKey];
}

/**
 A drag produces levels faster than a speaker confirms them. Send one at a time and skip to the newest.
 @param key Speaker identifier or `LWGroupKey`.
 */
- (void)sendQueuedVolumeForKey:(NSString *)key {
    NSNumber *level = self.queued[key];
    if (!level || [self.writing containsObject:key]) return;
    [self.queued removeObjectForKey:key];
    [self.writing addObject:key];
    LWAirPlayOutput *output = self.output;
    NSString *identifier = key.length ? key : nil;
    /// A confirmation can arrive after a change of podcast and still belongs to the previous one.
    NSString *scope = self.scope;
    __weak typeof(self) weakSelf = self;
    [output setVolume:level.floatValue forReceiverIdentifier:identifier completionHandler:^(NSError *error) {
        LWAirPlayDestination *destination = weakSelf;
        if (!destination || destination.output != output) return;
        [destination.writing removeObject:key];
        if (!error) [destination saveLevelsForIdentifier:identifier requested:level scope:scope];
        if (destination.queued[key]) [destination sendQueuedVolumeForKey:key];
        else [destination publish];
    }];
}

/// The same preference that governs the local volume. Absent before the first podcast.
- (NSString *)scope {
    if (self.defaults.volumeLevelPersistenceBehaviour == LWPlayerVolumeLevelPersistenceBehaviourGlobal) return LWSpeakerVolumeKey;
    return self.channelId ? [@[LWSpeakerVolumeKey, self.channelId] componentsJoinedByString:@"."] : nil;
}

- (NSString *)keyForIdentifier:(NSString *)identifier scope:(NSString *)scope {
    return [@[scope, identifier] componentsJoinedByString:@"."];
}

/**
 Moving the group changes every member, so each one's own confirmed level is saved.
 @param identifier Speaker, or `nil` for all members.
 @param requested Stands in for a single speaker that accepted without reporting a level.
 @param scope Preference scope at the time of the request.
 */
- (void)saveLevelsForIdentifier:(NSString *)identifier requested:(NSNumber *)requested scope:(NSString *)scope {
    if (!scope) return;
    for (NSString *member in identifier ? @[identifier] : [self.selected valueForKey:@"identifier"]) {
        NSNumber *level = self.output.speakerVolumes[member] ?: (identifier ? requested : nil);
        if (level) [self.defaults setFloat:level.floatValue forKey:[self keyForIdentifier:member scope:scope]];
    }
}

/**
 Send saved levels only. A speaker without one keeps the level it has.
 @param receivers Speakers to restore.
 @param output Connection that carries them, confirmed or not.
 @param completion Called once every speaker has answered. A refusal is no reason to withhold the sound.
 */
- (void)restoreReceivers:(NSArray<LWAirPlayReceiver *> *)receivers output:(LWAirPlayOutput *)output completion:(dispatch_block_t)completion {
    NSString *scope = self.scope;
    dispatch_group_t answers = dispatch_group_create();
    BOOL waiting = NO;
    for (LWAirPlayReceiver *receiver in scope ? receivers : @[]) {
        NSNumber *level = [self.defaults objectForKey:[self keyForIdentifier:receiver.identifier scope:scope]];
        if (![level isKindOfClass:NSNumber.class]) continue;
        waiting = YES;
        dispatch_group_enter(answers);
        [output setVolume:level.floatValue forReceiverIdentifier:receiver.identifier completionHandler:^(NSError *error) {
            dispatch_group_leave(answers);
        }];
    }
    if (waiting) dispatch_group_notify(answers, dispatch_get_main_queue(), completion);
    else completion();
}

- (void)restoreSelection {
    __weak typeof(self) weakSelf = self;
    [self restoreReceivers:self.selected output:self.output completion:^{ [weakSelf publish]; }];
}

- (void)adoptChannel:(NSString *)channelId {
    if ([self.channelId isEqualToString:channelId]) return;
    self.channelId = channelId;
    /// A level still waiting was meant for the previous podcast.
    [self.queued removeAllObjects];
    if (self.output && self.defaults.volumeLevelPersistenceBehaviour == LWPlayerVolumeLevelPersistenceBehaviourPerChannel) {
        [self restoreSelection];
    }
}

// MARK: - Audio

- (void (^)(AVAudioPCMBuffer *))audioHandler {
    /// The audio thread keeps its own reference, so a change of destination never leaves it a dead one.
    LWAirPlayOutput *output = self.output;
    return output ? ^(AVAudioPCMBuffer *buffer) { [output writeBuffer:buffer]; } : nil;
}

- (void)discardHeldAudio { [self.output discardHeldAudio]; }

@end
