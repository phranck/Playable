//
//  LWFeed.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <time.h>
#import <xlocale.h>
#import "LWFeed.h"
#import "LWPlainText.h"
#import "LWWebAddress.h"
#import "Macros.h"

NSErrorDomain const LWFeedErrorDomain = @"LWFeedErrorDomain";
NSErrorUserInfoKey const LWFeedErrorStatusKey = @"LWFeedErrorStatus";
const NSUInteger LWFeedLargestSize = 32 << 20;

static const NSUInteger kDeepest = 64, kMostEpisodes = 10000, kMostPersons = 50, kMostChapters = 1000;
/// The longest text that is read from one element, and what is kept of a description.
static const NSUInteger kLongestElement = 500000, kLongestText = 100000;
/// How long reading one feed may take, in seconds.
static const NSTimeInterval kLongestReading = 20;
static const NSUInteger kLongestGuid = 1000;
/// The longest episode anybody can believe, in seconds.
static const NSTimeInterval kLongestEpisode = 100 * 3600;
/// Nothing before 1995 was a podcast, and nothing from later than two days ahead is one yet.
static const NSTimeInterval kEarliestDate = 788918400, kFarthestDate = 2 * 86400;

NSString *LWAudioKey(NSURL *audio) { return [NSString stringWithFormat:@"%@%@", audio.host.lowercaseString, audio.path]; }

// MARK: - Values

/// Reads `3723`, `62:03` and `1:02:03.5`.
static NSTimeInterval SecondsFrom(NSString *text) {
    NSTimeInterval seconds = 0;
    for (NSString *part in [text componentsSeparatedByString:@":"]) seconds = seconds * 60 + MAX(0, part.doubleValue);
    return isfinite(seconds) && seconds <= kLongestEpisode ? seconds : 0;
}

/// The seconds between a time zone and Greenwich.
static long OffsetFrom(const char *zone) {
    while (*zone == ' ') zone++;
    if (*zone == '+' || *zone == '-') {
        int hours = 0, minutes = 0;
        if (sscanf(zone + 1, "%2d:%2d", &hours, &minutes) < 2 && sscanf(zone + 1, "%2d%2d", &hours, &minutes) < 1) return 0;
        return (*zone == '-' ? -1 : 1) * (hours * 3600L + minutes * 60L);
    }
    static const struct { char name[4]; int hours; } zones[] = {
        {"EST", -5}, {"EDT", -4}, {"CST", -6}, {"CDT", -5}, {"MST", -7}, {"MDT", -6}, {"PST", -8}, {"PDT", -7}, {"CET", 1}, {"MEZ", 1}, {"BST", 1}
    };
    if (strncasecmp(zone, "CEST", 4) == 0 || strncasecmp(zone, "MESZ", 4) == 0) return 7200;
    for (size_t i = 0; i < sizeof zones / sizeof *zones; i++) if (strncasecmp(zone, zones[i].name, 3) == 0) return zones[i].hours * 3600L;
    return 0;
}

/// Reads the dates of RSS and of ISO 8601. The formatters of the system take most of the time a feed needs.
static NSDate *DateFrom(NSString *text) {
    const char *source = text.UTF8String;
    if (!source) return nil;

    struct tm parts = {0};
    int year = 0, month = 0, day = 0, hour = 0, minute = 0, second = 0, end = 0;
    if (sscanf(source, "%4d-%2d-%2d%n", &year, &month, &day, &end) == 3) {
        const char *clock = source + end;
        if (*clock == 'T' || *clock == ' ') {
            end = 0;
            sscanf(clock + 1, "%2d:%2d%n:%2d%n", &hour, &minute, &end, &second, &end);
            clock += end + 1;
            if (*clock == '.') for (clock++; *clock >= '0' && *clock <= '9';) clock++;
        }
        source = clock;
    }
    else {
        const char *comma = strchr(source, ',');
        char name[16] = "";
        end = 0;
        if (sscanf(comma ? comma + 1 : source, "%2d %15s %4d%n", &day, name, &year, &end) != 3) return nil;
        source = (comma ? comma + 1 : source) + end;
        // The first letters in English, and those of German feeds that differ.
        static const char *const names[] = {"jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec", "mär", "mai", "okt", "dez"};
        static const int months[] = {1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 3, 5, 10, 12};
        for (size_t i = 0; i < sizeof months / sizeof *months; i++) if (strncasecmp(name, names[i], strlen(names[i])) == 0) month = months[i];
        if (year < 100) year += year < 70 ? 2000 : 1900;
        end = 0;
        sscanf(source, " %2d:%2d%n:%2d%n", &hour, &minute, &end, &second, &end);
        source += end;
    }
    if (month < 1 || month > 12 || day < 1 || day > 31 || hour < 0 || hour > 24 || minute < 0 || minute > 59 || second < 0 || second > 60) return nil;

    parts.tm_year = year - 1900;
    parts.tm_mon = month - 1;
    parts.tm_mday = day;
    parts.tm_hour = hour;
    parts.tm_min = minute;
    parts.tm_sec = second;
    NSDate *date = [NSDate dateWithTimeIntervalSince1970:(NSTimeInterval)(timegm(&parts) - OffsetFrom(source))];
    BOOL isPlausible = date.timeIntervalSince1970 >= kEarliestDate && date.timeIntervalSinceNow <= kFarthestDate;
    return isPlausible ? date : nil;
}

