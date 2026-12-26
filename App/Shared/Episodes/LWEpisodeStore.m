//
//  LWEpisodeStore.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <CommonCrypto/CommonDigest.h>
#import "LWDatabase.h"
#import "LWEpisodeStore.h"
#import "LWPodcastID.h"
#import "Macros.h"

const NSTimeInterval LWFeedInterval = 30 * 60;
/// The longest wait after many failures, in seconds.
static const NSTimeInterval kLongestWait = 24 * 3600;
static NSString *const kFileName = @"Episodes.sqlite";

/// What every list of episodes reads, in the order of `EpisodeFrom`.
#define EPISODE_COLUMNS @"e.number, e.podcast, e.guid, e.title, e.date, COALESCE(l.length, e.duration), e.audio, e.audio_bytes, e.website, e.cover, e.listed, e.persons, l.position, l.heard, SUBSTR(e.text, 1, 400)"
/// What was heard of an episode `e`, if anything.
#define LISTENING @" LEFT JOIN listening l ON l.episode = e.number"

@implementation LWFeedState
- (NSURL *)place { return self.moved ?: self.feed; }
@end

// MARK: - Values

static id OrNull(id value) { return value ?: NSNull.null; }
static NSURL *AddressFrom(NSString *text) { return text ? [NSURL URLWithString:text] : nil; }
static NSDate *DateFrom(NSNumber *seconds) { return seconds ? [NSDate dateWithTimeIntervalSince1970:seconds.doubleValue] : nil; }
static NSNumber *SecondsFrom(NSDate *date) { return date ? @(date.timeIntervalSince1970) : nil; }

