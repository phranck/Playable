#import "LWPlaybackAudioSession_Private.h"
#import <stdatomic.h>

/**
 Serialize blocking system calls across Stop, replacement and teardown of the process-wide session.
 @returns The single worker queue for audio session mutations. It never waits for the main thread.
 */
static dispatch_queue_t LWAudioSessionQueue(void) {
    /// A replacement owner must wait for the preceding owner's release.
    static dispatch_queue_t queue;
    /// The first playback request creates the worker.
    static dispatch_once_t once;
    dispatch_once(&once, ^{ queue = dispatch_queue_create("Playable.AudioSession", DISPATCH_QUEUE_SERIAL); });
    return queue;
}

/**
 Preserve the system error even if the operation failed during configuration.
 @param error Error supplied by the session, possibly absent on a failed operation.
 @returns A nonempty failure so a missing error cannot authorize playback.
 */
static NSError *LWAudioFailure(NSError *error) {
    return error ?: [NSError errorWithDomain:NSOSStatusErrorDomain code:AVAudioSessionErrorCodeUnspecified userInfo:nil];
}

/// One activation owns only its own callbacks. The worker can finish after the player disappears.
@interface LWAudioActivation : NSObject
/// Set on the posting thread before a loss can race a queued success. Initially false.
@property (atomic) BOOL revoked;
/// Only a successful activation requires release. A system interruption relinquishes it immediately.
@property (atomic) BOOL owned;
/// A disconnect or reset invalidates even a recommendation already waiting for route inspection.
@property (atomic) BOOL lostOutput;
/// True while the current request awaits activation or owns a ready session. Initially false.
@property (nonatomic) BOOL requested;
/// Main thread only. A failed release can leave ownership without a successful new configuration.
@property (nonatomic) BOOL ready;
/// Main thread only. The first recommendation waits here while the output is uncertain.
@property (nonatomic, strong) NSNumber *recommendation;
@end
@implementation LWAudioActivation {
    /// Starts at zero. Overlapping notifications must all finish before a start can proceed.
    atomic_uint _routeChecks;
}

/// Reserve the route before reading either the previous ports or the current device.
- (void)beginRouteCheck { atomic_fetch_add(&_routeChecks, 1); }

/// Publish any loss before dropping the reservation so a concurrent success cannot slip through.
- (void)endRouteCheck { atomic_fetch_sub(&_routeChecks, 1); }

/// Returns whether a notification is still comparing routes. The main thread never waits for it.
- (BOOL)isCheckingRoute { return atomic_load(&_routeChecks) != 0; }

/**
 Configure the output-only session on the worker. Cancellation can arrive during any system call.
 @param device Session reserved for the player.
 @param deferred Set to true if a route check begins during setup. The caller initializes it to false.
 @returns The first failure, or `nil` for success, deferral or a revoked request.
 */
- (NSError *)activate:(id<LWPlaybackAudioDevice>)device deferred:(BOOL *)deferred {
    /// The default mode leaves short spoken prompts under the system's normal routing policy.
    NSError *error = nil;
    if (self.revoked) return nil;
    if (![device setCategory:AVAudioSessionCategoryPlayback mode:AVAudioSessionModeDefault
          routeSharingPolicy:AVAudioSessionRouteSharingPolicyLongFormAudio options:0 error:&error]) return LWAudioFailure(error);
    if (self.revoked) return nil;
    if (![device setPrefersInterruptionOnRouteDisconnect:YES error:&error]) return LWAudioFailure(error);
    /// A check can begin after dispatch. Acquiring the session could silence another app.
    if ([self isCheckingRoute]) {
        *deferred = YES;
        return nil;
    }
    if (self.revoked) return nil;
    if (![device setActive:YES withOptions:0 error:&error]) return LWAudioFailure(error);
    self.owned = YES;
    return nil;
}

/**
 Release an acquired session after I/O stops. A failed release remains retryable on the next Stop.
 @param device The same session that performed activation.
 @returns The release error, including a busy error even when the system has already deactivated.
 */
- (NSError *)deactivate:(id<LWPlaybackAudioDevice>)device {
    if (!self.owned) return nil;
    /// iOS 18 reports running I/O as busy even though it deactivates the session.
    NSError *error = nil;
    BOOL success = [device setActive:NO withOptions:AVAudioSessionSetActiveOptionNotifyOthersOnDeactivation error:&error];
    if (success || error.code == AVAudioSessionErrorCodeIsBusy || error.code == AVAudioSessionErrorCodeSessionNotActive) self.owned = NO;
    return success ? nil : LWAudioFailure(error);
}
@end

