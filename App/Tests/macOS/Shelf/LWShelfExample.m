//
//  LWShelfExample.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <AppKit/AppKit.h>
#import "LWShelfExample.h"
#import "Macros.h"

@implementation LWShelfExample {
    NSMutableDictionary<NSNumber *, void (^)(NSArray<NSNumber *> *)> *_watchers;
    NSInteger _lastToken;
    /// The podcasts with their broadcasts whilst the server is gone.
    NSArray<LWShelfPodcast *> *_knownPodcasts;
    NSMutableSet<NSString *> *_toggledIDs;
    /// The covers that were delivered. The app keeps them in memory as well.
    NSMutableDictionary<NSString *, id> *_covers;
}

@synthesize didChange, didRefuse;

+ (instancetype)exampleWithSubscriptions:(NSUInteger)count {
    NSArray<NSString *> *names = @[@"Audiodump", @"Chaosradio", @"Freak Show", @"Bahnhelden", @"Cinecast", @"CleanElectric", @"Der Weisheit",
        @"Die Technikblase", @"Einschlafen", @"Eintracht Podcast", @"Gefährliches Halbwissen", @"Happy Shooting", @"Mac and i",
        @"Robotiklabor", @"Textilvergehen", @"Wrint", @"Nerdic Talking", @"Kunst der Unvernunft Live", @"Apfelfunk", @"Lage der Nation",
        @"Ein ungewöhnlich langer Name für einen Podcast über alles, was in keinen anderen passt"];
    let example = [self new];
    let podcasts = [NSMutableArray<LWShelfPodcast *> new];

    for (NSUInteger i = 0; i < count; i++) {
        NSString *name = i < names.count ? names[i] : [NSString stringWithFormat:@"Podcast %lu", i];
        let podcast = [[LWShelfPodcast alloc] initWithIdentifier:[NSString stringWithFormat:@"p%lu", i] name:name];
        podcast.subscribed = YES;
        podcast.lastActivity = [NSDate dateWithTimeIntervalSinceNow:-86400.0 * i];
        podcast.website = [NSURL URLWithString:@"https://example.com"];
        podcast.text = [@"" stringByPaddingToLength:60 + i * 97 % 900
                                         withString:@"Jede Woche sprechen wir über das, was uns beschäftigt, und manchmal auch mit Gästen. "
                                    startingAtIndex:0];
        [podcasts addObject:podcast];
        if (i < 3 && count >= 3) {
            podcast.broadcast = LWShelfBroadcastLive;
            podcast.liveSince = [NSDate dateWithTimeIntervalSinceNow:-60 * [@[@34, @8, @72][i] doubleValue] - 5];
        }
    }
    example.podcasts = podcasts;
    return example;
}

+ (instancetype)exampleWithSubscriptions:(NSUInteger)count others:(NSUInteger)others {
    let example = [self exampleWithSubscriptions:count + others];
    example.providesPages = YES;
    NSArray<NSString *> *creators = @[@"Miriam Feld", @"Theo Lang", @"Paul Ostertag", @"Nina Berg", @"Jörg Köhler"];
    [example.podcasts enumerateObjectsUsingBlock:^(LWShelfPodcast *podcast, NSUInteger index, BOOL *stop) {
        podcast.creator = creators[index % creators.count];
        podcast.followers = (NSInteger)(index * 379 % 1000);
        podcast.subscribed = index < count;
        if (index < count) return;
        podcast.broadcast = index - count < 2 && others > 1 ? LWShelfBroadcastLive : LWShelfBroadcastNone;
        podcast.liveSince = podcast.broadcast ? [NSDate dateWithTimeIntervalSinceNow:-60.0 * 21 - 5] : nil;
    }];
    return example;
}

- (instancetype)init {
    if (!(self = [super init])) return nil;

    _requests = NSMutableArray.new;
    _toggledIDs = NSMutableSet.new;
    _covers = NSMutableDictionary.new;
    _coverEdges = NSMutableDictionary.new;
    _watchers = NSMutableDictionary.new;
    _podcasts = @[];
    _digits = NSMutableDictionary.new;
    _supply = LWShelfSupplyReady;
    _coverRequests = NSCountedSet.new;
    return self;
}

/// A new list takes the place of what was known before.
- (void)setPodcasts:(NSArray<LWShelfPodcast *> *)podcasts {
    _podcasts = [podcasts copy];
    _knownPodcasts = nil;
}