/// Lists inside of an episode are never searched on their own, so they stand in one field.
static NSString *JSONFrom(NSArray *list) {
    if (!list.count) return nil;
    NSData *data = [NSJSONSerialization dataWithJSONObject:list options:NSJSONWritingWithoutEscapingSlashes error:nil];
    return [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
}

static NSArray *ListFrom(NSString *json) {
    NSData *data = [json dataUsingEncoding:NSUTF8StringEncoding];
    id list = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
    return [list isKindOfClass:NSArray.class] ? list : @[];
}

static NSString *LinksText(LWEpisode *episode) {
    NSMutableArray *list = NSMutableArray.new;
    for (LWEpisodeLink *link in episode.links) [list addObject:@[link.title, link.address.absoluteString]];
    return JSONFrom(list);
}

static NSString *ChaptersText(LWEpisode *episode) {
    NSMutableArray *list = NSMutableArray.new;
    for (LWEpisodeChapter *chapter in episode.chapters) [list addObject:@[@(chapter.start), chapter.title, chapter.address.absoluteString ?: @""]];
    return JSONFrom(list);
}

/// The first sentence of a description that begins with this text, or what there is of it.
static NSString *SummaryOf(NSString *text) {
    __block NSString *summary = @"";
    NSCharacterSet *spaces = NSCharacterSet.whitespaceAndNewlineCharacterSet;
    [text enumerateLinesUsingBlock:^(NSString *line, BOOL *stop) {
        line = [line stringByTrimmingCharactersInSet:spaces];
        if (!line.length) return;
        *stop = YES;
        summary = line;
        [line enumerateSubstringsInRange:NSMakeRange(0, line.length) options:NSStringEnumerationBySentences usingBlock:^(NSString *sentence, NSRange range, NSRange enclosing, BOOL *end) {
            summary = [sentence stringByTrimmingCharactersInSet:spaces];
            *end = YES;
        }];
    }];
    return summary;
}

static LWEpisode *EpisodeFrom(LWDatabaseRow *row) {
    LWEpisode *episode = LWEpisode.new;
    episode.number = [row numberAt:0].longLongValue;
    episode.podcastID = [row textAt:1];
    episode.guid = [row textAt:2];
    episode.title = [row textAt:3];
    episode.date = DateFrom([row numberAt:4]);
    episode.duration = [row numberAt:5].doubleValue;
    episode.audio = AddressFrom([row textAt:6]);
    episode.audioBytes = [row numberAt:7].longLongValue;
    episode.website = AddressFrom([row textAt:8]);
    episode.cover = AddressFrom([row textAt:9]);
    episode.listed = [row numberAt:10].boolValue;
    NSString *persons = [row textAt:11];
    if (persons.length) episode.persons = [persons componentsSeparatedByString:@"\n"];
    episode.position = [row numberAt:12].doubleValue;
    episode.heard = [row numberAt:13].boolValue;
    episode.summary = SummaryOf([row textAt:14]);
    return episode;
}

/// What of an episode comes from the feed, in the order of the columns from `guid` to `transcript_type`.
static NSArray *ValuesOf(LWEpisode *episode) {
    return @[episode.guid, episode.title, OrNull(SecondsFrom(episode.date)), @(episode.duration), episode.audio.absoluteString, LWAudioKey(episode.audio), @(episode.audioBytes),
             OrNull(episode.website.absoluteString), OrNull(episode.cover.absoluteString), [episode.persons componentsJoinedByString:@"\n"], episode.text ?: @"",
             OrNull(LinksText(episode)), OrNull(ChaptersText(episode)), OrNull(episode.chaptersFile.absoluteString), OrNull(episode.transcript.absoluteString),
             OrNull(episode.transcriptType)];
}

/// Tells one state of an episode from another without reading all of it back.
static NSData *DigestOf(NSArray *values) {
    NSData *text = [[values componentsJoinedByString:@"\x1F"] dataUsingEncoding:NSUTF8StringEncoding allowLossyConversion:YES];
    NSMutableData *digest = [NSMutableData dataWithLength:CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(text.bytes, (CC_LONG)text.length, digest.mutableBytes);
    return [digest subdataWithRange:NSMakeRange(0, 16)];
}

/// An episode as it is stored, as far as comparing needs it.
@interface LWStoredEpisode : NSObject
@property (nonatomic) int64_t number;
@property (nonatomic, copy) NSString *guid;
@property (nonatomic, copy) NSData *digest;
@property (nonatomic) BOOL isListed;
@end

@implementation LWStoredEpisode
@end

/// Two episodes with the same title and date are the same one, even if its guid and its file have changed.
static NSString *TitleKey(NSString *title, NSNumber *date) { return date ? [NSString stringWithFormat:@"%lld %@", date.longLongValue, title] : nil; }

@implementation LWEpisodeStore {
    NSURL *_folder, *_setAside;
    LWDatabase *_database;
}

+ (NSArray<NSString *> *)migrations {
    return @[
        @"CREATE TABLE podcast ("
         "  id TEXT PRIMARY KEY NOT NULL, feed TEXT NOT NULL, feed_key TEXT NOT NULL UNIQUE, name TEXT NOT NULL, text TEXT NOT NULL DEFAULT '', creator TEXT NOT NULL DEFAULT '',"
         "  language TEXT, website TEXT, cover TEXT, locked INTEGER NOT NULL DEFAULT 0,"
         // When the listener changed it last. A later choice of another device can win that way, also one to stop following.
         "  subscribed INTEGER NOT NULL DEFAULT 0, subscribed_changed REAL, live INTEGER NOT NULL DEFAULT 0,"
         // Where the feed was read last if not at its own address, and whether that one no longer answers.
         "  moved TEXT, away INTEGER NOT NULL DEFAULT 0,"
         // Whether the feed has named an ID. Only the first one counts.
         "  named INTEGER NOT NULL DEFAULT 0,"
         "  etag TEXT, modified TEXT, digest BLOB, failures INTEGER NOT NULL DEFAULT 0, next_check REAL NOT NULL DEFAULT 0"
         ") WITHOUT ROWID;"
         // Former IDs and the registrations of live podcasts.
         "CREATE TABLE other_name (name TEXT PRIMARY KEY NOT NULL, podcast TEXT NOT NULL REFERENCES podcast(id) ON UPDATE CASCADE ON DELETE CASCADE) WITHOUT ROWID;"
         "CREATE INDEX other_name_podcast ON other_name(podcast);"
         "CREATE TABLE episode ("
         "  number INTEGER PRIMARY KEY AUTOINCREMENT, podcast TEXT NOT NULL REFERENCES podcast(id) ON UPDATE CASCADE ON DELETE CASCADE,"
         // The date where the feed names one, or else that of the episode beside it.
         "  placed REAL NOT NULL, listed INTEGER NOT NULL DEFAULT 1, digest BLOB NOT NULL,"
         "  guid TEXT NOT NULL, title TEXT NOT NULL, date REAL, duration REAL NOT NULL, audio TEXT NOT NULL, audio_key TEXT NOT NULL, audio_bytes INTEGER NOT NULL,"
         "  website TEXT, cover TEXT, persons TEXT NOT NULL, text TEXT NOT NULL, links TEXT, chapters TEXT, chapters_file TEXT, transcript TEXT, transcript_type TEXT,"
         "  UNIQUE (podcast, guid)"
         ");"
         "CREATE INDEX episode_podcast_placed ON episode(podcast, placed);"
         "CREATE INDEX episode_placed ON episode(placed);"
         "CREATE VIRTUAL TABLE episode_search USING fts5(title, persons, text, content='episode', content_rowid='number', tokenize='unicode61 remove_diacritics 2');"
         "CREATE TRIGGER episode_added AFTER INSERT ON episode BEGIN"
         "  INSERT INTO episode_search(rowid, title, persons, text) VALUES (new.number, new.title, new.persons, new.text); END;"
         "CREATE TRIGGER episode_removed AFTER DELETE ON episode BEGIN"
         "  INSERT INTO episode_search(episode_search, rowid, title, persons, text) VALUES ('delete', old.number, old.title, old.persons, old.text); END;"
         "CREATE TRIGGER episode_changed AFTER UPDATE OF title, persons, text ON episode BEGIN"
         "  INSERT INTO episode_search(episode_search, rowid, title, persons, text) VALUES ('delete', old.number, old.title, old.persons, old.text);"
         "  INSERT INTO episode_search(rowid, title, persons, text) VALUES (new.number, new.title, new.persons, new.text); END;",

        // What was heard stands apart from what a feed brings. The length is the one known while playing, which is mostly measured.
        @"CREATE TABLE listening ("
         "  episode INTEGER PRIMARY KEY REFERENCES episode(number) ON DELETE CASCADE, position REAL NOT NULL, length REAL, heard INTEGER NOT NULL, changed REAL NOT NULL"
         ");"
         "CREATE INDEX listening_started ON listening(changed) WHERE position > 0;",

        // Tells since when a feed can no longer be read.
        @"ALTER TABLE podcast ADD COLUMN updated REAL"
    ];
}

- (instancetype)initWithFolder:(NSURL *)folder {
    if (!(self = [super init])) return nil;
    _folder = [folder copy];
    [NSFileManager.defaultManager createDirectoryAtURL:folder withIntermediateDirectories:YES attributes:nil error:nil];
    [self open];
    return self;
}

// MARK: - The file

- (NSURL *)file { return [_folder URLByAppendingPathComponent:kFileName]; }

- (void)open {
    NSError *error = nil;
    _database = [LWDatabase databaseWithFile:self.file migrations:LWEpisodeStore.migrations error:&error];
    _newer = [error.domain isEqualToString:LWDatabaseErrorDomain] && error.code == LWDatabaseErrorNewer;
    if (_database || !LWDatabaseIsDamaged(error)) return;
    [self setFileAside];
    _database = [LWDatabase databaseWithFile:self.file migrations:LWEpisodeStore.migrations error:&error];
}

/// Renames the database and what belongs to it. Nothing is deleted, because somebody may still read it.
- (void)setFileAside {
    [self close];
    NSString *name = [NSString stringWithFormat:@"Episodes-damaged-%.0f-%@.sqlite", NSDate.date.timeIntervalSince1970, [NSUUID.UUID.UUIDString substringToIndex:4]];
    _setAside = [_folder URLByAppendingPathComponent:name];
    for (NSString *part in @[@"", @"-wal", @"-shm"]) {
        NSURL *from = [_folder URLByAppendingPathComponent:[kFileName stringByAppendingString:part]];
        [NSFileManager.defaultManager moveItemAtURL:from toURL:[_folder URLByAppendingPathComponent:[name stringByAppendingString:part]] error:nil];
    }
    LWLogError(@"the damaged database was put aside as %@", name);
}

- (BOOL)isOpen { return _database != nil; }

- (NSURL *)takeFileSetAside {
    NSURL *file = _setAside;
    _setAside = nil;
    return file;
}

- (BOOL)replaceIfDamaged {
    if (!_database.isDamaged) return NO;
    [self setFileAside];
    [self open];
    return YES;
}

- (void)close {
    [_database close];
    _database = nil;
}

// MARK: - Podcasts

/// The first field of the first row.
- (NSString *)textFor:(NSString *)statement with:(NSArray *)values {
    __block NSString *text = nil;
    [_database ask:statement with:values row:^(LWDatabaseRow *row) { text = text ?: [row textAt:0]; }];
    return text;
}

- (NSString *)presentID:(NSString *)identifier {
    return [self textFor:@"SELECT id FROM podcast WHERE id = ?" with:@[identifier]] ?: [self textFor:@"SELECT podcast FROM other_name WHERE name = ?" with:@[identifier]];
}

- (NSArray<LWLibraryPodcast *> *)podcasts {
    NSMutableArray<LWLibraryPodcast *> *podcasts = NSMutableArray.new;
// Without a date nobody knows whether an episode is new. Else a whole archive would be.
#define UNHEARD " FROM episode e LEFT JOIN listening l ON l.episode = e.number WHERE e.podcast = podcast.id AND e.placed >= ?1 AND e.date IS NOT NULL AND NOT COALESCE(l.heard, 0)"
    BOOL isRead = [_database ask:@"SELECT id, feed, name, text, creator, language, website, cover, locked, subscribed, failures, moved, away, (SELECT MAX(placed) FROM episode WHERE podcast = podcast.id),"
                    " (SELECT COUNT(*)" UNHEARD "), (SELECT e.title" UNHEARD " ORDER BY e.placed DESC, e.number LIMIT 1), updated"
                    " FROM podcast WHERE subscribed OR live" with:@[@(NSDate.date.timeIntervalSince1970 - LWNewEpisodeAge)] row:^(LWDatabaseRow *row) {
        LWLibraryPodcast *podcast = LWLibraryPodcast.new;
        podcast.identifier = [row textAt:0];
        podcast.feed = AddressFrom([row textAt:1]);
        podcast.name = [row textAt:2];
        podcast.text = [row textAt:3];
        podcast.creator = [row textAt:4];
        podcast.language = [row textAt:5];
        podcast.website = AddressFrom([row textAt:6]);
        podcast.cover = AddressFrom([row textAt:7]);
        podcast.locked = [row numberAt:8].boolValue;
        podcast.subscribed = [row numberAt:9].boolValue;
        podcast.failures = [row numberAt:10].integerValue;
        podcast.moved = AddressFrom([row textAt:11]);
        podcast.away = [row numberAt:12].boolValue;
        podcast.latest = DateFrom([row numberAt:13]);
        podcast.unheard = [row numberAt:14].unsignedIntegerValue;
        podcast.latestUnheard = [row textAt:15];
        podcast.updated = DateFrom([row numberAt:16]);
        [podcasts addObject:podcast];
    }];
    return isRead ? podcasts : nil;
}

- (NSDictionary<NSString *, NSString *> *)otherNames {
    NSMutableDictionary *names = NSMutableDictionary.new;
    [_database ask:@"SELECT name, podcast FROM other_name" with:@[] row:^(LWDatabaseRow *row) { names[[row textAt:0]] = [row textAt:1]; }];
    return names;
}

- (NSDictionary<NSString *, NSString *> *)feedOwners {
    NSMutableDictionary *owners = NSMutableDictionary.new;
    [_database ask:@"SELECT feed_key, id FROM podcast" with:@[] row:^(LWDatabaseRow *row) { owners[[row textAt:0]] = [row textAt:1]; }];
    return owners;
}

- (BOOL)isEmpty {
    __block BOOL isEmpty = YES;
    return [_database ask:@"SELECT 1 FROM podcast LIMIT 1" with:@[] row:^(LWDatabaseRow *row) { isEmpty = NO; }] && isEmpty;
}

/// Finds the podcast of a feed or adds it without following it.
- (NSString *)podcastOfFeed:(NSURL *)feed name:(NSString *)name {
    NSString *address = feed.absoluteString, *key = LWFeedKey(address);
    if (!key) return nil;
    NSString *known = [self textFor:@"SELECT id FROM podcast WHERE feed_key = ?" with:@[key]];
    if (known) return known;

    NSString *identifier = LWPodcastID(nil, address);
    // A feed can name the ID that belongs to the address of another one.
    if ([self presentID:identifier]) identifier = NSUUID.UUID.UUIDString.lowercaseString;
    BOOL isAdded = [_database run:@"INSERT INTO podcast (id, feed, feed_key, name) VALUES (?, ?, ?, ?)" with:@[identifier, address, key, name.length ? name : feed.host ?: address]];
    return isAdded ? identifier : nil;
}

- (BOOL)restorePodcasts:(NSArray<LWLibraryPodcast *> *)podcasts {
    return [_database transaction:^BOOL {
        for (LWLibraryPodcast *podcast in podcasts) {
            NSString *address = podcast.feed.absoluteString, *key = LWFeedKey(address);
            BOOL isNamed = ![podcast.identifier isEqualToString:LWPodcastID(nil, address)];
            if (![self->_database run:@"INSERT OR IGNORE INTO podcast (id, feed, feed_key, name, moved, named, subscribed, subscribed_changed) VALUES (?, ?, ?, ?, ?, ?, 1, ?)"
                                 with:@[podcast.identifier, address, key, podcast.name, OrNull(podcast.moved.absoluteString), @(isNamed), SecondsFrom(NSDate.date)]]) return NO;
        }
        return YES;
    }];
}

- (NSString *)subscribeToFeed:(NSURL *)feed name:(NSString *)name added:(BOOL *)isAdded {
    __block NSString *identifier = nil;
    __block BOOL wasAdded = NO;
    BOOL isKept = [_database transaction:^BOOL {
        identifier = [self podcastOfFeed:feed name:name];
        if (!identifier) return NO;
        BOOL isDone = [self->_database run:@"UPDATE podcast SET subscribed = 1, subscribed_changed = ?, next_check = 0 WHERE id = ? AND NOT subscribed"
                                      with:@[SecondsFrom(NSDate.date), identifier]];
        wasAdded = self->_database.changedRows > 0;
        return isDone;
    }];
    if (isAdded) *isAdded = isKept && wasAdded;
    return isKept ? identifier : nil;
}

- (void)unsubscribe:(NSString *)identifier {
    [_database run:@"UPDATE podcast SET subscribed = 0, subscribed_changed = ? WHERE id = ? AND subscribed" with:@[SecondsFrom(NSDate.date), [self presentID:identifier] ?: @""]];
}

- (void)followRegistrations:(NSDictionary<NSString *, NSURL *> *)feeds {
    [_database transaction:^BOOL {
        [self->_database run:@"UPDATE podcast SET live = 0 WHERE live" with:@[]];
        NSMutableSet<NSString *> *keys = NSMutableSet.new;
        for (NSURL *feed in feeds.allValues) [keys addObject:LWFeedKey(feed.absoluteString) ?: @""];
        for (NSString *registration in feeds) {
            if (![self moveRegistration:registration to:feeds[registration] beside:keys]) return NO;
            NSString *identifier = [self podcastOfFeed:feeds[registration] name:nil];
            if (!identifier) return NO;
            [self->_database run:@"UPDATE podcast SET live = 1 WHERE id = ?" with:@[identifier]];
            [self->_database run:@"INSERT INTO other_name (name, podcast) VALUES (?, ?) ON CONFLICT (name) DO UPDATE SET podcast = excluded.podcast WHERE podcast <> excluded.podcast"
                            with:@[registration, identifier]];
        }
        return YES;
    }];
}

/// A live podcast whose owner enters another feed stays the same podcast, unless the former feed is still followed.
/// @param keys The `LWFeedKey` of every feed that is followed through the account.
- (BOOL)moveRegistration:(NSString *)registration to:(NSURL *)feed beside:(NSSet<NSString *> *)keys {
    NSString *address = feed.absoluteString, *key = LWFeedKey(address);
    NSString *former = [self textFor:@"SELECT feed_key FROM podcast WHERE id = (SELECT podcast FROM other_name WHERE name = ?)" with:@[registration]];
    if (!former || [keys containsObject:former]) return YES;
    return [_database run:@"UPDATE podcast SET feed = ?1, feed_key = ?2, moved = NULL, away = 0, etag = NULL, modified = NULL, digest = NULL, next_check = 0"
                                  " WHERE id = (SELECT podcast FROM other_name WHERE name = ?3) AND NOT subscribed"
                                  " AND NOT EXISTS (SELECT 1 FROM podcast WHERE feed_key = ?2)" with:@[address, key, registration]];
}

- (NSArray<NSString *> *)podcastsDueAt:(NSDate *)date {
    NSMutableArray<NSString *> *identifiers = NSMutableArray.new;
    [_database ask:@"SELECT id FROM podcast WHERE (subscribed OR live) AND next_check <= ? ORDER BY next_check" with:@[SecondsFrom(date)]
               row:^(LWDatabaseRow *row) { [identifiers addObject:[row textAt:0]]; }];
    return identifiers;
}

- (LWFeedState *)stateOfFeed:(NSString *)identifier {
    __block LWFeedState *state = nil;
    [_database ask:@"SELECT feed, etag, modified, digest, moved FROM podcast WHERE id = ?" with:@[[self presentID:identifier] ?: @""] row:^(LWDatabaseRow *row) {
        state = LWFeedState.new;
        state.feed = AddressFrom([row textAt:0]);
        state.etag = [row textAt:1];
        state.modified = [row textAt:2];
        state.digest = [row dataAt:3];
        state.moved = AddressFrom([row textAt:4]);
    }];
    return state;
}

// MARK: - What a feed brought

- (void)noteUnchanged:(NSString *)identifier state:(LWFeedState *)state nextAt:(NSDate *)date {
    [_database transaction:^BOOL {
        NSString *present = [self presentID:identifier];
        return present && [self keepState:state ofPodcast:present nextAt:date];
    }];
}

- (void)noteFailure:(NSString *)identifier at:(NSDate *)date {
    NSString *present = [self presentID:identifier] ?: @"";
    // Twice as long after each failure, up to a day.
    [_database run:@"UPDATE podcast SET failures = failures + 1, next_check = ? + MIN(?, ? * (2 << MIN(failures, 10))) WHERE id = ?"
              with:@[SecondsFrom(date), @(kLongestWait), @(LWFeedInterval), present]];
}

/// Keeps the marks of a feed and where it was read. Its own address never changes, so a podcast can always go back.
- (BOOL)keepState:(LWFeedState *)state ofPodcast:(NSString *)identifier nextAt:(NSDate *)date {
    return [_database run:@"UPDATE podcast SET moved = ?, away = ?, etag = ?, modified = ?, digest = ?, failures = 0, updated = ?, next_check = ? WHERE id = ?"
                     with:@[OrNull(state.moved.absoluteString), @(state.isAway), OrNull(state.etag), OrNull(state.modified), OrNull(state.digest), SecondsFrom(NSDate.date), SecondsFrom(date), identifier]];
}

/**
 Gives a podcast the first ID its feed names.

 Anybody can write the ID of somebody else into a feed. So one that is taken already stays with its podcast, and this one
 keeps the ID of its address.

 @param feed       The feed.
 @param identifier The present ID.
 @return The ID from now on, or `nil` after a failure.
 */
- (NSString *)identify:(LWFeed *)feed ofPodcast:(NSString *)identifier {
    NSString *named = feed.guid ? LWPodcastID(feed.guid, nil) : nil;
    if (!named) return identifier;
    if (![_database run:@"UPDATE podcast SET named = 1 WHERE id = ? AND NOT named" with:@[identifier]]) return nil;
    if (!_database.changedRows || [self presentID:named]) return identifier;

    BOOL isRenamed = [_database run:@"UPDATE podcast SET id = ? WHERE id = ?" with:@[named, identifier]] &&
                     [_database run:@"INSERT OR REPLACE INTO other_name (name, podcast) VALUES (?, ?)" with:@[identifier, named]];
    return isRenamed ? named : nil;
}

- (NSString *)keepFeed:(LWFeed *)feed ofPodcast:(NSString *)identifier state:(LWFeedState *)state nextAt:(NSDate *)date {
    __block NSString *result = nil;
    BOOL isKept = [_database transaction:^BOOL {
        NSString *present = [self presentID:identifier];
        result = present ? [self identify:feed ofPodcast:present] : nil;
        return result && [self keepState:state ofPodcast:result nextAt:date] && [self keepFieldsOf:feed forPodcast:result] && [self keepEpisodesOf:feed forPodcast:result];
    }];
    return isKept ? result : nil;
}

- (BOOL)keepFieldsOf:(LWFeed *)feed forPodcast:(NSString *)identifier {
    // A feed that broke off before a field says nothing about it.
    return [_database run:@"UPDATE podcast SET name = CASE WHEN ?1 = '' THEN name ELSE ?1 END, text = CASE WHEN ?2 = '' THEN text ELSE ?2 END,"
                           " creator = CASE WHEN ?3 = '' THEN creator ELSE ?3 END, language = COALESCE(?4, language), website = COALESCE(?5, website),"
                           " cover = COALESCE(?6, cover), locked = ?7 WHERE id = ?8"
                     with:@[feed.title, feed.text, feed.creator, OrNull(feed.language), OrNull(feed.website.absoluteString), OrNull(feed.cover.absoluteString), @(feed.isLocked), identifier]];
}

- (BOOL)keepEpisodesOf:(LWFeed *)feed forPodcast:(NSString *)identifier {
    if (!feed.episodes.count) return YES;

    NSMutableDictionary<NSString *, LWStoredEpisode *> *byGuid = NSMutableDictionary.new, *byFile = NSMutableDictionary.new, *byTitle = NSMutableDictionary.new;
    [_database ask:@"SELECT number, guid, digest, listed, audio_key, title, date FROM episode WHERE podcast = ?" with:@[identifier] row:^(LWDatabaseRow *row) {
        LWStoredEpisode *stored = LWStoredEpisode.new;
        stored.number = [row numberAt:0].longLongValue;
        stored.guid = [row textAt:1];
        stored.digest = [row dataAt:2];
        stored.isListed = [row numberAt:3].boolValue;
        byGuid[stored.guid] = stored;
        byFile[[row textAt:4]] = stored;
        NSString *key = TitleKey([row textAt:5], [row numberAt:6]);
        if (key) byTitle[key] = stored;
    }];

    // Whoever is named by its guid is never mistaken for another episode.
    NSSet<NSString *> *named = [NSSet setWithArray:[feed.episodes valueForKey:@"guid"]];
    NSMutableSet<NSNumber *> *seen = NSMutableSet.new;
    NSTimeInterval placed = NSDate.date.timeIntervalSince1970;
    for (LWEpisode *episode in feed.episodes) if (episode.date) {
        placed = episode.date.timeIntervalSince1970;
        break;
    }
    for (LWEpisode *episode in feed.episodes) @autoreleasepool {
        if (episode.date) placed = episode.date.timeIntervalSince1970;
        LWStoredEpisode *stored = byGuid[episode.guid];
        if (!stored) {
            NSString *title = TitleKey(episode.title, SecondsFrom(episode.date));
            for (LWStoredEpisode *other in @[byFile[LWAudioKey(episode.audio)] ?: NSNull.null, (title ? byTitle[title] : nil) ?: NSNull.null]) {
                if ((id)other == NSNull.null || [named containsObject:other.guid] || [seen containsObject:@(other.number)]) continue;
                stored = other;
                break;
            }
        }
        NSArray *values = ValuesOf(episode);
        NSData *digest = DigestOf(values);
        if (!stored) {
            if (![_database run:@"INSERT INTO episode (podcast, placed, digest, guid, title, date, duration, audio, audio_key, audio_bytes, website, cover, persons, text, links,"
                                 " chapters, chapters_file, transcript, transcript_type) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)"
                           with:[@[identifier, @(placed), digest] arrayByAddingObjectsFromArray:values]]) return NO;
            continue;
        }
        [seen addObject:@(stored.number)];
        if (stored.isListed && [stored.digest isEqualToData:digest]) continue;
        if (![_database run:@"UPDATE episode SET placed = CASE WHEN ? THEN ? ELSE placed END, listed = 1, digest = ?, guid = ?, title = ?, date = ?, duration = ?, audio = ?, audio_key = ?,"
                             " audio_bytes = ?, website = ?, cover = ?, persons = ?, text = ?, links = ?, chapters = ?, chapters_file = ?, transcript = ?, transcript_type = ? WHERE number = ?"
                       with:[[@[@(episode.date != nil), @(placed), digest] arrayByAddingObjectsFromArray:values] arrayByAddingObject:@(stored.number)]]) return NO;
    }
    if (!feed.isComplete) return YES;
    for (LWStoredEpisode *stored in byGuid.allValues) {
        if (!stored.isListed || [seen containsObject:@(stored.number)]) continue;
        if (![_database run:@"UPDATE episode SET listed = 0 WHERE number = ?" with:@[@(stored.number)]]) return NO;
    }
    return YES;
}

// MARK: - Episodes

- (NSArray<LWEpisode *> *)episodesFor:(NSString *)statement with:(NSArray *)values {
    NSMutableArray<LWEpisode *> *episodes = NSMutableArray.new;
    [_database ask:statement with:values row:^(LWDatabaseRow *row) { [episodes addObject:EpisodeFrom(row)]; }];
    return episodes;
}

- (NSArray<LWEpisode *> *)episodesOfPodcast:(NSString *)identifier {
    return [self episodesFor:@"SELECT " EPISODE_COLUMNS @" FROM episode e" LISTENING @" WHERE e.podcast = ? ORDER BY e.placed DESC, e.number" with:@[[self presentID:identifier] ?: @""]];
}

- (NSArray<LWEpisode *> *)episodesSince:(NSDate *)date limit:(NSUInteger)limit {
    return [self episodesFor:@"SELECT " EPISODE_COLUMNS @" FROM episode e CROSS JOIN podcast p ON p.id = e.podcast" LISTENING @" WHERE e.placed >= ? AND e.date IS NOT NULL AND NOT COALESCE(l.heard, 0) AND (p.subscribed OR p.live)"
                              " ORDER BY e.placed DESC, e.number LIMIT ?" with:@[SecondsFrom(date), @(limit)]];
}

- (NSArray<LWEpisode *> *)startedEpisodesWithLimit:(NSUInteger)limit {
    return [self episodesFor:@"SELECT " EPISODE_COLUMNS @" FROM listening l JOIN episode e ON e.number = l.episode JOIN podcast p ON p.id = e.podcast"
                              " WHERE l.position > 0 AND (p.subscribed OR p.live) ORDER BY l.changed DESC LIMIT ?" with:@[@(limit)]];
}

- (BOOL)keepListeningOf:(LWEpisode *)episode at:(NSDate *)date {
    return [_database run:@"INSERT INTO listening (episode, position, length, heard, changed) SELECT number, ?, NULLIF(?, 0), ?, ? FROM episode WHERE number = ?"
                           " ON CONFLICT (episode) DO UPDATE SET position = excluded.position, length = COALESCE(excluded.length, length),"
                           " heard = MAX(heard, excluded.heard), changed = excluded.changed"
                     with:@[@(episode.position), @(episode.duration), @(episode.isHeard), SecondsFrom(date), @(episode.number)]] && _database.changedRows > 0;
}

- (LWEpisode *)episodeWithNumber:(int64_t)number {
    __block LWEpisode *episode = nil;
    [_database ask:@"SELECT " EPISODE_COLUMNS @", e.text, e.links, e.chapters, e.chapters_file, e.transcript, e.transcript_type FROM episode e" LISTENING @" WHERE e.number = ?" with:@[@(number)]
               row:^(LWDatabaseRow *row) {
        episode = EpisodeFrom(row);
        episode.text = [row textAt:15];
        NSMutableArray<LWEpisodeLink *> *links = NSMutableArray.new;
        for (NSArray<NSString *> *link in ListFrom([row textAt:16])) [links addObject:[[LWEpisodeLink alloc] initWithTitle:link[0] address:[NSURL URLWithString:link[1]]]];
        episode.links = links;
        NSMutableArray<LWEpisodeChapter *> *chapters = NSMutableArray.new;
        for (NSArray *chapter in ListFrom([row textAt:17])) {
            NSURL *address = [chapter[2] length] ? [NSURL URLWithString:chapter[2]] : nil;
            [chapters addObject:[[LWEpisodeChapter alloc] initWithStart:[chapter[0] doubleValue] title:chapter[1] address:address]];
        }
        episode.chapters = chapters;
        episode.chaptersFile = AddressFrom([row textAt:18]);
        episode.transcript = AddressFrom([row textAt:19]);
        episode.transcriptType = [row textAt:20];
    }];
    return episode;
}

- (NSArray<LWEpisode *> *)episodesMatching:(NSString *)text limit:(NSUInteger)limit {
    // Quoted words are never read as operators of the search.
    NSMutableArray<NSString *> *words = NSMutableArray.new;
    for (NSString *word in [text componentsSeparatedByCharactersInSet:NSCharacterSet.alphanumericCharacterSet.invertedSet]) {
        if (word.length && words.count < 10) [words addObject:[NSString stringWithFormat:@"\"%@\"*", word]];
    }
    if (!words.count) return @[];
    // A word in the title counts most, then a name.
    return [self episodesFor:@"SELECT " EPISODE_COLUMNS @" FROM episode_search s JOIN episode e ON e.number = s.rowid JOIN podcast p ON p.id = e.podcast" LISTENING
                              @" WHERE episode_search MATCH ? AND (p.subscribed OR p.live) ORDER BY bm25(episode_search, 10, 5, 1), e.placed DESC LIMIT ?"
                        with:@[[words componentsJoinedByString:@" "], @(limit)]];
}

@end