/// How well a kind of transcript suits, from 0 for unknown ones.
static NSInteger RankOfTranscript(NSString *type) {
    NSArray *types = @[@"text/plain", @"text/html", @"application/json", @"application/srt", @"application/x-subrip", @"text/srt", @"text/vtt"];
    NSUInteger place = [types indexOfObject:type];
    return place == NSNotFound ? 0 : (NSInteger)place + 1;
}

/// The short name of a namespace a feed uses, followed by a colon. Empty for plain RSS and `nil` for everything unknown.
static NSString *PrefixOf(NSString *space) {
    if (!space.length) return @"";
    static NSDictionary<NSString *, NSString *> *prefixes;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        prefixes = @{
            @"www.itunes.com/dtds/podcast-1.0.dtd": @"itunes:",
            @"podcastindex.org/namespace/1.0": @"podcast:",
            @"github.com/podcastindex-org/podcast-namespace/blob/main/docs/1.0.md": @"podcast:",
            @"purl.org/rss/1.0/modules/content": @"content:",
            @"purl.org/dc/elements/1.1": @"dc:",
            @"podlove.org/simple-chapters": @"psc:"
        };
    });
    NSString *key = space.lowercaseString;
    NSRange scheme = [key rangeOfString:@"://"];
    if (scheme.length) key = [key substringFromIndex:NSMaxRange(scheme)];
    if ([key hasSuffix:@"/"]) key = [key substringToIndex:key.length - 1];
    return prefixes[key];
}

// MARK: - Reading

/// The feed whilst it is read. The fields of the podcast and of an episode are kept by the name of their element.
@interface LWFeedReader : NSObject <NSXMLParserDelegate>
@property (nonatomic, strong) NSURL *address;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSString *> *podcast;
@property (nonatomic, strong) NSMutableArray<LWEpisode *> *episodes;
@property (nonatomic) BOOL hasChannel, declaresEntities, hasTooMany;
@end

@implementation LWFeedReader {
    NSMutableArray<NSString *> *_path;
    NSDate *_start;
    /// The text of the element that is being read, and how deep that element lies.
    NSMutableString *_text;
    NSUInteger _textDepth;
    /// Everything about the current episode, or `nil` outside of one.
    NSMutableDictionary<NSString *, NSString *> *_item;
    NSMutableArray<NSString *> *_persons;
    NSMutableArray<LWEpisodeChapter *> *_chapters;
    NSURL *_audio, *_transcript;
    NSString *_transcriptType;
    int64_t _audioBytes;
}

- (instancetype)init {
    if (!(self = [super init])) return nil;
    _path = NSMutableArray.new;
    _podcast = NSMutableDictionary.new;
    _episodes = NSMutableArray.new;
    _start = NSDate.date;
    return self;
}

// No feed needs an entity of its own, and a few nested ones fill the memory. External ones are never loaded.
- (void)parser:(NSXMLParser *)parser foundInternalEntityDeclarationWithName:(NSString *)name value:(NSString *)value {
    self.declaresEntities = YES;
    [parser abortParsing];
}

