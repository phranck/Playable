//
//  LWTestAudio.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWTestAudio.h"

static const uint32_t kRate = 8000;

@implementation LWTestAudio

+ (NSData *)toneOf:(NSTimeInterval)seconds {
    uint32_t samples = (uint32_t)(seconds * kRate), bytes = samples * 2, whole = bytes + 36, sixteen = 16, perSecond = kRate * 2;
    uint16_t one = 1, two = 2, bits = 16;
    NSMutableData *file = [NSMutableData dataWithBytes:"RIFF" length:4];
    [file appendBytes:&whole length:4];
    [file appendBytes:"WAVEfmt " length:8];
    [file appendBytes:&sixteen length:4];
    [file appendBytes:&one length:2];
    [file appendBytes:&one length:2];
    [file appendBytes:&kRate length:4];
    [file appendBytes:&perSecond length:4];
    [file appendBytes:&two length:2];
    [file appendBytes:&bits length:2];
    [file appendBytes:"data" length:4];
    [file appendBytes:&bytes length:4];
    for (uint32_t i = 0; i < samples; i++) {
        int16_t sample = (int16_t)(8000 * sin(i * 2 * M_PI * 440 / kRate));
        [file appendBytes:&sample length:2];
    }
    return file;
}

+ (LWTestAnswer *)answerWithFile:(NSData *)file forRequest:(NSURLRequest *)request {
    NSArray<NSString *> *range = [[[request valueForHTTPHeaderField:@"Range"] substringFromIndex:6] componentsSeparatedByString:@"-"];
    NSUInteger first = (NSUInteger)range[0].longLongValue;
    NSUInteger last = range[1].length ? MIN((NSUInteger)range[1].longLongValue, file.length - 1) : file.length - 1;
    NSString *part = [NSString stringWithFormat:@"bytes %lu-%lu/%lu", first, last, file.length];
    LWTestAnswer *answer = [LWTestAnswer answerWithStatus:206 headers:@{@"Content-Range": part, @"Content-Type": @"audio/mpeg"} body:nil];
    answer.body = [file subdataWithRange:NSMakeRange(first, last - first + 1)];
    return answer;
}

@end
