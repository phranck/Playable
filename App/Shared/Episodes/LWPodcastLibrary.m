//
//  LWPodcastLibrary.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <CommonCrypto/CommonDigest.h>
#import "EXTScope.h"
#import "LWEpisodeStore.h"
#import "LWFeed.h"
#import "LWPodcastID.h"
#import "LWPodcastLibrary.h"
#import "LWWebAddress.h"
#import "LWWebLoader.h"
#import "Macros.h"

NSNotificationName const LWPodcastLibraryDidChangeNotification = @"LWPodcastLibraryDidChangeNotification";

/// How many feeds are loaded at once.
static const NSUInteger kMostAtOnce = 6;
/// How often is looked for feeds that are due, and how long after the start the first time, in seconds.
static const NSTimeInterval kPulse = 300, kFirstPulse = 3;
/// Many feeds in a row are told together, in seconds.
static const NSTimeInterval kTellingTogether = 0.3;
/// Names the followed feeds beside the database, because nothing else brings them back after damage.
static NSString *const kSubscriptionsFile = @"Subscriptions.plist";

@implementation LWFeedReference

- (instancetype)initWithAddress:(NSURL *)address name:(NSString *)name {
    if (!(self = [super init])) return nil;
    _address = [address copy];
    _name = [name copy];
    return self;
}

@end

@interface LWSubscribeResult ()
@property (nonatomic) NSUInteger added, known;
@property (nonatomic, copy) NSArray<LWFeedReference *> *refused;
@property (nonatomic, strong, nullable) NSError *error;
@property (nonatomic) BOOL cancelled;
@end

@implementation LWSubscribeResult
@end

/// Several podcasts that are followed together.
@interface LWSubscribeBatch : NSObject
@property (nonatomic, strong) LWSubscribeResult *result;
@property (nonatomic, strong) NSMutableArray<LWFeedReference *> *waiting;
@property (nonatomic) NSUInteger done, running;
@property (nonatomic, copy) void (^progress)(NSUInteger done);
@property (nonatomic, copy) void (^completion)(LWSubscribeResult *result);
@end

@implementation LWSubscribeBatch
@end

/// Receives a feed, or neither feed nor error where nothing has changed.
typedef void (^LWFeedHandler)(LWFeed *feed, LWFeedState *state, NSError *error);

static BOOL IsOffline(NSError *error) {
    NSArray *codes = @[@(NSURLErrorNotConnectedToInternet), @(NSURLErrorDataNotAllowed), @(NSURLErrorInternationalRoamingOff), @(NSURLErrorCancelled)];
    return [error.domain isEqualToString:NSURLErrorDomain] && [codes containsObject:@(error.code)];
}

/// Whether an address can never be followed, however often somebody tries.
static BOOL IsRefusal(NSError *error) {
    return [error.domain isEqualToString:LWFeedErrorDomain] && error.code != LWFeedErrorRefused && error.code != LWFeedErrorGone;
}

static NSData *DigestOf(NSData *data) {
    NSMutableData *digest = [NSMutableData dataWithLength:CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(data.bytes, (CC_LONG)data.length, digest.mutableBytes);
    return digest;
}

@interface LWPodcastLibrary ()
@property (nonatomic, getter=isLoaded) BOOL loaded;
@property (nonatomic, copy) NSArray<LWLibraryPodcast *> *podcasts;
@property (nonatomic, copy, nullable) NSURL *damagedFile;
@end

@implementation LWPodcastLibrary {
    // On the main thread
    NSTimer *_pulse;
    NSDictionary<NSString *, LWLibraryPodcast *> *_byID;
    NSDictionary<NSString *, NSString *> *_otherNames;
    NSDictionary<NSString *, NSURL *> *_registrations;

    // On the queue
    dispatch_queue_t _queue;
    LWEpisodeStore *_store;
    NSURL *_folder;
    LWWebLoader *_loader;
    NSArray<LWLibraryPodcast *> *_known;
    NSArray *_savedSubscriptions;
    NSMutableArray<LWSubscribeBatch *> *_batches;
    /// Podcasts whose feeds are read as soon as there is room, and those that are being read.
    NSMutableOrderedSet<NSString *> *_due;
    NSMutableSet<NSString *> *_reading;
    NSUInteger _running;
    BOOL _isTelling, _isClosed;
}

+ (LWPodcastLibrary *)sharedLibrary {
    static LWPodcastLibrary *library;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSURL *support = [NSFileManager.defaultManager URLsForDirectory:NSApplicationSupportDirectory inDomains:NSUserDomainMask].firstObject;
        NSURL *folder = [[support URLByAppendingPathComponent:NSBundle.mainBundle.bundleIdentifier ?: @"Playable"] URLByAppendingPathComponent:@"Episodes"];
        library = [[self alloc] initWithFolder:folder loader:[[LWWebLoader alloc] initWithConfiguration:LWWebLoader.configuration isLocal:nil]];
    });
    return library;
}