- (void)parser:(NSXMLParser *)parser didStartElement:(NSString *)element namespaceURI:(NSString *)space qualifiedName:(NSString *)qualified
    attributes:(NSDictionary<NSString *, NSString *> *)attributes {
    NSString *prefix = PrefixOf(space);
    NSString *name = !prefix ? @"?" : prefix.length ? [prefix stringByAppendingString:element] : element;
    NSString *parent = _path.lastObject;
    [_path addObject:name];
    if (_path.count > kDeepest) return [parser abortParsing];

    if (_path.count == 2 && [name isEqualToString:@"channel"]) self.hasChannel = YES;
    if (!self.hasChannel) return;

    if (_path.count == 3 && [name isEqualToString:@"item"]) {
        self.hasTooMany = self.episodes.count >= kMostEpisodes;
        if (self.hasTooMany || -_start.timeIntervalSinceNow > kLongestReading) return [parser abortParsing];
        _item = NSMutableDictionary.new;
        _persons = NSMutableArray.new;
        _chapters = NSMutableArray.new;
        _audio = _transcript = nil;
        _transcriptType = nil;
        _audioBytes = 0;
        return;
    }
    if (_path.count == 5 && _item && [name isEqualToString:@"psc:chapter"]) return [self addChapter:attributes];
    BOOL isImageURL = _path.count == 4 && [parent isEqualToString:@"image"] && [name isEqualToString:@"url"];
    BOOL isField = _path.count == (_item ? 4 : 3) || isImageURL;
    if (!isField || _text) return;

    if (_item && [name isEqualToString:@"enclosure"]) [self takeAudio:attributes];
    else if (_item && [name isEqualToString:@"podcast:transcript"]) [self takeTranscript:attributes];
    else if ([name isEqualToString:@"podcast:chapters"]) [self keep:attributes[@"url"] as:name];
    else if ([name isEqualToString:@"itunes:image"]) [self keep:attributes[@"href"] as:name];
    // The picture of RSS itself keeps its address one level further down.
    else if (![name isEqualToString:@"?"] && ![name isEqualToString:@"image"]) {
        _text = NSMutableString.new;
        _textDepth = _path.count;
    }
}

- (void)parser:(NSXMLParser *)parser foundCharacters:(NSString *)string {
    if (_text.length < kLongestElement) [_text appendString:string];
}

- (void)parser:(NSXMLParser *)parser foundCDATA:(NSData *)block {
    if (!_text || _text.length >= kLongestElement) return;
    NSString *string = [[NSString alloc] initWithData:block encoding:NSUTF8StringEncoding];
    if (string) [_text appendString:string];
}

- (void)parser:(NSXMLParser *)parser didEndElement:(NSString *)element namespaceURI:(NSString *)space qualifiedName:(NSString *)qualified {
    NSString *name = _path.lastObject;
    if (_text && _path.count == _textDepth) {
        if (_item && [name isEqualToString:@"podcast:person"]) [self addPerson:_text];
        else [self keep:_text as:name];
        _text = nil;
    }
    if (_item && _path.count == 3) {
        [self finishEpisode];
        _item = nil;
    }
    [_path removeLastObject];
}

