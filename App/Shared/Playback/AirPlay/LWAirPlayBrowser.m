//
//  Created by Frank Gregor on 21.09.26.
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWAirPlayBrowser.h"
#import "LWAirPlayReceiver.h"
#import "Macros.h"

#if TARGET_OS_OSX
#import <SystemConfiguration/SystemConfiguration.h>
#endif

#import "PlayableAirplay.h"

// Discovery's C API stays here. The player receives LWAirPlayReceiver objects rather than raw
// discovery records; audio transport and grouping use the same package through LWAirPlayOutput.

/**
 What the C discovery is given as its context.

 It cannot be the browser itself. The context has to stay alive for as long as the discovery holds
 it, and retaining the browser from there would mean the browser never deallocates and so never
 stops. A channel holding a weak reference settles both: the discovery keeps the channel alive, and
 the reference through it is nil once the browser has gone.
 */
@interface LWAirPlayBrowserChannel : NSObject
@property (nonatomic, weak) LWAirPlayBrowser *browser;
@end

@implementation LWAirPlayBrowserChannel
@end

@interface LWAirPlayProductNameRequest : NSObject
@property (nonatomic, weak) LWAirPlayBrowser *browser;
@property (nonatomic, copy) NSString *identifier;
@property (nonatomic, copy) NSString *publishedName;
@end

@implementation LWAirPlayProductNameRequest
@end


#if TARGET_OS_OSX
/**
 The Bonjour name this machine publishes itself under, lowercased, or nil where the system has none.

 Read from the configuration store, which answers from what the machine already knows about itself.
 `NSHost.currentHost.names` answers the same question by resolving, and a resolve that goes
 unanswered blocks for the full DNS timeout: measured at 30 seconds on a network here, on the main
 thread, with the receiver list waiting behind it.

 One name rather than a set, because a Bonjour browse reports Bonjour names and this is the one the
 machine publishes to that same responder. The addresses a resolver would add cannot appear in a
 browse result and so have nothing to be compared against.
 */
static NSString *LWBonjourNameOfThisMachine(void) {
    let name = (NSString *)CFBridgingRelease(SCDynamicStoreCopyLocalHostName(NULL));

    return name.lowercaseString;
}


/**
 The bare Bonjour name inside a host a browse reported, lowercased.

 A browse reports a fully qualified name with the root label on the end, so `kapella.local.` rather
 than `kapella`, and the configuration store holds the bare name. Both ends are brought to the same
 shape here so the comparison is between like and like.

 @param host The host as the browse reported it.
 @return Its first label, lowercased. A host carrying no dot is its own first label.
 */
static NSString *LWBonjourNameFromHost(NSString *host) {
    let withoutRootLabel = ([host hasSuffix:@"."]
                            ? [host substringToIndex:host.length - 1]
                            : host);

    let firstLabel = [withoutRootLabel componentsSeparatedByString:@"."].firstObject;

    return ((NSString *)firstLabel).lowercaseString;
}
#endif


// Why a browse could not be started, in words rather than in a number.
static NSString *LWAirPlayBrowserDescribeProblem(PADiscoveryProblem problem) {
    switch (problem) {
        case PADiscoveryProblemRefused:
            return @"this application is not allowed to look at the local network";

        case PADiscoveryProblemNoResponder:
            return @"no mDNS responder this application can reach, which on macOS means it was not "
                    "allowed to reach the one that is running";

        case PADiscoveryProblemFailed:
            return @"the responder refused for a reason nothing here can act on";

        case PADiscoveryProblemNone:
            return @"no reason was given";
    }
}


// The package separates a missing responder from a refusal. On Apple's systems both mean the latter.
static LWAirPlayBrowserProblem LWAirPlayBrowserProblemFor(PADiscoveryProblem problem) {
    switch (problem) {
        case PADiscoveryProblemNone:        return LWAirPlayBrowserProblemNone;
        case PADiscoveryProblemRefused:
        case PADiscoveryProblemNoResponder: return LWAirPlayBrowserProblemDenied;
        case PADiscoveryProblemFailed:      return LWAirPlayBrowserProblemFailed;
    }
}


@interface LWAirPlayBrowser ()
@property (nonatomic, readwrite) LWAirPlayBrowserProblem problem;
@property (nonatomic, assign) PADiscovery *discovery;
@property (nonatomic, assign) void *channelContext;
@property (nonatomic, strong) NSArray<LWAirPlayReceiver *> *receivers;
@property (nonatomic, strong) NSDictionary<NSString *, NSString *> *productNames;
@property (nonatomic, strong) NSMutableSet<NSString *> *requestedProductNames;
- (void)adoptReceivers:(NSArray<LWAirPlayReceiver *> *)receivers;
- (void)adoptProductName:(NSString *)name fromRequest:(LWAirPlayProductNameRequest *)request;
@end


// Called on the discovery's own thread, so the work here is the conversion and nothing else.
static void LWAirPlayBrowserFoundReceivers(void *context, const PAReceiver *found, size_t count) {
    if (!context) return;

    let channel = (__bridge LWAirPlayBrowserChannel *)context;
    let receivers = [NSMutableArray arrayWithCapacity:count];

    for (size_t index = 0; index < count; index++) {
        // Fixed C buffers, and this is where they stop being that.
        let receiver = [[LWAirPlayReceiver alloc] initWithIdentifier:[NSString stringWithUTF8String:found[index].id]
                                                                name:[NSString stringWithUTF8String:found[index].name]
                                                                host:[NSString stringWithUTF8String:found[index].host]
                                                                port:found[index].port
                                                               model:[NSString stringWithUTF8String:found[index].model]
                                                        manufacturer:[NSString stringWithUTF8String:found[index].manufacturer]
                                                      fullyDescribed:found[index].isFullyDescribed];
        [receivers addObject:receiver];
    }

    dispatch_async(dispatch_get_main_queue(), ^{
        [channel.browser adoptReceivers:receivers];
    });
}