- (instancetype)initWithFolder:(NSURL *)folder loader:(LWWebLoader *)loader {
    if (!(self = [super init])) return nil;
    _folder = [folder copy];
    _loader = loader;
    _podcasts = _known = @[];
    _batches = NSMutableArray.new;
    _due = NSMutableOrderedSet.new;
    _reading = NSMutableSet.new;
    _queue = dispatch_queue_create("work.layered.playable.library", dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL_WITH_AUTORELEASE_POOL, QOS_CLASS_UTILITY, 0));
    dispatch_async(_queue, ^{ [self open]; });
    return self;
}

// MARK: - The database

- (NSURL *)subscriptionsFile { return [_folder URLByAppendingPathComponent:kSubscriptionsFile]; }

- (void)open {
    _store = [[LWEpisodeStore alloc] initWithFolder:_folder];
    NSURL *damaged = [_store takeFileSetAside];
    if (damaged) {
        NSData *data = [NSData dataWithContentsOfURL:self.subscriptionsFile];
        id saved = data ? [NSPropertyListSerialization propertyListWithData:data options:NSPropertyListImmutable format:NULL error:nil] : nil;
        for (id each in [saved isKindOfClass:NSArray.class] ? saved : @[]) {
            if (![each isKindOfClass:NSArray.class] || [each count] != 2) continue;
            NSURL *feed = [each[0] isKindOfClass:NSString.class] ? LWWebAddress(each[0], nil) : nil;
            if (feed && [each[1] isKindOfClass:NSString.class]) [_store subscribeToFeed:feed name:each[1] added:NULL];
        }
    }
    [self tell:damaged];
}

/// Keeps the followed feeds a second time whenever they change.
- (void)saveSubscriptions {
    if (!_store.isOpen) return;
    NSMutableArray *list = NSMutableArray.new;
    for (LWLibraryPodcast *podcast in _known) if (podcast.isSubscribed) [list addObject:@[podcast.feed.absoluteString, podcast.name]];
    [list sortUsingComparator:^NSComparisonResult(NSArray *one, NSArray *other) { return [one[0] compare:other[0]]; }];
    if ([list isEqual:_savedSubscriptions]) return;
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:list format:NSPropertyListBinaryFormat_v1_0 options:0 error:nil];
    if ([data writeToURL:self.subscriptionsFile atomically:YES]) _savedSubscriptions = list;
}

/// Hands the present podcasts to the main thread.
- (void)tell:(NSURL *)damaged {
    _known = _store.podcasts;
    NSDictionary *otherNames = _store.otherNames;
    [self saveSubscriptions];

    NSArray *podcasts = _known;
    NSMutableDictionary *byID = [NSMutableDictionary dictionaryWithCapacity:podcasts.count];
    for (LWLibraryPodcast *podcast in podcasts) byID[podcast.identifier] = podcast;
    dispatch_async(dispatch_get_main_queue(), ^{
        self.podcasts = podcasts;
        self->_byID = byID;
        self->_otherNames = otherNames;
        self.loaded = YES;
        if (damaged) self.damagedFile = damaged;
        [NSNotificationCenter.defaultCenter postNotificationName:LWPodcastLibraryDidChangeNotification object:self];
    });
}

/// Something has changed. Several changes are told together.
- (void)noteChange {
    if (_isTelling || _isClosed) return;
    _isTelling = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kTellingTogether * NSEC_PER_SEC)), _queue, ^{
        self->_isTelling = NO;
        if (!self->_isClosed) [self tell:nil];
    });
}

/// Replaces the database once SQLite found it damaged.
- (void)repairIfNeeded {
    if (_isClosed || ![_store repairWithPodcasts:_known]) return;
    [self tell:[_store takeFileSetAside]];
    [self readDue];
}

- (void)forgetDamagedFile { self.damagedFile = nil; }

- (void)close {
    [_pulse invalidate];
    _pulse = nil;
    [_loader close];
    dispatch_async(_queue, ^{
        self->_isClosed = YES;
        [self->_store close];
    });
}

// MARK: - Podcasts

- (LWLibraryPodcast *)podcastWithID:(NSString *)identifier {
    return _byID[identifier] ?: _byID[_otherNames[identifier] ?: @""];
}

- (dispatch_block_t)subscribeToFeeds:(NSArray<LWFeedReference *> *)feeds progress:(void (^)(NSUInteger))progress completion:(void (^)(LWSubscribeResult *))completion {
    LWSubscribeBatch *batch = LWSubscribeBatch.new;
    batch.result = LWSubscribeResult.new;
    batch.result.refused = @[];
    batch.waiting = [feeds mutableCopy];
    batch.progress = progress;
    batch.completion = completion;
    dispatch_async(_queue, ^{
        [self->_batches addObject:batch];
        [self finishIfDone:batch];
        [self readMore];
    });
    return ^{
        dispatch_async(self->_queue, ^{
            if (![self->_batches containsObject:batch]) return;
            batch.result.cancelled = YES;
            [batch.waiting removeAllObjects];
            // What is still being read comes too late.
            batch.running = 0;
            [self finishIfDone:batch];
        });
    };
}