/// The first element of a name counts.
- (void)keep:(NSString *)text as:(NSString *)name {
    NSMutableDictionary *fields = _item ?: self.podcast;
    NSString *trimmed = [text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (trimmed.length && !fields[name]) fields[name] = trimmed;
}

- (void)addPerson:(NSString *)text {
    NSString *name = LWPlainName(text);
    if (name.length && _persons.count < kMostPersons && ![_persons containsObject:name]) [_persons addObject:name];
}

- (void)addChapter:(NSDictionary<NSString *, NSString *> *)attributes {
    NSString *title = LWPlainName(attributes[@"title"]);
    if (!title.length || !attributes[@"start"] || _chapters.count >= kMostChapters) return;
    [_chapters addObject:[[LWEpisodeChapter alloc] initWithStart:SecondsFrom(attributes[@"start"]) title:title address:LWWebAddress(attributes[@"href"], self.address)]];
}

- (void)takeAudio:(NSDictionary<NSString *, NSString *> *)attributes {
    if (_audio) return;
    NSString *type = attributes[@"type"].lowercaseString;
    for (NSString *other in @[@"image/", @"text/", @"application/pdf", @"application/epub"]) if ([type hasPrefix:other]) return;
    _audio = LWWebAddress(attributes[@"url"], self.address);
    _audioBytes = MAX(0, attributes[@"length"].longLongValue);
}

- (void)takeTranscript:(NSDictionary<NSString *, NSString *> *)attributes {
    NSString *type = [attributes[@"type"].lowercaseString componentsSeparatedByString:@";"].firstObject;
    NSURL *file = LWWebAddress(attributes[@"url"], self.address);
    if (!file || !RankOfTranscript(type) || RankOfTranscript(type) <= RankOfTranscript(_transcriptType)) return;
    _transcript = file;
    _transcriptType = type;
}

- (void)finishEpisode {
    // Without something to listen to it is an article.
    if (!_audio) return;

    LWEpisode *episode = LWEpisode.new;
    NSString *guid = _item[@"guid"];
    episode.guid = guid.length && guid.length <= kLongestGuid ? guid : LWAudioKey(_audio);
    NSString *title = LWPlainName(_item[@"title"]);
    episode.title = title.length ? title : LWPlainName(_item[@"itunes:title"]);
    episode.date = DateFrom(_item[@"pubDate"]) ?: DateFrom(_item[@"dc:date"]);
    episode.duration = SecondsFrom(_item[@"itunes:duration"]);
    episode.audio = _audio;
    episode.audioBytes = _audioBytes;
    episode.website = LWWebAddress(_item[@"link"], self.address);
    episode.cover = LWWebAddress(_item[@"itunes:image"], self.address);
    episode.persons = _persons;
    // The longest description says the most. Some feeds repeat only its beginning in the others.
    NSString *longest = @"";
    for (NSString *name in @[@"content:encoded", @"description", @"itunes:summary"]) if (_item[name].length > longest.length) longest = _item[name];
    NSArray<LWEpisodeLink *> *links = nil;
    episode.text = LWPlainText(longest, kLongestText, &links);
    episode.links = links;
    episode.chapters = [_chapters sortedArrayUsingDescriptors:@[[NSSortDescriptor sortDescriptorWithKey:@"start" ascending:YES]]];
    episode.chaptersFile = LWWebAddress(_item[@"podcast:chapters"], self.address);
    episode.transcript = _transcript;
    episode.transcriptType = _transcriptType;
    [self.episodes addObject:episode];
}

@end

// MARK: - Feed

@implementation LWFeed

+ (instancetype)feedWithData:(NSData *)data address:(NSURL *)address error:(NSError **)error {
    LWFeedErrorCode problem = LWFeedErrorTooLarge;
    if (data.length <= LWFeedLargestSize) {
        LWFeedReader *reader = LWFeedReader.new;
        reader.address = address;
        NSXMLParser *parser = [[NSXMLParser alloc] initWithData:data];
        parser.shouldProcessNamespaces = YES;
        parser.shouldResolveExternalEntities = NO;
        parser.externalEntityResolvingPolicy = NSXMLParserResolveExternalEntitiesNever;
        parser.delegate = reader;
        BOOL isComplete = [parser parse];
        if (reader.hasChannel && !reader.declaresEntities) return [[self alloc] initWithReader:reader complete:isComplete];
        problem = LWFeedErrorNoPodcast;
    }
    if (error) *error = [NSError errorWithDomain:LWFeedErrorDomain code:problem userInfo:nil];
    return nil;
}

- (instancetype)initWithReader:(LWFeedReader *)reader complete:(BOOL)isComplete {
    if (!(self = [super init])) return nil;

    NSDictionary<NSString *, NSString *> *fields = reader.podcast;
    _guid = [fields[@"podcast:guid"] copy];
    _title = LWPlainName(fields[@"title"]);
    _text = LWPlainText(fields[@"description"] ?: fields[@"itunes:summary"], kLongestText, NULL);
    _creator = LWPlainName(fields[@"itunes:author"] ?: fields[@"dc:creator"]);
    NSString *language = LWPlainName(fields[@"language"]);
    _language = language.length && language.length <= 20 ? language : nil;
    _website = LWWebAddress(fields[@"link"], reader.address);
    _cover = LWWebAddress(fields[@"itunes:image"], reader.address) ?: LWWebAddress(fields[@"url"], reader.address);
    _movedTo = LWWebAddress(fields[@"itunes:new-feed-url"], reader.address);
    _locked = [fields[@"podcast:locked"].lowercaseString isEqualToString:@"yes"];
    _complete = isComplete;
    _episodes = [self distinctEpisodes:reader.episodes];
    return self;
}

/// Some feeds give several episodes one guid. Then only their files tell them apart.
- (NSArray<LWEpisode *> *)distinctEpisodes:(NSArray<LWEpisode *> *)episodes {
    NSMutableDictionary<NSString *, NSString *> *files = NSMutableDictionary.new;
    NSMutableSet<NSString *> *shared = NSMutableSet.new;
    for (LWEpisode *episode in episodes) {
        NSString *file = LWAudioKey(episode.audio);
        if (!files[episode.guid]) files[episode.guid] = file;
        else if (![files[episode.guid] isEqualToString:file]) [shared addObject:episode.guid];
    }
    NSMutableDictionary<NSString *, LWEpisode *> *known = NSMutableDictionary.new;
    NSMutableArray<LWEpisode *> *distinct = NSMutableArray.new;
    for (LWEpisode *episode in episodes) {
        if ([shared containsObject:episode.guid]) episode.guid = LWAudioKey(episode.audio);
        if (!episode.title.length) episode.title = _title.length ? _title : episode.guid;
        if (known[episode.guid]) continue;
        known[episode.guid] = episode;
        [distinct addObject:episode];
    }
    return distinct;
}

@end