/**
 Distinguish loss of a routed output from an input-only change. Missing route details cannot prove privacy.
 @param info System route change payload.
 @param device Session whose current outputs can still include the previous device.
 @returns Whether pending and playing audio must be halted.
 */
static BOOL LWLostAudioOutput(NSDictionary *info, id<LWPlaybackAudioDevice> device) {
    /// Connecting a device or overriding a route does not withdraw playback intent.
    NSNumber *reason = info[AVAudioSessionRouteChangeReasonKey];
    if (![reason isKindOfClass:NSNumber.class]) return NO;
    if (reason.unsignedIntegerValue == AVAudioSessionRouteChangeReasonNoSuitableRouteForCategory) return YES;
    if (reason.unsignedIntegerValue != AVAudioSessionRouteChangeReasonOldDeviceUnavailable) return NO;
    /// Compare port identities, including wireless headphones that share the same port type.
    AVAudioSessionRouteDescription *previous = info[AVAudioSessionRouteChangePreviousRouteKey];
    if (![previous respondsToSelector:@selector(outputs)] || !previous.outputs.count) return YES;
    /// An empty current route cannot safely render a pending stream.
    NSArray<AVAudioSessionPortDescription *> *outputs = device.currentRoute.outputs;
    if (!outputs.count) return YES;
    for (AVAudioSessionPortDescription *old in previous.outputs) {
        /// An input may disappear while every output stays connected.
        BOOL retained = NO;
        for (AVAudioSessionPortDescription *current in outputs) {
            if ([old.UID isEqual:current.UID]) {
                retained = YES;
                break;
            }
        }
        if (!retained) return YES;
    }
    return NO;
}

/// All state except the activation's atomic flags belongs to the main thread.
@implementation LWPlaybackAudioSession {
    /// Lazily acquired on first use, or a fixture supplied at initialization.
    id<LWPlaybackAudioDevice> _device;
    /// Source of notifications for this device alone.
    NSNotificationCenter *_center;
    /// Tokens exist only while this attempt can receive events.
    NSMutableArray<id<NSObject>> *_observers;
    /// A playlist can retire an activation while keeping the same route observers. Starts at zero.
    NSUInteger _activationGeneration;
    /// The observed playback lifetime, initially absent and discarded immediately on Stop.
    LWAudioActivation *_attempt;
    /// Retains only the last release state so another Stop can retry a failed deactivation.
    LWAudioActivation *_retiring;
    /// Set only between an interruption and its first recommendation.
    BOOL _awaitingRecommendation;
    /// Only the latest selection can claim a pending activation.
    LWPlaybackAudioCompletion _pending;
    /// Receives loss and advisory events without owning the player.
    LWPlaybackAudioEventHandler _handler;
}

- (instancetype)initWithEventHandler:(LWPlaybackAudioEventHandler)handler {
    return [self initWithDevice:nil center:NSNotificationCenter.defaultCenter eventHandler:handler];
}

- (instancetype)initWithDevice:(id<LWPlaybackAudioDevice>)device center:(NSNotificationCenter *)center
                  eventHandler:(LWPlaybackAudioEventHandler)handler {
    self = [super init];
    if (!self) return nil;
    _device = device;
    _center = center;
    _handler = [handler copy];
    _observers = NSMutableArray.new;
    return self;
}

/// The queued release retains the device and activation only.
- (void)dealloc {
    [self stopWithCompletion:nil];
}

/**
 Deliver a start or advice only after the last route check. An explicit request during an
 interruption supersedes any recommendation and needs its own activation.
 @param attempt The original observer's identity. Stop and replacement discard its queued work.
 */
- (void)resolvePlaybackForAttempt:(LWAudioActivation *)attempt {
    if (_attempt != attempt || [attempt isCheckingRoute] || attempt.lostOutput) return;
    /// Take the latest request before calling back into a player that may stop or switch channels.
    LWPlaybackAudioCompletion ready = _pending;
    if (_awaitingRecommendation) {
        if (!ready && !attempt.recommendation) return;
        [self stopWithCompletion:nil];
        if (ready) [self activateForPlayback:ready];
        else _handler(attempt.recommendation.unsignedIntegerValue);
    } else if (ready && !attempt.revoked && !attempt.requested) {
        [self beginActivation:attempt];
    } else if (ready && attempt.ready && !attempt.revoked) {
        _pending = nil;
        ready(nil);
    }
}

- (void)monitorPendingPlayback {
    if (_attempt) return;
    if (!_device) _device = (id<LWPlaybackAudioDevice>)AVAudioSession.sharedInstance;
    _attempt = LWAudioActivation.new;
    [self observeAttempt:_attempt];
}

