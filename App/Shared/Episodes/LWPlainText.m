//
//  LWPlainText.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWPlainText.h"
#import "LWWebAddress.h"

static const NSUInteger kMostLinks = 200, kLongestName = 500;
/// The longest name of an entity, and the longest name of an element that means something here.
static const NSUInteger kLongestEntity = 10, kLongestElement = 10;

/// The named characters that occur in descriptions. Everything else stays as it is written.
static NSDictionary<NSString *, NSString *> *NamedCharacters(void) {
    static NSDictionary *names;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        names = @{
            @"amp": @"&", @"lt": @"<", @"gt": @">", @"quot": @"\"", @"apos": @"'", @"nbsp": @" ", @"shy": @"", @"ensp": @" ", @"emsp": @" ", @"thinsp": @" ",
            @"auml": @"ä", @"ouml": @"ö", @"uuml": @"ü", @"Auml": @"Ä", @"Ouml": @"Ö", @"Uuml": @"Ü", @"szlig": @"ß",
            @"agrave": @"à", @"aacute": @"á", @"acirc": @"â", @"atilde": @"ã", @"aring": @"å", @"aelig": @"æ", @"ccedil": @"ç",
            @"egrave": @"è", @"eacute": @"é", @"ecirc": @"ê", @"euml": @"ë", @"igrave": @"ì", @"iacute": @"í", @"icirc": @"î", @"iuml": @"ï",
            @"ntilde": @"ñ", @"ograve": @"ò", @"oacute": @"ó", @"ocirc": @"ô", @"otilde": @"õ", @"oslash": @"ø", @"ugrave": @"ù", @"uacute": @"ú", @"ucirc": @"û",
            @"Agrave": @"À", @"Aacute": @"Á", @"Aring": @"Å", @"AElig": @"Æ", @"Ccedil": @"Ç", @"Egrave": @"È", @"Eacute": @"É", @"Ntilde": @"Ñ", @"Oslash": @"Ø",
            @"hellip": @"…", @"ndash": @"\u2013", @"mdash": @"\u2014", @"bull": @"•", @"middot": @"·", @"laquo": @"«", @"raquo": @"»",
            @"lsquo": @"‘", @"rsquo": @"’", @"sbquo": @"‚", @"ldquo": @"“", @"rdquo": @"”", @"bdquo": @"„",
            @"euro": @"€", @"pound": @"£", @"cent": @"¢", @"yen": @"¥", @"sect": @"§", @"para": @"¶", @"copy": @"©", @"reg": @"®", @"trade": @"™", @"deg": @"°",
            @"times": @"×", @"divide": @"÷", @"plusmn": @"±", @"frac12": @"½", @"frac14": @"¼", @"frac34": @"¾", @"sup2": @"²", @"sup3": @"³", @"micro": @"µ",
            @"iexcl": @"¡", @"iquest": @"¿", @"larr": @"←", @"rarr": @"→", @"hearts": @"♥", @"zwnj": @"", @"zwj": @"\u200D"
        };
    });
    return names;
}

/// Characters that show nothing or turn the direction of everything behind them.
static BOOL IsUnwanted(unichar c) {
    return (c < 0x20 && c != '\n' && c != '\t') || (c >= 0x7F && c < 0xA0) || c == 0xFEFF || c == 0xFFFE || c == 0xFFFF ||
           (c >= 0x202A && c <= 0x202E) || (c >= 0x2066 && c <= 0x2069) || c == 0x200E || c == 0x200F || c == 0x2028 || c == 0x2029;
}

