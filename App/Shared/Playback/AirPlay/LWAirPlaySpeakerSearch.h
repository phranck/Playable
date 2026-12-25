#import <Foundation/Foundation.h>

@class LWAirPlayBrowser, LWAirPlayReceiver;

NS_ASSUME_NONNULL_BEGIN

/// What the search for speakers has found so far.
typedef NS_ENUM(NSInteger, LWAirPlaySearch) {
    /// The speaker list is closed and nothing touches the local network.
    LWAirPlaySearchIdle,
    /// The search has just begun and nothing has answered yet.
    LWAirPlaySearchRunning,
    /// Nothing answered in the usual time. The search continues.
    LWAirPlaySearchEmpty,
    /// At least one speaker is visible.
    LWAirPlaySearchFound,
    /// The system withholds the local network. Only the listener can change that in its settings.
    LWAirPlaySearchDenied,
    /// The search ended for another reason and can be retried.
    LWAirPlaySearchFailed
};

/**
 Looks for speakers and tells a refusal, a failure and a quiet network apart.

 The first search makes the system ask for local network access, so nothing starts before `-start`.
 Use it on the main thread.
 */
@interface LWAirPlaySpeakerSearch : NSObject
/**
 Prepares a search without touching the network.
 @param patience Seconds of silence before `state` turns from `LWAirPlaySearchRunning` to `LWAirPlaySearchEmpty`.
 @param browserFactory Creates an unstarted browser for every new search. Tests return one that stays off the network.
 */
- (instancetype)initWithPatience:(NSTimeInterval)patience
                  browserFactory:(LWAirPlayBrowser *(^)(void))browserFactory NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

/// Current result. `LWAirPlaySearchIdle` before the first start and after a stop.
@property (nonatomic, readonly) LWAirPlaySearch state;
/// Latest set of visible speakers. Empty while no search runs.
@property (nonatomic, copy, readonly) NSArray<LWAirPlayReceiver *> *receivers;
/// Product descriptions by speaker identifier. `nil` while no search runs.
@property (nonatomic, readonly, nullable) NSDictionary<NSString *, NSString *> *productNames;
/// Called after every start, report, timeout and stop. Initially `nil`.
@property (nonatomic, copy, nullable) dispatch_block_t changeHandler;

/// Starts searching. A running search continues unchanged, a refused or failed one starts again.
- (void)start;
/// Ends the search. Without one, nothing happens and nothing is reported.
- (void)stop;
@end

NS_ASSUME_NONNULL_END