- (void)unsubscribe:(NSString *)identifier {
    dispatch_async(_queue, ^{
        [self->_store unsubscribe:identifier];
        [self repairIfNeeded];
        [self tell:nil];
    });
}

- (void)followRegistrations:(NSDictionary<NSString *, NSURL *> *)feeds {
    NSMutableDictionary *allowed = NSMutableDictionary.new;
    [feeds enumerateKeysAndObjectsUsingBlock:^(NSString *registration, NSURL *feed, BOOL *stop) { allowed[registration] = LWWebAddress(feed.absoluteString, nil); }];
    if ([allowed isEqual:_registrations]) return;
    _registrations = allowed;
    BOOL isStarted = _pulse != nil;
    dispatch_async(_queue, ^{
        [self->_store followRegistrations:allowed];
        [self repairIfNeeded];
        [self noteChange];
        if (isStarted) [self readDue];
    });
}

// MARK: - Reading feeds

- (void)start {
    if (_pulse) return;
    @weakify(self);
    _pulse = [[NSTimer alloc] initWithFireDate:[NSDate dateWithTimeIntervalSinceNow:kFirstPulse] interval:kPulse repeats:YES block:^(NSTimer *timer) {
        @strongify(self);
        [self refresh];
    }];
    _pulse.tolerance = 1;
    [NSRunLoop.mainRunLoop addTimer:_pulse forMode:NSRunLoopCommonModes];
}

- (void)refresh { dispatch_async(_queue, ^{ [self readDue]; }); }

- (void)readDue {
    if (_isClosed) return;
    [_due addObjectsFromArray:[_store podcastsDueAt:NSDate.date]];
    [_due minusSet:_reading];
    [self readMore];
}

/// Fills the room for loading. What the listener waits for comes first.
- (void)readMore {
    while (!_isClosed && _running < kMostAtOnce) {
        LWSubscribeBatch *batch = nil;
        for (LWSubscribeBatch *each in _batches) if (each.waiting.count) { batch = each; break; }
        if (batch) {
            LWFeedReference *next = batch.waiting.firstObject;
            [batch.waiting removeObjectAtIndex:0];
            batch.running++;
            [self subscribeTo:next in:batch];
        }
        else if (_due.count) {
            NSString *next = _due.firstObject;
            [_due removeObjectAtIndex:0];
            [self readPodcast:next];
        }
        else return;
    }
}

- (void)readPodcast:(NSString *)identifier {
    LWFeedState *state = [_store stateOfFeed:identifier];
    if (!state.feed) return;

    _running++;
    [_reading addObject:identifier];
    [self read:state then:^(LWFeed *feed, LWFeedState *latest, NSError *error) {
        self->_running--;
        [self->_reading removeObject:identifier];
        if (self->_isClosed) return;
        if (IsOffline(error)) {
            // Without a connection nobody is to blame, and the others would fail as well.
            [self->_due removeAllObjects];
            return [self readMore];
        }
        NSDate *next = [NSDate dateWithTimeIntervalSinceNow:LWFeedInterval];
        if (error) {
            [self->_store noteFailure:identifier at:NSDate.date];
            [self noteChange];
        }
        else if (feed) {
            if (![self->_store keepFeed:feed ofPodcast:identifier state:latest nextAt:next]) [self->_store noteFailure:identifier at:NSDate.date];
            [self noteChange];
        }
        else [self->_store noteUnchanged:identifier state:latest nextAt:next];
        [self repairIfNeeded];
        [self readMore];
    }];
}

- (void)subscribeTo:(LWFeedReference *)reference in:(LWSubscribeBatch *)batch {
    LWFeedState *state = LWFeedState.new;
    state.feed = reference.address;
    _running++;
    [self read:state then:^(LWFeed *feed, LWFeedState *latest, NSError *error) {
        self->_running--;
        if (self->_isClosed || batch.result.cancelled) return [self readMore];

        if (IsRefusal(error)) {
            batch.result.refused = [batch.result.refused arrayByAddingObject:reference];
            batch.result.error = batch.result.error ?: error;
        }
        else {
            BOOL isAdded = NO;
            NSArray *before = [self->_store.podcasts filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"subscribed = YES"]];
            NSString *podcast = [self->_store subscribeToFeed:reference.address name:reference.name added:&isAdded];
            if (podcast && feed) {
                NSString *present = [self->_store keepFeed:feed ofPodcast:podcast state:latest nextAt:[NSDate dateWithTimeIntervalSinceNow:LWFeedInterval]];
                // Under another address it was here already.
                if (present && [[before valueForKey:@"identifier"] containsObject:present]) isAdded = NO;
            }
            else if (podcast && !IsOffline(error)) [self->_store noteFailure:podcast at:NSDate.date];
            if (isAdded) batch.result.added++;
            else if (podcast) batch.result.known++;
            else batch.result.refused = [batch.result.refused arrayByAddingObject:reference];
            [self repairIfNeeded];
            [self noteChange];
        }
        batch.running--;
        batch.done++;
        NSUInteger done = batch.done;
        if (batch.progress) dispatch_async(dispatch_get_main_queue(), ^{ batch.progress(done); });
        [self finishIfDone:batch];
        [self readMore];
    }];
}

