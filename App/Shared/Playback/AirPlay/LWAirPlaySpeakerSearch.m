#import "LWAirPlaySpeakerSearch.h"
#import "LWAirPlayBrowser.h"

@interface LWAirPlaySpeakerSearch ()
/// Seconds of silence before an empty list is worth a message.
@property (nonatomic, readonly) NSTimeInterval patience;
/// Creates the browser of each search.
@property (nonatomic, copy, readonly) LWAirPlayBrowser *(^browserFactory)(void);
/// Exists only while a search runs or shows why it cannot.
@property (nonatomic, strong, nullable) LWAirPlayBrowser *browser;
/// Turns a silent search into a message. `nil` once anything is known.
@property (nonatomic, strong, nullable) NSTimer *timer;
@property (nonatomic) LWAirPlaySearch state;
@property (nonatomic, copy) NSArray<LWAirPlayReceiver *> *receivers;
@end

@implementation LWAirPlaySpeakerSearch

- (instancetype)initWithPatience:(NSTimeInterval)patience browserFactory:(LWAirPlayBrowser *(^)(void))browserFactory {
    self = [super init];
    if (!self) return nil;
    _patience = patience;
    _browserFactory = [browserFactory copy];
    _receivers = @[];
    return self;
}

- (void)dealloc {
    [_timer invalidate];
    [_browser stop];
}

- (NSDictionary<NSString *, NSString *> *)productNames { return self.browser.productNames; }

/// Tells the owner that `state`, `receivers` or `productNames` may differ.
- (void)publish {
    if (self.changeHandler) self.changeHandler();
}

- (void)start {
    if (self.browser && self.state != LWAirPlaySearchDenied && self.state != LWAirPlaySearchFailed) return;
    [self end];
    LWAirPlayBrowser *browser = self.browserFactory();
    self.browser = browser;
    self.state = LWAirPlaySearchRunning;
    /// The browser owns this block. A report from an earlier search must not reach a later one.
    __weak typeof(self) weakSelf = self;
    __weak LWAirPlayBrowser *weakBrowser = browser;
    browser.receiversChangedHandler = ^(NSArray<LWAirPlayReceiver *> *receivers) {
        LWAirPlayBrowser *source = weakBrowser;
        if (source && weakSelf.browser == source) [weakSelf adoptReceivers:receivers];
    };
    [self startTimer];
    [browser start];
    if (browser.problem != LWAirPlayBrowserProblemNone) [self adoptReceivers:@[]];
    else [self publish];
}

- (void)stop {
    if (!self.browser) return;
    [self end];
    [self publish];
}

/// Release the browser first. Its last report has nobody to go to.
- (void)end {
    [self.timer invalidate];
    self.timer = nil;
    self.browser.receiversChangedHandler = nil;
    [self.browser stop];
    self.browser = nil;
    self.receivers = @[];
    self.state = LWAirPlaySearchIdle;
}

/// Gives the speakers `patience` seconds to answer.
- (void)startTimer {
    __weak typeof(self) weakSelf = self;
    self.timer = [NSTimer scheduledTimerWithTimeInterval:self.patience repeats:NO block:^(NSTimer *timer) {
        [weakSelf patienceEnded];
    }];
}

/**
 A search can be refused after it has started, so every report carries the reason along.
 @param receivers Complete set of visible speakers.
 */
- (void)adoptReceivers:(NSArray<LWAirPlayReceiver *> *)receivers {
    self.receivers = receivers;
    if (self.browser.problem == LWAirPlayBrowserProblemDenied) self.state = LWAirPlaySearchDenied;
    else if (self.browser.problem == LWAirPlayBrowserProblemFailed) self.state = LWAirPlaySearchFailed;
    else if (receivers.count) self.state = LWAirPlaySearchFound;
    else self.state = self.timer ? LWAirPlaySearchRunning : LWAirPlaySearchEmpty;
    if (self.state != LWAirPlaySearchRunning) {
        [self.timer invalidate];
        self.timer = nil;
    }
    [self publish];
}

/// Nothing has answered in time. The search itself continues.
- (void)patienceEnded {
    self.timer = nil;
    if (self.state != LWAirPlaySearchRunning) return;
    self.state = LWAirPlaySearchEmpty;
    [self publish];
}

@end
