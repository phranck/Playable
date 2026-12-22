//
//  Created by Frank Gregor on 21/04/2017.
//  Copyright © 2017 LAYERED. All rights reserved.
//

#import "LWChannel+Convenience.h"
#import "Macros.h"

@implementation LWChannel (Convenience)

// The position in this array is the raw value of LWChannelState, so an entry that has no enum case
// shifts everything behind it onto the wrong state.
+ (NSArray *)channelStates {
    static NSArray *_channelStates = nil;
    if (!_channelStates) {
        _channelStates = @[ @"preshow", @"live", @"postshow", @"offline", @"online", @"break", @"test" ];
    }
    return _channelStates;
}

+ (LWChannelState)channelStateForStateString:(NSString *_Nonnull)stateString {
    var _state = LWChannelStateUndefined;
    for (NSInteger idx = 0; idx < self.channelStates.count; idx++) {
        if ([self.channelStates[idx] isEqualToString:stateString]) {
            _state = idx;
            break;
        }
    }
    return _state;
}

+ (NSString *_Nonnull)stateStringForChannelState:(LWChannelState)state {
    if (state < 0 || state >= (LWChannelState)self.channelStates.count) {
        return @"";
    }

    return self.channelStates[state];
}

// As with channelStates above, the position is the raw value of LWStreamingBackend.
+ (NSArray *)streamingBackends {
    static NSArray *_streamingBackends = nil;
    if (!_streamingBackends) {
        _streamingBackends = @[ @"studiolink" ];
    }
    return _streamingBackends;
}

+ (LWStreamingBackend)streamingBackendForBackendString:(NSString *_Nonnull)backendString {
    var _backend = LWStreamingBackendUndefined;
    for (NSInteger idx = 0; idx < self.streamingBackends.count; idx++) {
        if ([self.streamingBackends[idx] isEqualToString:backendString]) {
            _backend = idx;
            break;
        }
    }
    return _backend;
}

@end
