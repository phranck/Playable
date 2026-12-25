//
//  LWForeignXML.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <time.h>
#import "LWForeignXML.h"

/// The longest tag in bytes, and the most attributes in one. Real ones stay far below both.
static const size_t kLongestTag = 64 << 10, kMostAttributes = 100;
/// The longest declaration at the beginning of a file, in bytes.
static const NSUInteger kLongestDeclaration = 200;

/// The time this thread has kept a processor busy, in seconds.
static NSTimeInterval ProcessorTime(void) { return clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) / (NSTimeInterval)NSEC_PER_SEC; }

// MARK: - Encoding

static NSData *WithoutBeginning(NSData *data, NSUInteger length) { return [data subdataWithRange:NSMakeRange(length, data.length - length)]; }

/// Reads a text in another encoding and writes it as UTF-8.
static NSData *Translated(NSData *data, NSStringEncoding encoding) {
    return [[[NSString alloc] initWithData:data encoding:encoding] dataUsingEncoding:NSUTF8StringEncoding];
}

/**
 Brings a file into the one encoding in which its tags can be measured.

 @param data The file.
 @return The file as UTF-8 without a declaration, or `nil` for an encoding nobody knows or that does not fit.
 */
static NSData *PlainData(NSData *data) {
    uint8_t start[4] = {0};
    [data getBytes:start length:MIN(sizeof start, data.length)];
    if (start[0] == 0xEF && start[1] == 0xBB && start[2] == 0xBF) data = WithoutBeginning(data, 3);
    else if ((start[0] == 0xFE && start[1] == 0xFF) || (start[0] == 0xFF && start[1] == 0xFE)) data = Translated(data, NSUTF16StringEncoding);
    else if (!start[0]) data = Translated(data, NSUTF16BigEndianStringEncoding);
    else if (!start[1]) data = Translated(data, NSUTF16LittleEndianStringEncoding);
    BOOL isTranslated = start[0] >= 0xFE || !start[0] || !start[1];

    // Some servers send empty lines first.
    const char *bytes = data.bytes;
    NSUInteger blank = 0;
    while (blank < data.length && strchr(" \t\r\n", bytes[blank]) && bytes[blank]) blank++;
    if (blank) data = WithoutBeginning(data, blank);
    if (data.length < 6 || memcmp(data.bytes, "<?xml", 5) != 0 || !strchr(" \t\r\n", ((const char *)data.bytes)[5])) return data;

    NSData *end = [@"?>" dataUsingEncoding:NSASCIIStringEncoding];
    NSRange close = [data rangeOfData:end options:0 range:NSMakeRange(0, MIN(kLongestDeclaration, data.length))];
    if (!close.length) return nil;
    NSString *declaration = [[NSString alloc] initWithData:[data subdataWithRange:NSMakeRange(0, close.location)] encoding:NSISOLatin1StringEncoding];
    data = WithoutBeginning(data, NSMaxRange(close));
    NSRegularExpression *pattern = [NSRegularExpression regularExpressionWithPattern:@"\\sencoding\\s*=\\s*[\"']([^\"']*)[\"']" options:0 error:nil];
    NSTextCheckingResult *match = [pattern firstMatchInString:declaration options:0 range:NSMakeRange(0, declaration.length)];
    NSString *name = match ? [declaration substringWithRange:[match rangeAtIndex:1]].lowercaseString : @"utf-8";
    // Whatever says UTF-16 and is not written in it means UTF-8.
    if (isTranslated || [name hasPrefix:@"utf-16"] || [name isEqualToString:@"utf-8"] || [name isEqualToString:@"utf8"]) return data;
    CFStringEncoding encoding = CFStringConvertIANACharSetNameToEncoding((__bridge CFStringRef)name);
    return encoding == kCFStringEncodingInvalidId ? nil : Translated(data, CFStringConvertEncodingToNSStringEncoding(encoding));
}

// MARK: - Tags

/// The first place behind a mark, or the end where there is none.
static const char *Behind(const char *mark, const char *from, const char *end) {
    const char *place = from < end ? memmem(from, (size_t)(end - from), mark, strlen(mark)) : NULL;
    return place ? place + strlen(mark) : end;
}

static BOOL Begins(const char *place, const char *end, const char *text) {
    size_t length = strlen(text);
    return (size_t)(end - place) >= length && memcmp(place, text, length) == 0;
}

/**
 Measures every tag in one pass.

 It ends each tag, comment and section where the parser does. The declarations inside of a `DOCTYPE` follow rules of
 their own that could hide a tag from it, and no feed needs them, so a file with some is refused.

 @param data A file in UTF-8.
 @return Whether each is short enough.
 */
static BOOL HasShortTags(NSData *data) {
    const char *place = data.bytes, *end = place + data.length;
    while (place < end && (place = memchr(place, '<', (size_t)(end - place)))) {
        if (Begins(place, end, "<!--")) place = Behind("-->", place + 4, end);
        else if (Begins(place, end, "<![CDATA[")) place = Behind("]]>", place + 9, end);
        else if (Begins(place, end, "<?")) place = Behind("?>", place + 2, end);
        else {
            BOOL isDeclaration = Begins(place, end, "<!");
            const char *start = place;
            size_t attributes = 0;
            char quote = 0;
            for (; place < end && (quote || *place != '>'); place++) {
                if ((size_t)(place - start) > kLongestTag) return NO;
                if (quote) quote = *place == quote ? 0 : quote;
                else if (*place == '"' || *place == '\'') quote = *place;
                else if (*place == '=' && ++attributes > kMostAttributes) return NO;
                else if (*place == '[' && isDeclaration) return NO;
            }
        }
    }
    return YES;
}

// MARK: - Reader

@implementation LWForeignXMLReader {
    NSTimeInterval _end;
}

- (BOOL)read:(NSData *)data within:(NSTimeInterval)processorTime {
    _end = ProcessorTime() + processorTime;
    NSData *plain = PlainData(data);
    _hostile = !plain || !HasShortTags(plain);
    if (_hostile) return NO;

    // With a declaration of ours the parser believes no other one.
    NSMutableData *file = [[@"<?xml version=\"1.0\" encoding=\"UTF-8\"?>" dataUsingEncoding:NSUTF8StringEncoding] mutableCopy];
    [file appendData:plain];
    NSXMLParser *parser = [[NSXMLParser alloc] initWithData:file];
    parser.shouldProcessNamespaces = self.knowsNamespaces;
    parser.shouldResolveExternalEntities = NO;
    parser.externalEntityResolvingPolicy = NSXMLParserResolveExternalEntitiesNever;
    parser.delegate = self;
    return [parser parse] && !_hostile;
}

- (BOOL)hasTimeFor:(NSXMLParser *)parser {
    if (!_hostile && ProcessorTime() > _end) [self refuse:parser];
    return !_hostile;
}

- (void)refuse:(NSXMLParser *)parser {
    _hostile = YES;
    [parser abortParsing];
}

- (void)parser:(NSXMLParser *)parser foundInternalEntityDeclarationWithName:(NSString *)name value:(NSString *)value { [self refuse:parser]; }

- (void)parser:(NSXMLParser *)parser foundCharacters:(NSString *)string { [self hasTimeFor:parser]; }

@end
