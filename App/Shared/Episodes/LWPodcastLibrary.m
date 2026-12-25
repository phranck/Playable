//
//  LWPodcastLibrary.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <CommonCrypto/CommonDigest.h>
#import "EXTScope.h"
#import "LWChaptersFile.h"
#import "LWEpisodeStore.h"
#import "LWFeed.h"
#import "LWPodcastID.h"
#import "LWPodcastLibrary.h"
#import "LWWebAddress.h"
#import "LWWebLoader.h"
#import "Macros.h"

NSNotificationName const LWPodcastLibraryDidChangeNotification = @"LWPodcastLibraryDidChangeNotification";

NSNotificationName const LWPodcastLibraryDidNoteListeningNotification = @"LWPodcastLibraryDidNoteListeningNotification";
NSString *const LWPodcastLibraryEpisodeKey = @"episode";

/// How many feeds are loaded at once.
static const NSUInteger kMostAtOnce = 6;
/// How often is looked for feeds that are due, and how long after the start the first time, in seconds.
static const NSTimeInterval kPulse = 300, kFirstPulse = 3;
/// Many feeds in a row are told together, in seconds.
static const NSTimeInterval kTellingTogether = 0.3;
/// How many files with chapters stay in memory.
static const NSUInteger kMostChapterFiles = 20;
/// Names the followed feeds beside the database, because nothing else brings them back after damage.
static NSString *const kSubscriptionsFile = @"Subscriptions.plist", *const kFormerSubscriptionsFile = @"Subscriptions-former.plist";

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
@property (nonatomic, getter=isNewer) BOOL newer;
@end

@implementation LWPodcastLibrary {
    // On the main thread
    NSTimer *_pulse;
    NSDictionary<NSString *, LWLibraryPodcast *> *_byID;
    NSDictionary<NSString *, NSString *> *_otherNames, *_feedOwners;
    NSDictionary<NSString *, NSURL *> *_registrations;
    /// The chapters out of files by the addresses of those, because sheet and player both ask for them.
    NSCache<NSURL *, NSArray<LWEpisodeChapter *> *> *_chapters;
    /// What was noted since the start, by the number of the episode. It is ahead of the database and of every loaded episode.
    NSMutableDictionary<NSNumber *, LWEpisode *> *_noted;

    // On the queue
    dispatch_queue_t _queue;
    LWEpisodeStore *_store;
    NSURL *_folder;
    LWWebLoader *_loader;
    NSArray<LWLibraryPodcast *> *_known;
    NSArray *_savedSubscriptions;
    /// The feeds of the account by their registrations, as they were named last.
    NSDictionary<NSString *, NSURL *> *_followed;
    NSMutableArray<LWSubscribeBatch *> *_batches;
    /// Podcasts whose feeds are read as soon as there is room, and those that are being read.
    NSMutableOrderedSet<NSString *> *_due;
    NSMutableSet<NSString *> *_reading;
    NSUInteger _running;
    /// Whether the database knows at least what the list of followed feeds knew.
    BOOL _isRestored;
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
    _chapters = NSCache.new;
    _chapters.countLimit = kMostChapterFiles;
    _noted = NSMutableDictionary.new;
    _batches = NSMutableArray.new;
    _due = NSMutableOrderedSet.new;
    _reading = NSMutableSet.new;
    _queue = dispatch_queue_create("work.layered.playable.library", dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL_WITH_AUTORELEASE_POOL, QOS_CLASS_UTILITY, 0));
    dispatch_async(_queue, ^{ [self open]; });
    return self;
}

// MARK: - The database

- (NSURL *)subscriptionsFile { return [_folder URLByAppendingPathComponent:kSubscriptionsFile]; }

/// The list as it was before the last change.
- (NSURL *)formerSubscriptionsFile { return [_folder URLByAppendingPathComponent:kFormerSubscriptionsFile]; }

- (void)open {
    _store = [[LWEpisodeStore alloc] initWithFolder:_folder];
    [self restore];
    [self tell];
}

/// Reads a list as it was saved, or `nil` where there is none.
static NSArray *ListIn(NSURL *file) {
    NSData *data = [NSData dataWithContentsOfURL:file];
    id list = data ? [NSPropertyListSerialization propertyListWithData:data options:NSPropertyListImmutable format:NULL error:nil] : nil;
    return [list isKindOfClass:NSArray.class] ? list : nil;
}