static BOOL IsLetter(unichar c) { return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z'); }
static BOOL IsSpace(unichar c) { return c == ' ' || c == '\t' || c == '\n' || c == '\r' || c == 0xA0; }

/**
 Reads the entity that begins at an ampersand.

 @param text   The whole text.
 @param place  The place of the ampersand.
 @param length Receives how many characters it takes.
 @return What it stands for, or `nil` for a plain ampersand.
 */
static NSString *CharacterAt(NSString *text, NSUInteger place, NSUInteger *length) {
    NSRange room = NSMakeRange(place + 1, MIN(kLongestEntity, text.length - place - 1));
    NSRange end = [text rangeOfString:@";" options:NSLiteralSearch range:room];
    if (!end.length || end.location == place + 1) return nil;

    NSString *name = [text substringWithRange:NSMakeRange(place + 1, end.location - place - 1)];
    *length = name.length + 2;
    if (![name hasPrefix:@"#"]) return NamedCharacters()[name];

    BOOL isHex = [name.lowercaseString hasPrefix:@"#x"];
    const char *digits = [name substringFromIndex:isHex ? 2 : 1].UTF8String;
    char *rest = NULL;
    unsigned long code = strtoul(digits, &rest, isHex ? 16 : 10);
    if (rest == digits || *rest || code == 0 || code > 0x10FFFF || (code >= 0xD800 && code < 0xE000)) return nil;
    uint32_t character = CFSwapInt32HostToLittle((uint32_t)code);
    return [[NSString alloc] initWithBytes:&character length:sizeof character encoding:NSUTF32LittleEndianStringEncoding];
}

/// The address in the attributes of a link.
static NSURL *AddressIn(NSString *tag) {
    static NSRegularExpression *pattern;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        pattern = [NSRegularExpression regularExpressionWithPattern:@"\\shref\\s*=\\s*(?:\"([^\"]*)\"|'([^']*)'|([^\\s>]+))" options:NSRegularExpressionCaseInsensitive error:nil];
    });
    NSTextCheckingResult *match = [pattern firstMatchInString:tag options:0 range:NSMakeRange(0, tag.length)];
    for (NSUInteger i = 1; i < match.numberOfRanges; i++) {
        NSRange range = [match rangeAtIndex:i];
        if (range.location == NSNotFound) continue;
        return LWWebAddress([[tag substringWithRange:range] stringByReplacingOccurrencesOfString:@"&amp;" withString:@"&"], nil);
    }
    return nil;
}

/// Text that grows and never has two spaces or three line breaks in a row.
typedef struct {
    unichar *units;
    NSUInteger count;
} LWGrowingText;

static void Add(LWGrowingText *text, unichar unit) {
    if (IsUnwanted(unit)) return;
    if (unit == '\n') {
        while (text->count && text->units[text->count - 1] == ' ') text->count--;
        if (!text->count || (text->count > 1 && text->units[text->count - 1] == '\n' && text->units[text->count - 2] == '\n')) return;
    }
    else if (IsSpace(unit)) {
        unit = ' ';
        if (!text->count || IsSpace(text->units[text->count - 1])) return;
    }
    text->units[text->count++] = unit;
}

/// Begins a new line, or a new paragraph, unless the text stands at one already.
static void Break(LWGrowingText *text, BOOL isParagraph) {
    while (text->count && text->units[text->count - 1] == ' ') text->count--;
    NSUInteger lines = 0;
    while (lines < text->count && text->units[text->count - 1 - lines] == '\n') lines++;
    for (; lines < (isParagraph ? 2 : 1); lines++) Add(text, '\n');
}