static void LWAirPlayBrowserResolvedProductName(void *context, const char *name) {
    let request = (__bridge_transfer LWAirPlayProductNameRequest *)context;
    let productName = name ? [NSString stringWithUTF8String:name] : nil;
    dispatch_async(dispatch_get_main_queue(), ^{
        [request.browser adoptProductName:productName fromRequest:request];
    });
}


@implementation LWAirPlayBrowser

- (instancetype)init {
    self = [super init];
    if (!self) return nil;

    _receivers = @[];
    _productNames = @{};
    _requestedProductNames = NSMutableSet.new;

    return self;
}

- (void)dealloc {
    [self stop];
}

// MARK: - Custom Accessors

- (BOOL)isBrowsing {
    return self.discovery != NULL;
}

// MARK: - Browsing

- (void)start {
    if (self.discovery) return;

    let channel = LWAirPlayBrowserChannel.new;
    channel.browser = self;

    // Handed to C, which now owns it. The matching release is in -stop.
    _channelContext = (__bridge_retained void *)channel;

    PADiscoveryProblem problem = PADiscoveryProblemNone;
    int32_t code = 0;
    _discovery = pa_discovery_start(LWAirPlayBrowserFoundReceivers, _channelContext, &problem, &code);
    self.problem = LWAirPlayBrowserProblemFor(problem);

    if (!_discovery) {
        // Worth a line, because the two likely reasons want opposite answers and neither is visible
        // from an empty list. On macOS a responder is always running, so being unable to reach one
        // says this application was refused the local network rather than that none is there.
        LWLogError(@"the AirPlay browse did not start: %@ (%d)",
                   LWAirPlayBrowserDescribeProblem(problem), code);

        CFRelease(_channelContext);
        _channelContext = NULL;
    }
}

- (void)stop {
    if (!self.discovery) return;

    // Returns once the browse thread has finished, so no handler is in flight afterwards.
    pa_discovery_stop(self.discovery);
    _discovery = NULL;

    if (_channelContext) {
        CFRelease(_channelContext);
        _channelContext = NULL;
    }
}

// MARK: - Private

- (void)adoptReceivers:(NSArray<LWAirPlayReceiver *> *)receivers {
    // A browse that arrived after -stop is one nobody asked for any more.
    if (!self.discovery) return;

    self.problem = LWAirPlayBrowserProblemFor(pa_discovery_problem(self.discovery, NULL));
    self.receivers = [self withoutThisMachine:receivers];

    if (self.receiversChangedHandler) {
        self.receiversChangedHandler(self.receivers);
    }


    for (LWAirPlayReceiver *receiver in self.receivers) {
        if ([self.requestedProductNames containsObject:receiver.identifier]) continue;
        [self.requestedProductNames addObject:receiver.identifier];

        char published[PA_MAX_NAME];
        pa_product_name(receiver.manufacturer.UTF8String, receiver.model.UTF8String,
                        published, sizeof(published));
        let request = LWAirPlayProductNameRequest.new;
        request.browser = self;
        request.identifier = receiver.identifier;
        request.publishedName = @(published);
        pa_resolve_product_name(receiver.host.UTF8String, receiver.manufacturer.UTF8String,
                                receiver.model.UTF8String, LWAirPlayBrowserResolvedProductName,
                                (__bridge_retained void *)request);
    }
}

- (void)adoptProductName:(NSString *)name fromRequest:(LWAirPlayProductNameRequest *)request {
    if (!name.length || [name isEqualToString:request.publishedName]) return;
    NSMutableDictionary<NSString *, NSString *> *names = [self.productNames mutableCopy];
    names[request.identifier] = name;
    self.productNames = names;
    if (self.discovery && self.receiversChangedHandler) {
        self.receiversChangedHandler(self.receivers);
    }
}

/**
 The same set without this machine in it.

 A Mac with AirPlay receiving switched on advertises itself like any other speaker, so it turns up in
 its own browse. Sending a podcast from here to here is not something anybody wants, and the list
 already carries this Mac as its first row, so it would be there twice under two different names.

 Matched on the Bonjour name, because that is what the machine publishes about itself and what the
 browse reports back. The identifier would work too and is a hardware address, which is harder to
 compare and no more certain.

 Where the system has no Bonjour name, nothing is taken out. This Mac cannot be advertising itself
 under a name it does not have, so there is nothing in the browse to remove. An iPhone never
 receives AirPlay from other devices, so its list is left alone as well.
 */
- (NSArray<LWAirPlayReceiver *> *)withoutThisMachine:(NSArray<LWAirPlayReceiver *> *)receivers {
#if TARGET_OS_OSX
    let mine = LWBonjourNameOfThisMachine();
    if (!mine) return receivers;

    return [receivers filteredArrayUsingPredicate:
            [NSPredicate predicateWithBlock:^BOOL(LWAirPlayReceiver *receiver, NSDictionary *bindings) {
        return ![LWBonjourNameFromHost(receiver.host) isEqualToString:mine];
    }]];
#else
    return receivers;
#endif
}

@end