static NSData *DataFrom(NSArray *list) { return [NSPropertyListSerialization dataWithPropertyList:list format:NSPropertyListBinaryFormat_v1_0 options:0 error:nil]; }

/// The podcasts of a saved list.
static NSArray<LWLibraryPodcast *> *PodcastsFrom(NSArray *list) {
    NSMutableArray<LWLibraryPodcast *> *podcasts = NSMutableArray.new;
    for (NSDictionary *each in list) {
        if (![each isKindOfClass:NSDictionary.class]) continue;
        NSString *(^text)(NSString *) = ^NSString *(NSString *key) { return [each[key] isKindOfClass:NSString.class] ? each[key] : nil; };
        LWLibraryPodcast *podcast = LWLibraryPodcast.new;
        podcast.feed = LWWebAddress(text(@"feed"), nil);
        podcast.identifier = text(@"id") ?: LWPodcastID(nil, podcast.feed.absoluteString);
        podcast.name = text(@"name") ?: podcast.feed.host;
        podcast.moved = LWWebAddress(text(@"moved"), nil);
        if (podcast.feed && podcast.identifier) [podcasts addObject:podcast];
    }
    return podcasts;
}

/// Fills an empty database with what was followed before it was lost.
- (void)restore {
    _isRestored = _store.isOpen;
    if (_store.isEmpty) _isRestored = [_store restorePodcasts:PodcastsFrom(ListIn(self.subscriptionsFile) ?: ListIn(self.formerSubscriptionsFile))];
    if (_followed) [_store followRegistrations:_followed];
}

/// Keeps the followed feeds a second time whenever they change. Only what was read without an error gets here.
- (void)saveSubscriptions {
    if (!_isRestored) return;
    NSMutableArray<NSDictionary *> *list = NSMutableArray.new;
    for (LWLibraryPodcast *podcast in _known) {
        if (!podcast.isSubscribed) continue;
        NSMutableDictionary *entry = [@{@"id": podcast.identifier, @"feed": podcast.feed.absoluteString, @"name": podcast.name} mutableCopy];
        entry[@"moved"] = podcast.moved.absoluteString;
        [list addObject:entry];
    }
    [list sortUsingDescriptors:@[[NSSortDescriptor sortDescriptorWithKey:@"feed" ascending:YES]]];
    _savedSubscriptions = _savedSubscriptions ?: ListIn(self.subscriptionsFile);
    if ([list isEqual:_savedSubscriptions]) return;

    BOOL isKept = !_savedSubscriptions || [DataFrom(_savedSubscriptions) writeToURL:self.formerSubscriptionsFile atomically:YES];
    if (isKept && [DataFrom(list) writeToURL:self.subscriptionsFile atomically:YES]) _savedSubscriptions = list;
}

/// Hands the present podcasts to the main thread. Where they cannot be read, those of before stay.
- (void)tell {
    NSArray<LWLibraryPodcast *> *podcasts = _store.podcasts;
    if ([self replaceIfDamaged]) podcasts = _store.podcasts;
    if (podcasts) {
        _known = podcasts;
        [self saveSubscriptions];
    }

    NSDictionary *otherNames = podcasts ? _store.otherNames : nil, *feedOwners = podcasts ? _store.feedOwners : nil;
    NSURL *damaged = [_store takeFileSetAside];
    BOOL isNewer = _store.isNewer;
    NSMutableDictionary *byID = [NSMutableDictionary dictionaryWithCapacity:podcasts.count];
    for (LWLibraryPodcast *podcast in podcasts) byID[podcast.identifier] = podcast;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (podcasts) {
            self.podcasts = podcasts;
            self->_byID = byID;
            self->_otherNames = otherNames;
            self->_feedOwners = feedOwners;
            self.loaded = YES;
        }
        self.newer = isNewer;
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
        if (!self->_isClosed) [self tell];
    });
}

/// Replaces the database once SQLite found it damaged.
/// @return Whether it had to.
- (BOOL)replaceIfDamaged {
    if (![_store replaceIfDamaged]) return NO;
    [self restore];
    return YES;
}