static NSString *TextOf(LWGrowingText *text, NSUInteger from) {
    if (from >= text->count) return @"";
    return [[NSString stringWithCharacters:text->units + from length:text->count - from] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
}

NSString *LWPlainText(NSString *html, NSUInteger limit, NSArray<LWEpisodeLink *> **links) {
    NSMutableArray<LWEpisodeLink *> *found = NSMutableArray.new;
    if (links) *links = found;
    NSUInteger length = html.length;
    if (!length) return @"";

    // Without a paragraph or a break in HTML the lines of the text itself are meant.
    static NSString *const kBlocks = @"<(p|br|div|li|ul|ol|h[1-6]|tr|table)[\\s/>]";
    BOOL hasBlocks = [html rangeOfString:kBlocks options:NSRegularExpressionSearch | NSCaseInsensitiveSearch].length > 0;
    unichar *source = malloc(length * sizeof *source);
    // Everything that is written is no longer than what it stands for, apart from one bullet or two breaks per element.
    LWGrowingText text = {malloc((length + 4) * sizeof(unichar)), 0};
    if (!source || !text.units) {
        free(source);
        free(text.units);
        return @"";
    }
    [html getCharacters:source range:NSMakeRange(0, length)];

    NSURL *address = nil;
    NSUInteger linkStart = 0;
    for (NSUInteger i = 0; i < length && text.count < limit;) {
        unichar c = source[i];
        if (c == '&') {
            NSUInteger taken = 0;
            NSString *character = CharacterAt(html, i, &taken);
            for (NSUInteger k = 0; k < character.length; k++) Add(&text, [character characterAtIndex:k]);
            if (!character) Add(&text, c);
            i += character ? taken : 1;
            continue;
        }
        BOOL isTag = c == '<' && i + 1 < length && (IsLetter(source[i + 1]) || source[i + 1] == '/' || source[i + 1] == '!' || source[i + 1] == '?');
        if (!isTag) {
            // A carriage return alone is a line as well, and one before a line feed adds nothing.
            if (c == '\r') c = i + 1 < length && source[i + 1] == '\n' ? ' ' : '\n';
            Add(&text, c == '\n' && hasBlocks ? ' ' : c);
            i++;
            continue;
        }

        BOOL isComment = i + 3 < length && source[i + 1] == '!' && source[i + 2] == '-' && source[i + 3] == '-';
        NSRange end = [html rangeOfString:isComment ? @"-->" : @">" options:NSLiteralSearch range:NSMakeRange(i, length - i)];
        NSUInteger next = end.length ? NSMaxRange(end) : length;
        BOOL isEnd = source[i + 1] == '/';
        NSUInteger nameStart = i + (isEnd ? 2 : 1), nameEnd = nameStart;
        while (nameEnd < next && nameEnd - nameStart < kLongestElement && (IsLetter(source[nameEnd]) || (source[nameEnd] >= '0' && source[nameEnd] <= '9'))) nameEnd++;
        NSString *name = [NSString stringWithCharacters:source + nameStart length:nameEnd - nameStart].lowercaseString;

        if (!isEnd && ([name isEqualToString:@"script"] || [name isEqualToString:@"style"] || [name isEqualToString:@"head"])) {
            NSRange close = [html rangeOfString:[@"</" stringByAppendingString:name] options:NSCaseInsensitiveSearch range:NSMakeRange(next, length - next)];
            next = close.length ? close.location : length;
        }
        else if ([name isEqualToString:@"br"]) Add(&text, '\n');
        else if ([name isEqualToString:@"li"]) {
            Break(&text, NO);
            if (!isEnd) {
                Add(&text, 0x2022);
                Add(&text, ' ');
            }
        }
        else if ([name isEqualToString:@"p"] || (name.length == 2 && [name hasPrefix:@"h"] && ![name isEqualToString:@"hr"])) Break(&text, YES);
        else if ([@[@"div", @"tr", @"ul", @"ol", @"table", @"hr"] containsObject:name]) Break(&text, NO);
        else if ([name isEqualToString:@"a"]) {
            if (address && found.count < kMostLinks) {
                NSString *title = TextOf(&text, linkStart);
                [found addObject:[[LWEpisodeLink alloc] initWithTitle:title.length ? LWPlainName(title) : address.absoluteString address:address]];
            }
            address = isEnd || !links ? nil : AddressIn([html substringWithRange:NSMakeRange(i, next - i)]);
            linkStart = text.count;
        }
        i = next;
    }

    // Half of a pair is no character.
    if (text.count && CFStringIsSurrogateHighCharacter(text.units[text.count - 1])) text.count--;
    NSString *result = TextOf(&text, 0);
    free(source);
    free(text.units);
    return result;
}

NSString *LWPlainName(NSString *html) {
    if (!html.length) return @"";
    NSString *text = LWPlainText(html, kLongestName, NULL);
    return [[text componentsSeparatedByString:@"\n"] componentsJoinedByString:@" "];
}