/// Without a server nobody knows who is on air, except for whoever is heard. The app forgets it in the same way.
- (void)setSupply:(LWShelfSupply)supply {
    _supply = supply;
    let isKnown = supply != LWShelfSupplyOffline && supply != LWShelfSupplyUnreachable;
    if (isKnown && _knownPodcasts) {
        _podcasts = _knownPodcasts;
        _knownPodcasts = nil;
    }
    if (isKnown || _knownPodcasts) return;

    _knownPodcasts = _podcasts;
    let podcasts = [NSMutableArray<LWShelfPodcast *> new];
    for (LWShelfPodcast *podcast in _knownPodcasts) {
        [podcasts addObject:podcast];
        if (podcast.broadcast == LWShelfBroadcastNone || [podcast.identifier isEqualToString:self.listeningID]) continue;

        let silent = [[LWShelfPodcast alloc] initWithIdentifier:podcast.identifier name:podcast.name];
        for (NSString *key in @[@"text", @"creator", @"followers", @"coverKey", @"subscribed", @"pinned", @"lastActivity", @"website"]) {
            [silent setValue:[podcast valueForKey:key] forKey:key];
        }
        podcasts[podcasts.count - 1] = silent;
    }
    _podcasts = podcasts;
}

- (NSString *)podcastOfRegistration:(NSString *)registration {
    return [[self.podcasts valueForKey:@"identifier"] containsObject:registration] ? registration : nil;
}

- (void)announceChange {
    if (self.didChange) self.didChange();
    [NSNotificationCenter.defaultCenter postNotificationName:LWShelfSourceDidChangeNotification object:self];
}

/// A colored square with the first letter. Every fourth podcast has no cover at all.
- (void)loadCoverOfPodcast:(NSString *)identifier completion:(void (^)(id))completion {
    [self.coverRequests addObject:identifier];
    let number = [identifier substringFromIndex:1].integerValue;
    if (number % 4 == 3 || self.withholdsCovers) return;

    let space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    let context = CGBitmapContextCreate(NULL, 300, 300, 8, 0, space, (CGBitmapInfo)kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
    CGColorSpaceRelease(space);
    CGContextSetFillColorWithColor(context, [NSColor colorWithHue:number * 0.137 - floor(number * 0.137) saturation:0.65 brightness:0.75 alpha:1].CGColor);
    CGContextFillRect(context, CGRectMake(0, 0, 300, 300));
    CGContextSetFillColorWithColor(context, NSColor.whiteColor.CGColor);
    CGContextFillEllipseInRect(context, CGRectMake(60, 60, 180, 180));
    id cover = CFBridgingRelease(CGBitmapContextCreateImage(context));
    CGContextRelease(context);
    dispatch_async(dispatch_get_main_queue(), ^{
        self->_covers[identifier] = cover;
        completion(cover);
    });
}

- (void)loadCoverOfPodcast:(NSString *)identifier drawnAt:(CGFloat)edge completion:(void (^)(id))completion {
    self.coverEdges[identifier] = @(edge);
    [self loadCoverOfPodcast:identifier completion:completion];
}

- (id)knownCoverOfPodcast:(NSString *)identifier drawnAt:(CGFloat)edge {
    self.coverEdges[identifier] = @(edge);
    return _covers[identifier];
}
- (NSSet<NSString *> *)toggledIDs { return _toggledIDs; }

- (void)reload { [self.requests addObject:@"reload"]; }

- (void)toggleListening:(NSString *)identifier {
    [self.requests addObject:[@"listen " stringByAppendingString:identifier]];
    if (!self.obeys) return;

    self.listeningID = [self.listeningID isEqualToString:identifier] ? nil : identifier;
    [self announceChange];
}

- (void)toggleSubscription:(NSString *)identifier {
    [self.requests addObject:[@"subscribe " stringByAppendingString:identifier]];
    [_toggledIDs addObject:identifier];
    if (!self.obeys) return;

    for (LWShelfPodcast *podcast in self.podcasts) if ([podcast.identifier isEqualToString:identifier]) podcast.subscribed = !podcast.subscribed;
    [self announceChange];
}

- (void)togglePin:(NSString *)identifier { [self.requests addObject:[@"pin " stringByAppendingString:identifier]]; }
- (NSString *)podcastAtDigit:(NSUInteger)digit { return self.digits[@(digit)]; }
- (NSUInteger)digitOfPodcast:(NSString *)identifier { return [self.digits allKeysForObject:identifier].firstObject.unsignedIntegerValue; }
- (void)giveDigit:(NSUInteger)digit toPodcast:(NSString *)identifier {
    [self.requests addObject:[NSString stringWithFormat:@"digit %lu %@", digit, identifier]];
}
- (NSURL *)shareLinkOfPodcast:(NSString *)identifier { return [NSURL URLWithString:@"https://example.com/live"]; }

- (id)watchLevels:(void (^)(NSArray<NSNumber *> *))handler {
    let token = @(++_lastToken);
    _watchers[token] = handler;
    return token;
}

- (void)stopWatchingLevels:(id)token { [_watchers removeObjectForKey:token]; }

- (NSUInteger)sendLevels:(NSArray<NSNumber *> *)bands {
    for (NSNumber *token in _watchers.allKeys) _watchers[token](bands);
    return _watchers.count;
}

@end
