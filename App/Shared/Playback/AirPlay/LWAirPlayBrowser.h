//
//  Created by Frank Gregor on 21.09.26.
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <Foundation/Foundation.h>

@class LWAirPlayReceiver;

NS_ASSUME_NONNULL_BEGIN

/// Why a browse cannot find anything, as opposed to a network with no speakers on it.
typedef NS_ENUM(NSInteger, LWAirPlayBrowserProblem) {
    /// The browse is running, or nobody has asked for one.
    LWAirPlayBrowserProblemNone = 0,

    /**
     This application may not look at the local network.

     Includes a responder that cannot be reached. Apple's systems always run one, and withholding it
     is one of the two ways they refuse an application.
     */
    LWAirPlayBrowserProblemDenied,

    /// The browse failed for a reason nothing here can act on.
    LWAirPlayBrowserProblemFailed
};

/**
 Watches the network for AirPlay speakers.

 Every receiver is found, including the ones macOS has not connected. That is the whole reason this
 exists rather than a list of the system's output devices: CoreAudio knows a receiver only once
 somebody has joined it in Control Centre, which is almost none of them.

 Browsing runs for as long as the browser is held. Releasing it, or calling -stop, ends it.
 */
@interface LWAirPlayBrowser : NSObject

/// The receivers currently visible, sorted by name. Written on the main thread.
@property (nonatomic, readonly) NSArray<LWAirPlayReceiver *> *receivers;

/// Product descriptions resolved by PlayableAirplay, keyed by stable receiver identifier.
@property (nonatomic, readonly) NSDictionary<NSString *, NSString *> *productNames;

/// Called on the main thread with the whole set each time it changes, rather than with what moved.
@property (nonatomic, copy, nullable) void (^receiversChangedHandler)(NSArray<LWAirPlayReceiver *> *receivers);

/**
 Whether browsing started at all.

 It needs an mDNS responder, which macOS always runs, so a NO here is almost always this application
 having been refused access to the local network rather than a quiet network or a missing responder.
 The two arrive as one error and cannot be told apart, so the reason is written to the log and not
 offered here.
 */
@property (nonatomic, readonly, getter=isBrowsing) BOOL browsing;

/**
 Why the current browse finds nothing.

 A browse can also be refused after it has started. That arrives through `receiversChangedHandler`
 like any other change, so read this whenever the handler is called as well as after -start.
 */
@property (nonatomic, readonly) LWAirPlayBrowserProblem problem;

/// Starts looking. Calling it twice changes nothing.
- (void)start;

/// Stops looking. The handler is not called afterwards, and calling it twice changes nothing.
- (void)stop;

@end

NS_ASSUME_NONNULL_END
