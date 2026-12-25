//
//  LWOPML.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWFeed.h"
#import "LWForeignXML.h"
#import "LWOPML.h"
#import "LWPlainText.h"
#import "LWWebAddress.h"

const NSUInteger LWOPMLLargestSize = 8 << 20, LWOPMLMostEntries = 5000;
static const NSUInteger kDeepest = 64;
/// How much time of a processor reading one file may take, in seconds.
static const NSTimeInterval kLongestReading = 5;

@implementation LWOPMLEntry

- (instancetype)initWithName:(NSString *)name feed:(NSURL *)feed website:(NSURL *)website {
    if (!(self = [super init])) return nil;
    _name = [name copy];
    _feed = [feed copy];
    _website = [website copy];
    return self;
}

@end

// MARK: - Reading

@interface LWOPMLReader : LWForeignXMLReader
@property (nonatomic, readonly) NSMutableArray<LWOPMLEntry *> *entries;
@property (nonatomic, readonly) BOOL isOPML, hasTooMany;
@end

@implementation LWOPMLReader {
    NSMutableSet<NSString *> *_known;
    NSUInteger _depth;
}

- (instancetype)init {
    if (!(self = [super init])) return nil;
    _entries = NSMutableArray.new;
    _known = NSMutableSet.new;
    return self;
}

- (void)parser:(NSXMLParser *)parser didStartElement:(NSString *)element namespaceURI:(NSString *)space qualifiedName:(NSString *)qualified
    attributes:(NSDictionary<NSString *, NSString *> *)attributes {
    if (![self hasTimeFor:parser]) return;
    if (++_depth > kDeepest) return [self refuse:parser];
    if (_depth == 1) _isOPML = [element.lowercaseString isEqualToString:@"opml"];
    if (!_isOPML || ![element.lowercaseString isEqualToString:@"outline"]) return;

    // Some apps write xmlURL or xmlurl.
    NSMutableDictionary<NSString *, NSString *> *values = NSMutableDictionary.new;
    for (NSString *name in attributes) values[name.lowercaseString] = attributes[name];
    NSString *address = values[@"xmlurl"];
    BOOL isLink = [values[@"type"].lowercaseString isEqualToString:@"link"];
    if (!address.length && !isLink) return;

    NSURL *feed = LWWebAddress(address, nil), *website = LWWebAddress(values[@"htmlurl"] ?: isLink ? values[@"url"] : nil, nil);
    NSString *name = LWPlainName(values[@"text"].length ? values[@"text"] : values[@"title"]);
    NSString *key = feed.absoluteString ?: address.length ? address : [NSString stringWithFormat:@"%@ %@", name, website.absoluteString];
    if ([_known containsObject:key]) return;
    if (_entries.count == LWOPMLMostEntries) {
        _hasTooMany = YES;
        return [parser abortParsing];
    }
    [_known addObject:key];
    [_entries addObject:[[LWOPMLEntry alloc] initWithName:name.length ? name : feed.host ?: address ?: @"" feed:feed website:website]];
}

- (void)parser:(NSXMLParser *)parser didEndElement:(NSString *)element namespaceURI:(NSString *)space qualifiedName:(NSString *)qualified { _depth--; }

@end

/// Many apps forget to escape the `&` in addresses, which is the only mistake that can be mended safely.
static NSData *EscapedData(NSData *data) {
    NSString *text = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    if (!text) return nil;
    NSRegularExpression *lonely = [NSRegularExpression regularExpressionWithPattern:@"&(?!(?:amp|lt|gt|quot|apos|#[0-9]{1,7}|#x[0-9a-fA-F]{1,6});)" options:0 error:nil];
    return [[lonely stringByReplacingMatchesInString:text options:0 range:NSMakeRange(0, text.length) withTemplate:@"&amp;"] dataUsingEncoding:NSUTF8StringEncoding];
}

NSArray<LWOPMLEntry *> *LWOPMLEntries(NSData *data, NSError **error) {
    LWFeedErrorCode problem = LWFeedErrorTooLarge;
    if (data.length <= LWOPMLLargestSize) {
        problem = LWFeedErrorNoPodcast;
        for (NSUInteger attempt = 0; attempt < 2; attempt++) {
            NSData *source = attempt ? EscapedData(data) : data;
            if (!source) break;
            LWOPMLReader *reader = LWOPMLReader.new;
            BOOL isComplete = [reader read:source within:kLongestReading];
            if (reader.hasTooMany) problem = LWFeedErrorTooLarge;
            if (reader.isHostile || reader.hasTooMany) break;
            if (!isComplete) continue;
            if (reader.entries.count) return reader.entries;
            break;
        }
    }
    if (error) *error = [NSError errorWithDomain:LWFeedErrorDomain code:problem userInfo:nil];
    return nil;
}

// MARK: - Writing

/// Leaves out what XML 1.0 has no way to write: most control characters, half a character, U+FFFE and U+FFFF.
static NSString *Writable(NSString *text) {
    NSMutableData *kept = [NSMutableData dataWithCapacity:text.length * sizeof(unichar)];
    for (NSUInteger i = 0; i < text.length; i++) {
        unichar unit = [text characterAtIndex:i], next = i + 1 < text.length ? [text characterAtIndex:i + 1] : 0;
        if (CFStringIsSurrogateHighCharacter(unit) && CFStringIsSurrogateLowCharacter(next)) {
            [kept appendBytes:(unichar[]){unit, next} length:2 * sizeof unit];
            i++;
            continue;
        }
        BOOL isKept = unit < 0x20 ? unit == '\t' || unit == '\n' || unit == '\r' : unit < 0xD800 || (unit > 0xDFFF && unit < 0xFFFE);
        if (isKept) [kept appendBytes:&unit length:sizeof unit];
    }
    return [NSString stringWithCharacters:kept.bytes length:kept.length / sizeof(unichar)];
}

/// A text between quotation marks.
static NSString *Quoted(NSString *text) {
    NSMutableString *quoted = [Writable(text) mutableCopy];
    NSArray<NSArray<NSString *> *> *pairs = @[@[@"&", @"&amp;"], @[@"<", @"&lt;"], @[@">", @"&gt;"], @[@"\"", @"&quot;"]];
    for (NSArray<NSString *> *pair in pairs) [quoted replaceOccurrencesOfString:pair[0] withString:pair[1] options:0 range:NSMakeRange(0, quoted.length)];
    return quoted;
}

NSData *LWOPMLData(NSArray<LWOPMLEntry *> *entries, NSString *title) {
    NSMutableString *file = [NSMutableString stringWithFormat:@"<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<opml version=\"2.0\">\n  <head>\n    <title>%@</title>\n  </head>\n  <body>\n", Quoted(title)];
    for (LWOPMLEntry *entry in entries) {
        NSString *name = Quoted(entry.name), *website = entry.website ? Quoted(entry.website.absoluteString) : nil;
        [file appendFormat:@"    <outline type=\"%@\" text=\"%@\" title=\"%@\"", entry.feed ? @"rss" : @"link", name, name];
        if (entry.feed) [file appendFormat:@" xmlUrl=\"%@\"", Quoted(entry.feed.absoluteString)];
        if (website) [file appendFormat:@" %@=\"%@\"", entry.feed ? @"htmlUrl" : @"url", website];
        [file appendString:@"/>\n"];
    }
    [file appendString:@"  </body>\n</opml>\n"];
    return [file dataUsingEncoding:NSUTF8StringEncoding];
}
