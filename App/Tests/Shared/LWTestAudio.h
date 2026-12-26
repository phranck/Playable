//
//  LWTestAudio.h
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWTestServer.h"

NS_ASSUME_NONNULL_BEGIN

/// An episode that exists only in the test.
@interface LWTestAudio : NSObject

/// @param seconds The length of the tone.
/// @return A WAV file with 8,000 samples per second and one channel.
+ (NSData *)toneOf:(NSTimeInterval)seconds;

/**
 Its second half has another bit rate than its first, so its size and its beginning tell a wrong length.

 @param seconds  The length of the silence.
 @param isFalling Whether the bit rate falls from 128 to 32 kbit/s, which makes the file look too short. Otherwise it rises and looks too long.
 @param isTold   Whether a Xing header tells the true length.
 @return An MP3 file with one channel.
 */
+ (NSData *)silenceOf:(NSTimeInterval)seconds falling:(BOOL)isFalling told:(BOOL)isTold;

/// @param file    The whole file.
/// @param request Names the part.
/// @return What a server that knows parts of files answers.
+ (LWTestAnswer *)answerWithFile:(NSData *)file forRequest:(NSURLRequest *)request;

@end

NS_ASSUME_NONNULL_END