- (void)releaseForPendingPlayback {
    _pending = nil;
    if (!_attempt.requested) return;
    /// The worker can still be inside `setActive:`. Its result belongs to the displaced start.
    /// Queue release behind it and retain the same observers for the replacement's route checks.
    _activationGeneration++;
    _attempt.ready = NO;
    _attempt.requested = NO;
    _retiring = _attempt;
    [self releaseActivation:_retiring completion:nil];
}

- (void)activateForPlayback:(LWPlaybackAudioCompletion)completion {
    [self monitorPendingPlayback];
    _pending = [completion copy];
    [self resolvePlaybackForAttempt:_attempt];
}

/**
 Queue one acquisition after the current route checks have finished.
 @param attempt The observed playback request that can still be canceled while the worker runs.
 */
- (void)beginActivation:(LWAudioActivation *)attempt {
    attempt.requested = YES;
    /// A replacement may share the observer identity even after queuing a fresh activation.
    NSUInteger generation = _activationGeneration;
    /// A failed Stop can leave an outstanding release obligation even if the next setup fails.
    LWAudioActivation *previous = _retiring;
    _retiring = nil;
    /// Neither the worker nor a queued success should keep the player adapter alive.
    __weak LWPlaybackAudioSession *weakOwner = self;
    /// No main-thread state is read from the worker.
    id<LWPlaybackAudioDevice> device = _device;
    dispatch_async(LWAudioSessionQueue(), ^{
        /// The preceding release has finished on this queue. Only a failed release leaves ownership.
        if (previous != attempt && previous.owned) attempt.owned = YES;
        /// A route change during configuration leaves the latest request pending on the main thread.
        BOOL deferred = NO;
        /// Stop queues release behind this call even when activation has already started.
        NSError *error = [attempt activate:device deferred:&deferred];
        dispatch_async(dispatch_get_main_queue(), ^{
            /// Neither success nor failure can settle a replacement that shares these observers.
            LWPlaybackAudioSession *owner = weakOwner;
            if (!owner || owner->_attempt != attempt || owner->_activationGeneration != generation || attempt.revoked) return;
            if (error) {
                /// A failed configuration cannot authorize playback, even after an input-only change.
                LWPlaybackAudioCompletion failed = owner->_pending;
                [owner stopWithCompletion:nil];
                failed(error);
                return;
            }
            if (deferred) {
                /// Preserve any inherited release obligation while waiting for the last route check.
                owner->_retiring = attempt;
                attempt.requested = NO;
            } else {
                attempt.ready = YES;
            }
            [owner resolvePlaybackForAttempt:attempt];
        });
    });
}

- (void)stopWithCompletion:(LWPlaybackAudioCompletion)completion {
    _attempt.revoked = YES;
    for (id token in _observers) [_center removeObserver:token];
    [_observers removeAllObjects];
    _pending = nil;
    _awaitingRecommendation = NO;
    if (_attempt.requested) _retiring = _attempt;
    _attempt = nil;
    [self releaseActivation:_retiring completion:completion];
}

/**
 Queue release behind activation, including when a system interruption cancels a pending start.
 @param retiring Attempt whose successful activation needs balancing, or `nil` while idle.
 @param completion Optional main-thread recipient of the original deactivation error.
 */
- (void)releaseActivation:(LWAudioActivation *)retiring completion:(LWPlaybackAudioCompletion)completion {
    if (!retiring) {
        if (completion) completion(nil);
        return;
    }
    /// A later activation cannot overtake the release of this device.
    id<LWPlaybackAudioDevice> device = _device;
    dispatch_async(LWAudioSessionQueue(), ^{
        /// The caller can report a failed release even if the adapter has been discarded.
        NSError *error = [retiring deactivate:device];
        if (completion) dispatch_async(dispatch_get_main_queue(), ^{ completion(error); });
    });
}

/**
 Deliver a loss before releasing the session so the player can stop its engine first.
 @param event System event mapped from the current device.
 @param attempt Activation that installed the observer. Stop invalidates its queued events.
 */
- (void)receiveEvent:(LWPlaybackAudioEvent)event attempt:(LWAudioActivation *)attempt {
    if (_attempt != attempt) return;
    if (event == LWPlaybackAudioOutputLost || event == LWPlaybackAudioMediaServicesReset) {
        _pending = nil;
        _awaitingRecommendation = NO;
        _handler(event);
        if (_attempt == attempt) [self stopWithCompletion:nil];
    } else if (event == LWPlaybackAudioInterrupted) {
        if (_awaitingRecommendation || attempt.lostOutput) return;
        /// The system releases active audio, but an in-flight activation could still succeed later.
        if (_pending) [self releaseActivation:attempt completion:nil];
        _pending = nil;
        _awaitingRecommendation = YES;
        _handler(event);
    } else if (_awaitingRecommendation && !attempt.recommendation) {
        attempt.recommendation = @(event);
        [self resolvePlaybackForAttempt:attempt];
    }
}

