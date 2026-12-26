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

+ (NSData *)silenceOf:(NSTimeInterval)seconds falling:(BOOL)isFalling told:(BOOL)isTold {
    uint32_t frames = (uint32_t)(seconds * 44100 / 1152);
    NSMutableData *file = NSMutableData.new;
    void (^add)(BOOL, uint32_t) = ^(BOOL isLarge, uint32_t told) {
        // One frame of MPEG 1, layer 3. Without any side information it is silent.
        NSMutableData *frame = [NSMutableData dataWithLength:144 * (isLarge ? 128000 : 32000) / 44100];
        uint8_t start[] = {0xFF, 0xFB, isLarge ? 0x90 : 0x10, 0xC4};
        [frame replaceBytesInRange:NSMakeRange(0, 4) withBytes:start];
        if (told) {
            uint32_t parts = CFSwapInt32HostToBig(1), count = CFSwapInt32HostToBig(told);
            [frame replaceBytesInRange:NSMakeRange(21, 4) withBytes:"Xing"];
            [frame replaceBytesInRange:NSMakeRange(25, 4) withBytes:&parts];
            [frame replaceBytesInRange:NSMakeRange(29, 4) withBytes:&count];
        }
        [file appendData:frame];
    };
    if (isTold) add(YES, frames);
    for (uint32_t i = 0; i < frames; i++) add((i < frames / 2) == isFalling, 0);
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
