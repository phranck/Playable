//
//  LWOPML.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWFeed.h"
#import "LWOPML.h"
#import "LWPlainText.h"
#import "LWWebAddress.h"

const NSUInteger LWOPMLLargestSize = 8 << 20, LWOPMLMostEntries = 5000;
static const NSUInteger kDeepest = 64;
/// How long reading one file may take, in seconds.
static const NSTimeInterval kLongestReading = 10;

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

@interface LWOPMLReader : NSObject <NSXMLParserDelegate>
@property (nonatomic, readonly) NSMutableArray<LWOPMLEntry *> *entries;
@property (nonatomic, readonly) BOOL isOPML, isHostile, hasTooMany;
@end

@implementation LWOPMLReader {
    NSMutableSet<NSString *> *_known;
    NSUInteger _depth;
    NSDate *_start;
}

- (instancetype)init {
    if (!(self = [super init])) return nil;
    _entries = NSMutableArray.new;
    _known = NSMutableSet.new;
    _start = NSDate.date;
    return self;
}

- (void)parser:(NSXMLParser *)parser foundInternalEntityDeclarationWithName:(NSString *)name value:(NSString *)value { [self refuse:parser]; }

- (void)refuse:(NSXMLParser *)parser {
    _isHostile = YES;
    [parser abortParsing];
}

- (void)parser:(NSXMLParser *)parser didStartElement:(NSString *)element namespaceURI:(NSString *)space qualifiedName:(NSString *)qualified
    attributes:(NSDictionary<NSString *, NSString *> *)attributes {
    if (++_depth > kDeepest || -_start.timeIntervalSinceNow > kLongestReading) return [self refuse:parser];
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
            NSXMLParser *parser = [[NSXMLParser alloc] initWithData:source];
            parser.shouldResolveExternalEntities = NO;
            parser.externalEntityResolvingPolicy = NSXMLParserResolveExternalEntitiesNever;
            parser.delegate = reader;
            BOOL isComplete = [parser parse];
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

/// A text between quotation marks. XML knows no way to write most control characters.
static NSString *Quoted(NSString *text) {
    NSMutableString *quoted = [[[text componentsSeparatedByCharactersInSet:NSCharacterSet.controlCharacterSet] componentsJoinedByString:@" "] mutableCopy];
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