/**
 Observe one playback lifetime. Revocation happens on the posting thread before any main-queue hop.
 @param attempt Identity shared by the activation and its notification registrations.
 */
- (void)observeAttempt:(LWAudioActivation *)attempt {
    /// Notification delivery can outlive removal of a registration.
    __weak LWPlaybackAudioSession *weakOwner = self;
    /// All system versions share the same cancellation and delivery order.
    LWPlaybackAudioEventHandler deliver = ^(LWPlaybackAudioEvent event) {
        if (event == LWPlaybackAudioOutputLost || event == LWPlaybackAudioMediaServicesReset) attempt.lostOutput = YES;
        if (attempt.lostOutput || event == LWPlaybackAudioInterrupted) attempt.revoked = YES;
        /// Route changes can originate on a secondary thread.
        dispatch_block_t notify = ^{ [weakOwner receiveEvent:event attempt:attempt]; };
        if (NSThread.isMainThread) notify();
        else dispatch_async(dispatch_get_main_queue(), notify);
    };
    /// A disconnect can be reported by both the route and interruption observers.
    void (^interrupt)(AVAudioSessionInterruptionReason) = ^(AVAudioSessionInterruptionReason reason) {
        attempt.owned = NO;
        deliver(reason == AVAudioSessionInterruptionReasonRouteDisconnected ? LWPlaybackAudioOutputLost : LWPlaybackAudioInterrupted);
    };
    /// Observe only the injected sender, including while the worker is preparing the session.
    id<LWPlaybackAudioDevice> device = _device;
    [_observers addObject:[_center addObserverForName:AVAudioSessionRouteChangeNotification object:device queue:nil usingBlock:^(NSNotification *note) {
        [attempt beginRouteCheck];
        /// Record loss before finishing the check. A retained output can unblock a waiting start.
        BOOL lost = LWLostAudioOutput(note.userInfo, device);
        if (lost) deliver(LWPlaybackAudioOutputLost);
        [attempt endRouteCheck];
        if (!lost) dispatch_async(dispatch_get_main_queue(), ^{ [weakOwner resolvePlaybackForAttempt:attempt]; });
    }]];
    [_observers addObject:[_center addObserverForName:AVAudioSessionMediaServicesWereResetNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
        /// A server reset invalidates the old session even when the notification has no sender.
        if (note.object && note.object != device) return;
        attempt.owned = NO;
        deliver(LWPlaybackAudioMediaServicesReset);
    }]];
    if (@available(iOS 27.0, *)) {
        [_observers addObject:[_center addObserverForName:AVAudioSessionDidBecomeInactiveNotification object:device queue:nil usingBlock:^(NSNotification *note) {
            /// An app-requested deactivation can arrive after a new activation.
            AVAudioSessionDeactivationContext *context = note.userInfo[AVAudioSessionDeactivationContextKey];
            if (context.source == AVAudioSessionDeactivationSourceSystem) interrupt(context.interruptionContext.reason);
        }]];
        [_observers addObject:[_center addObserverForName:AVAudioSessionResumptionRecommendationNotification object:device queue:nil usingBlock:^(NSNotification *note) {
            /// A recommendation without a matching interruption has no authority.
            AVAudioSessionResumptionContext *context = note.userInfo[AVAudioSessionResumptionContextKey];
            if (!context) return;
            deliver(context.recommendation == AVAudioSessionResumptionRecommendationShouldResume ? LWPlaybackAudioResumeSuggested : LWPlaybackAudioResumeNotSuggested);
        }]];
    } else {
        [_observers addObject:[_center addObserverForName:AVAudioSessionInterruptionNotification object:device queue:nil usingBlock:^(NSNotification *note) {
            /// A missing type must not look like the zero-valued end event.
            NSNumber *type = note.userInfo[AVAudioSessionInterruptionTypeKey];
            if (![type isKindOfClass:NSNumber.class]) return;
            if (type.unsignedIntegerValue == AVAudioSessionInterruptionTypeBegan) {
                interrupt([note.userInfo[AVAudioSessionInterruptionReasonKey] unsignedIntegerValue]);
            } else if (type.unsignedIntegerValue == AVAudioSessionInterruptionTypeEnded) {
                /// Missing options never imply a positive recommendation.
                NSUInteger options = [note.userInfo[AVAudioSessionInterruptionOptionKey] unsignedIntegerValue];
                deliver((options & AVAudioSessionInterruptionOptionShouldResume) ? LWPlaybackAudioResumeSuggested : LWPlaybackAudioResumeNotSuggested);
            }
        }]];
    }
}
@end
