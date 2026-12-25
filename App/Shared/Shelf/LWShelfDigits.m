//
//  LWShelfDigits.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWShelfDigits.h"
#import "Macros.h"

const NSUInteger LWShelfFirstDigit = 4, LWShelfLastDigit = 9;

static NSString *const kDigitsKey = @"LWShelfDigits";

static BOOL IsDigit(NSUInteger digit) { return digit >= LWShelfFirstDigit && digit <= LWShelfLastDigit; }

@implementation LWShelfDigits {
    NSUserDefaults *_defaults;
    NSMutableDictionary<NSNumber *, NSString *> *_podcasts;
    NSSet<NSString *> *_pinned;
}

- (instancetype)initWithDefaults:(NSUserDefaults *)defaults {
    if (!(self = [super init])) return nil;

    _defaults = defaults;
    _podcasts = NSMutableDictionary.new;
    // A property list has only texts as keys, so it is kept the other way round.
    let kept = [defaults dictionaryForKey:kDigitsKey];
    for (NSString *podcast in [kept.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
        NSNumber *digit = kept[podcast];
        if ([digit isKindOfClass:NSNumber.class] && IsDigit(digit.unsignedIntegerValue) && !_podcasts[digit]) _podcasts[digit] = podcast;
    }
    _pinned = [NSSet setWithArray:_podcasts.allValues];
    return self;
}

- (void)keepPodcasts:(NSArray<NSString *> *)identifiers {
    _pinned = [NSSet setWithArray:identifiers];
    for (NSNumber *digit in _podcasts.allKeys) if (![_pinned containsObject:_podcasts[digit]]) _podcasts[digit] = nil;

    var digit = LWShelfFirstDigit;
    for (NSString *podcast in identifiers) {
        if ([self digitOfPodcast:podcast]) continue;
        while (digit <= LWShelfLastDigit && _podcasts[@(digit)]) digit++;
        if (digit > LWShelfLastDigit) break;
        _podcasts[@(digit)] = podcast;
    }
    [self save];
}

- (NSString *)podcastAtDigit:(NSUInteger)digit { return _podcasts[@(digit)]; }

- (NSUInteger)digitOfPodcast:(NSString *)identifier { return [_podcasts allKeysForObject:identifier].firstObject.unsignedIntegerValue; }

- (void)giveDigit:(NSUInteger)digit toPodcast:(NSString *)identifier {
    if (!IsDigit(digit) || ![_pinned containsObject:identifier]) return;

    let old = [self digitOfPodcast:identifier];
    let other = _podcasts[@(digit)];
    if (old) _podcasts[@(old)] = other;
    _podcasts[@(digit)] = identifier;
    [self save];
}

- (void)save {
    let kept = [NSMutableDictionary<NSString *, NSNumber *> new];
    for (NSNumber *digit in _podcasts) kept[_podcasts[digit]] = digit;
    if (![kept isEqualToDictionary:[_defaults dictionaryForKey:kDigitsKey] ?: @{}]) [_defaults setObject:kept forKey:kDigitsKey];
}

@end