/// Looks for damage after the database was used.
- (void)repairIfNeeded {
    if (_isClosed || ![self replaceIfDamaged]) return;
    [self tell];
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

- (NSString *)identifierOfRegistration:(NSString *)registration feed:(NSURL *)feed {
    return _otherNames[registration] ?: _feedOwners[LWFeedKey(feed.absoluteString) ?: @""];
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
        [self tell];
    });
}

- (void)followRegistrations:(NSDictionary<NSString *, NSURL *> *)feeds {
    NSMutableDictionary *allowed = NSMutableDictionary.new;
    [feeds enumerateKeysAndObjectsUsingBlock:^(NSString *registration, NSURL *feed, BOOL *stop) { allowed[registration] = LWWebAddress(feed.absoluteString, nil); }];
    if ([allowed isEqual:_registrations]) return;
    _registrations = allowed;
    BOOL isStarted = _pulse != nil;
    dispatch_async(_queue, ^{
        self->_followed = allowed;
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
    // Whatever kept the database from opening may be over.
    if (!_store.isOpen) [self open];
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
            NSString *podcast = [self->_store subscribeToFeed:reference.address name:reference.name added:&isAdded];
            if (podcast && feed) [self->_store keepFeed:feed ofPodcast:podcast state:latest nextAt:[NSDate dateWithTimeIntervalSinceNow:LWFeedInterval]];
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
    if (!_isClosed) [self tell];
    if (batch.completion) dispatch_async(dispatch_get_main_queue(), ^{ batch.completion(batch.result); });
}

/**
 Loads and reads a feed.

 Its own address is always asked first, so a podcast is back as soon as its server no longer sends it elsewhere. The place it
 moved to counts for this one reading. Only where the own address fails, the last such place is asked by itself.

 @param state What is known about the last time.
 @param then  Called on the queue with the state for the next time.
 */
- (void)read:(LWFeedState *)state then:(LWFeedHandler)then {
    [self load:state.feed state:state then:^(LWFeed *feed, LWFeedState *latest, NSError *error) {
        if (error && !IsOffline(error) && state.moved) {
            return [self load:state.moved state:state then:^(LWFeed *other, LWFeedState *otherState, NSError *otherError) {
                otherState.away = YES;
                then(other, otherState, otherError ? error : nil);
            }];
        }
        NSURL *moved = feed.movedTo;
        if (!moved || [LWFeedKey(moved.absoluteString) isEqualToString:LWFeedKey(latest.place.absoluteString)]) return then(feed, latest, error);

        [self load:moved state:state then:^(LWFeed *other, LWFeedState *otherState, NSError *otherError) {
            BOOL isThere = !otherError && (!other || other.episodes.count);
            then(isThere ? other : feed, isThere ? otherState : latest, nil);
        }];
    }];
}

/**
 Loads and reads a file.

 @param address Where to ask, which is the address of the feed or a place it moved to.
 @param state   What is known about the last time.
 @param then    Called on the queue.
 */
- (void)load:(NSURL *)address state:(LWFeedState *)state then:(LWFeedHandler)then {
    dispatch_queue_t queue = _queue;
    [_loader loadAddress:address etag:state.etag modified:state.modified largest:LWFeedLargestSize completion:^(LWWebFile *file, NSError *problem) {
        LWFeedState *latest = LWFeedState.new;
        latest.feed = state.feed;
        if (file && ![file.lastingAddress isEqual:state.feed]) latest.moved = file.lastingAddress;
        // Marks and relative addresses mean something else at another place.
        BOOL isSamePlace = [latest.place isEqual:state.place];
        if (file && !file.data && !isSamePlace && (state.etag || state.modified)) {
            LWFeedState *unmarked = LWFeedState.new;
            unmarked.feed = state.feed;
            return [self load:address state:unmarked then:then];
        }
        // The loader goes on with other files whilst this one is read.
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
            @autoreleasepool {
                NSError *error = problem;
                LWFeed *feed = nil;
                BOOL isUnchanged = file && !file.data;
                latest.etag = file.etag ?: isUnchanged ? state.etag : nil;
                latest.modified = file.modified ?: isUnchanged ? state.modified : nil;
                latest.digest = file.data ? DigestOf(file.data) : state.digest;
                BOOL isSame = isSamePlace && [latest.digest isEqual:state.digest];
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

/// Loads episodes. One that was played on in the meantime is brought up to date.
- (void)askForEpisodes:(NSArray<LWEpisode *> *(^)(LWEpisodeStore *store))question then:(void (^)(NSArray<LWEpisode *> *episodes))completion {
    [self ask:question then:^(NSArray<LWEpisode *> *episodes) {
        for (LWEpisode *episode in episodes) [self refreshListeningOf:episode];
        completion(episodes);
    }];
}

- (void)loadEpisodesOfPodcast:(NSString *)identifier completion:(void (^)(NSArray<LWEpisode *> *))completion {
    [self askForEpisodes:^(LWEpisodeStore *store) { return [store episodesOfPodcast:identifier]; } then:completion];
}

- (void)loadEpisodesSince:(NSDate *)date limit:(NSUInteger)limit completion:(void (^)(NSArray<LWEpisode *> *))completion {
    [self askForEpisodes:^(LWEpisodeStore *store) { return [store episodesSince:date limit:limit]; } then:completion];
}

- (void)loadEpisode:(int64_t)number completion:(void (^)(LWEpisode *))completion {
    [self ask:^(LWEpisodeStore *store) { return [store episodeWithNumber:number]; } then:^(LWEpisode *episode) {
        if (episode) [self refreshListeningOf:episode];
        completion(episode);
    }];
}

- (void)loadChaptersOfEpisode:(int64_t)number completion:(void (^)(NSArray<LWEpisodeChapter *> *))completion {
    [self loadEpisode:number completion:^(LWEpisode *episode) {
        NSURL *address = episode.chaptersFile;
        if (episode.chapters.count || !address) return completion(episode.chapters ?: @[]);
        NSArray<LWEpisodeChapter *> *known = [self->_chapters objectForKey:address];
        if (known) return completion(known);

        [self->_loader loadAddress:address etag:nil modified:nil largest:LWChaptersFileLargestSize completion:^(LWWebFile *file, NSError *error) {
            NSArray<LWEpisodeChapter *> *chapters = file.data ? LWChaptersFromFile(file.data, file.address) : @[];
            dispatch_async(dispatch_get_main_queue(), ^{
                if (file.data) [self->_chapters setObject:chapters forKey:address];
                completion(chapters);
            });
        }];
    }];
}

- (void)loadStartedEpisodesWithLimit:(NSUInteger)limit completion:(void (^)(NSArray<LWEpisode *> *))completion {
    [self askForEpisodes:^(LWEpisodeStore *store) { return [store startedEpisodesWithLimit:limit]; } then:completion];
}

- (void)notePosition:(NSTimeInterval)position length:(NSTimeInterval)length ofEpisode:(LWEpisode *)episode {
    BOOL wasHeard = episode.isHeard;
    [episode takePosition:position length:length];
    // The caller may change its episode again before this one is stored.
    LWEpisode *noted = LWEpisode.new;
    noted.number = episode.number;
    noted.podcastID = episode.podcastID;
    noted.guid = episode.guid;
    noted.duration = episode.duration;
    noted.position = episode.position;
    noted.heard = episode.isHeard;
    _noted[@(noted.number)] = noted;
    NSDate *now = NSDate.date;
    dispatch_async(_queue, ^{
        [self->_store keepListeningOf:noted at:now];
        [self repairIfNeeded];
        // Podcasts only count what was heard, so a mere position changes none of them.
        if (noted.isHeard && !wasHeard) [self noteChange];
    });
    [NSNotificationCenter.defaultCenter postNotificationName:LWPodcastLibraryDidNoteListeningNotification object:self userInfo:@{LWPodcastLibraryEpisodeKey: noted}];
}

- (void)refreshListeningOf:(LWEpisode *)episode {
    LWEpisode *noted = _noted[@(episode.number)];
    // A database that was made anew gives its numbers again.
    if ([noted.guid isEqualToString:episode.guid]) [episode takeListeningOf:noted];
}

- (void)finishStoring { dispatch_sync(_queue, ^{}); }

- (void)findEpisodes:(NSString *)text limit:(NSUInteger)limit completion:(void (^)(NSArray<LWEpisode *> *))completion {
    [self askForEpisodes:^(LWEpisodeStore *store) { return [store episodesMatching:text limit:limit]; } then:completion];
}

@end