- (void)finishIfDone:(LWSubscribeBatch *)batch {
    if (batch.waiting.count || batch.running) return;
    [_batches removeObject:batch];
    // The podcasts arrive before the answer that speaks of them.
    if (!_isClosed) [self tell:nil];
    if (batch.completion) dispatch_async(dispatch_get_main_queue(), ^{ batch.completion(batch.result); });
}

/**
 Loads and reads a feed. A feed that says it has moved is read at its new place, where that works.

 @param state What is known about the last time.
 @param then  Called on the queue with the state for the next time.
 */
- (void)read:(LWFeedState *)state then:(LWFeedHandler)then {
    [self load:state then:^(LWFeed *feed, LWFeedState *latest, NSError *error) {
        NSURL *moved = feed.movedTo;
        if (!moved || [LWFeedKey(moved.absoluteString) isEqualToString:LWFeedKey(latest.feed.absoluteString)]) return then(feed, latest, error);

        LWFeedState *next = LWFeedState.new;
        next.feed = moved;
        [self load:next then:^(LWFeed *other, LWFeedState *otherState, NSError *otherError) {
            BOOL isThere = other.episodes.count > 0;
            then(isThere ? other : feed, isThere ? otherState : latest, nil);
        }];
    }];
}

- (void)load:(LWFeedState *)state then:(LWFeedHandler)then {
    dispatch_queue_t queue = _queue;
    [_loader loadAddress:state.feed etag:state.etag modified:state.modified largest:LWFeedLargestSize completion:^(LWWebFile *file, NSError *problem) {
        // The loader goes on with other files whilst this one is read.
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
            @autoreleasepool {
                NSError *error = problem;
                LWFeed *feed = nil;
                LWFeedState *latest = LWFeedState.new;
                latest.feed = file.lastingAddress ?: state.feed;
                latest.etag = file.etag ?: (file && !file.data ? state.etag : nil);
                latest.modified = file.modified ?: (file && !file.data ? state.modified : nil);
                latest.digest = file.data ? DigestOf(file.data) : state.digest;
                // Relative addresses change their meaning with the place of the feed.
                BOOL isSame = [latest.digest isEqual:state.digest] && [latest.feed isEqual:state.feed];
                if (file.data && !isSame) feed = [LWFeed feedWithData:file.data address:file.address error:&error];
                dispatch_async(queue, ^{ then(feed, latest, error); });
            }
        });
    }];
}

// MARK: - Episodes

/// Asks the database and answers on the main thread.
- (void)ask:(id (^)(LWEpisodeStore *store))question then:(void (^)(id answer))completion {
    dispatch_async(_queue, dispatch_block_create_with_qos_class(DISPATCH_BLOCK_ENFORCE_QOS_CLASS, QOS_CLASS_USER_INITIATED, 0, ^{
        id answer = question(self->_store);
        [self repairIfNeeded];
        dispatch_async(dispatch_get_main_queue(), ^{ completion(answer); });
    }));
}

- (void)loadEpisodesOfPodcast:(NSString *)identifier completion:(void (^)(NSArray<LWEpisode *> *))completion {
    [self ask:^(LWEpisodeStore *store) { return [store episodesOfPodcast:identifier]; } then:completion];
}

- (void)loadEpisodesSince:(NSDate *)date limit:(NSUInteger)limit completion:(void (^)(NSArray<LWEpisode *> *))completion {
    [self ask:^(LWEpisodeStore *store) { return [store episodesSince:date limit:limit]; } then:completion];
}

- (void)loadEpisode:(int64_t)number completion:(void (^)(LWEpisode *))completion {
    [self ask:^(LWEpisodeStore *store) { return [store episodeWithNumber:number]; } then:completion];
}

- (void)findEpisodes:(NSString *)text limit:(NSUInteger)limit completion:(void (^)(NSArray<LWEpisode *> *))completion {
    [self ask:^(LWEpisodeStore *store) { return [store episodesMatching:text limit:limit]; } then:completion];
}

@end
