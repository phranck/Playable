//
//  LWShelfSearch.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWShelfSearch.h"
#import "Macros.h"

const NSUInteger LWShelfSearchLimit = 100;

/// How well a word fits. A smaller number is a better hit.
typedef NS_ENUM(NSInteger, LWSearchRank) {
    LWSearchRankName,
    LWSearchRankInsideName,
    LWSearchRankCreator,
    LWSearchRankInsideCreator,
    LWSearchRankTypo,
    LWSearchRankNone
};

/// Shorter pieces are found at the beginning of words only, or nearly everything would fit.
static const NSUInteger kShortestInside = 3;
/// Words longer than this are compared up to here where typos are forgiven.
enum { kLongestTypo = 32 };

/// Texts are compared in two spellings, "koln" and "koeln".
static const NSUInteger kSpellings = 2;

/// What "&" is read as, and what else means the same.
static NSString *const kAnd = @"und", *const kOtherAnd = @"and";

/**
 The words of a text without case, accents and punctuation.

 @param text   Any text.
 @param isWide Whether an umlaut becomes two letters.
 @return The words in their order.
 */
static NSArray<NSString *> *Words(NSString *text, BOOL isWide) {
    let plain = text.precomposedStringWithCanonicalMapping.lowercaseString.mutableCopy;
    let letters = [NSMutableDictionary dictionaryWithObject:@"ss" forKey:@"ß"];
    if (isWide) [letters addEntriesFromDictionary:@{@"ä": @"ae", @"ö": @"oe", @"ü": @"ue"}];
    for (NSString *letter in letters) {
        [plain replaceOccurrencesOfString:letter withString:letters[letter] options:NSLiteralSearch range:NSMakeRange(0, [plain length])];
    }
    // A fixed locale, so the same letters are found on every Mac.
    var folded = [plain stringByFoldingWithOptions:NSDiacriticInsensitiveSearch | NSCaseInsensitiveSearch | NSWidthInsensitiveSearch locale:nil];
    folded = [folded stringByReplacingOccurrencesOfString:@"&" withString:[NSString stringWithFormat:@" %@ ", kAnd]];
    let parts = [folded componentsSeparatedByCharactersInSet:NSCharacterSet.alphanumericCharacterSet.invertedSet];
    return [parts filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"length > 0"]];
}

/// The letters that occur, one bit each. Rare letters share a bit.
static uint64_t LettersIn(const unichar *text, NSUInteger length) {
    uint64_t letters = 0;
    for (NSUInteger i = 0; i < length; i++) letters |= 1ULL << (text[i] % 64);
    return letters;
}

/**
 Tells whether a typed word is the beginning of another one apart from small typos.

 A wrong, a missing, an additional and two swapped letters count as one typo each.

 @param typed The typed word.
 @param word  The word it may mean.
 @return `YES` with at most one typo from four letters on, or two from eight on.
 */
static BOOL IsNearly(NSString *typed, NSString *word) {
    let length = typed.length;
    let allowed = length < 4 ? 0U : length < 8 ? 1U : 2U;
    // Letters further behind cannot belong to the beginning any more.
    let limit = MIN(MIN(word.length, length + allowed), (NSUInteger)kLongestTypo);
    if (!allowed || length > kLongestTypo || limit + allowed < length) return NO;

    unichar a[kLongestTypo], b[kLongestTypo];
    [typed getCharacters:a range:NSMakeRange(0, length)];
    [word getCharacters:b range:NSMakeRange(0, limit)];
    // Every letter that is missing in the word is a typo, which sorts out most words at once.
    if (__builtin_popcountll(LettersIn(a, length) & ~LettersIn(b, limit)) > (int)allowed) return NO;

    NSUInteger rows[3][kLongestTypo + 1];
    for (NSUInteger j = 0; j <= limit; j++) rows[0][j] = j;

    for (NSUInteger i = 1; i <= length; i++) {
        NSUInteger *row = rows[i % 3], *last = rows[(i + 2) % 3], *before = rows[(i + 1) % 3];
        row[0] = i;
        var best = i;
        for (NSUInteger j = 1; j <= limit; j++) {
            row[j] = MIN(MIN(last[j], row[j - 1]) + 1, last[j - 1] + (a[i - 1] != b[j - 1]));
            if (i > 1 && j > 1 && a[i - 1] == b[j - 2] && a[i - 2] == b[j - 1]) row[j] = MIN(row[j], before[j - 2] + 1);
            best = MIN(best, row[j]);
        }
        if (best > allowed) return NO;
    }
    return YES;
}

/// Words with both ways to write "and", where one of them occurs.
static NSArray<NSString *> *WithEveryAnd(NSArray<NSString *> *words) {
    let hasAnd = [words containsObject:kAnd], hasOther = [words containsObject:kOtherAnd];
    return hasAnd == hasOther ? words : [words arrayByAddingObject:hasAnd ? kOtherAnd : kAnd];
}

/// One spelling of what can be found of a podcast.
@interface LWSearchEntry : NSObject
@property (nonatomic, copy) NSArray<NSString *> *name, *creator;
/// All words without the spaces between them.
@property (nonatomic, copy) NSString *joinedName, *joinedCreator;
@end

@implementation LWSearchEntry

- (instancetype)initWithPodcast:(LWShelfPodcast *)podcast wide:(BOOL)isWide {
    if (!(self = [super init])) return nil;

    let name = Words(podcast.name, isWide), creator = Words(podcast.creator, isWide);
    _name = WithEveryAnd(name);
    _creator = WithEveryAnd(creator);
    _joinedName = [name componentsJoinedByString:@""];
    _joinedCreator = [creator componentsJoinedByString:@""];
    return self;
}

- (BOOL)isSpelledLike:(LWSearchEntry *)other { return [self.name isEqualToArray:other.name] && [self.creator isEqualToArray:other.creator]; }

- (LWSearchRank)rankOfWord:(NSString *)word {
    for (NSString *part in self.name) if ([part hasPrefix:word]) return LWSearchRankName;
    let isLong = word.length >= kShortestInside;
    if (isLong && [self.joinedName containsString:word]) return LWSearchRankInsideName;
    for (NSString *part in self.creator) if ([part hasPrefix:word]) return LWSearchRankCreator;
    return isLong && [self.joinedCreator containsString:word] ? LWSearchRankInsideCreator : LWSearchRankNone;
}

- (BOOL)nearlyHasWord:(NSString *)word {
    if ([self rankOfWord:word] != LWSearchRankNone) return YES;
    for (NSString *part in self.name) if (IsNearly(word, part)) return YES;
    for (NSString *part in self.creator) if (IsNearly(word, part)) return YES;
    return NO;
}

/// The rank of the word that fits worst.
- (LWSearchRank)rankOfWords:(NSArray<NSString *> *)words forgiving:(BOOL)isForgiving {
    var rank = LWSearchRankName;
    for (NSString *word in words) {
        if (isForgiving) rank = [self nearlyHasWord:word] ? LWSearchRankTypo : LWSearchRankNone;
        else rank = MAX(rank, [self rankOfWord:word]);
        if (rank == LWSearchRankNone) return rank;
    }
    return rank;
}

@end

@implementation LWShelfSearch {
    NSArray<LWShelfPodcast *> *_podcasts;
    /// The entries of all podcasts in their order, once for each spelling.
    NSArray<NSArray<LWSearchEntry *> *> *_entries;
}

- (instancetype)initWithPodcasts:(NSArray<LWShelfPodcast *> *)podcasts {
    if (!(self = [super init])) return nil;

    _podcasts = [podcasts copy];
    let spellings = [NSMutableArray<NSArray<LWSearchEntry *> *> new];
    for (NSUInteger spelling = 0; spelling < kSpellings; spelling++) {
        let entries = [NSMutableArray<LWSearchEntry *> arrayWithCapacity:podcasts.count];
        for (LWShelfPodcast *podcast in _podcasts) {
            let entry = [[LWSearchEntry alloc] initWithPodcast:podcast wide:spelling == 1];
            // Most names have no umlaut and need no second look.
            LWSearchEntry *first = spellings.firstObject[entries.count];
            [entries addObject:[entry isSpelledLike:first] ? first : entry];
        }
        [spellings addObject:entries];
    }
    _entries = spellings;
    return self;
}

+ (NSString *)searchableText:(NSString *)text {
    if (text.length <= LWShelfSearchLimit) return text;
    return [text substringToIndex:[text rangeOfComposedCharacterSequenceAtIndex:LWShelfSearchLimit].location];
}

+ (NSRange)rangeOfText:(NSString *)text inName:(NSString *)name {
    let options = NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch;
    let spaces = NSCharacterSet.whitespaceCharacterSet;
    let whole = [[self searchableText:text] stringByTrimmingCharactersInSet:spaces];
    if (!whole.length) return NSMakeRange(0, 0);

    for (NSString *part in [@[whole] arrayByAddingObjectsFromArray:[whole componentsSeparatedByCharactersInSet:spaces]]) {
        let range = part.length ? [name rangeOfString:part options:options] : NSMakeRange(NSNotFound, 0);
        if (range.location != NSNotFound) return range;
    }
    return NSMakeRange(0, 0);
}

- (NSArray<LWShelfPodcast *> *)podcastsMatching:(NSString *)text {
    let typed = [LWShelfSearch searchableText:text];
    let words = [NSMutableArray<NSArray<NSString *> *> new];
    // A repeated word finds nothing new.
    for (NSUInteger spelling = 0; spelling < kSpellings; spelling++) [words addObject:[NSOrderedSet orderedSetWithArray:Words(typed, spelling == 1)].array];
    if (!words[0].count) return @[];

    let exact = [self podcastsWithWords:words forgiving:NO];
    return exact.count ? exact : [self podcastsWithWords:words forgiving:YES];
}

- (NSArray<LWShelfPodcast *> *)podcastsWithWords:(NSArray<NSArray<NSString *> *> *)words forgiving:(BOOL)isForgiving {
    let isPlain = [words[0] isEqualToArray:words[1]];
    let ranks = [NSMapTable<LWShelfPodcast *, NSNumber *> strongToStrongObjectsMapTable];
    [_podcasts enumerateObjectsUsingBlock:^(LWShelfPodcast *podcast, NSUInteger index, BOOL *stop) {
        var rank = LWSearchRankNone;
        for (NSUInteger spelling = 0; spelling < kSpellings; spelling++) {
            if (spelling && isPlain && self->_entries[spelling][index] == self->_entries[0][index]) break;
            rank = MIN(rank, [self->_entries[spelling][index] rankOfWords:words[spelling] forgiving:isForgiving]);
        }
        if (rank != LWSearchRankNone) [ranks setObject:@(rank) forKey:podcast];
    }];
    return [ranks.keyEnumerator.allObjects sortedArrayUsingComparator:^NSComparisonResult(LWShelfPodcast *one, LWShelfPodcast *other) {
        let result = [[ranks objectForKey:one] compare:[ranks objectForKey:other]];
        if (result != NSOrderedSame) return result;
        if (one.followers != other.followers) return one.followers > other.followers ? NSOrderedAscending : NSOrderedDescending;
        return [one.name localizedCaseInsensitiveCompare:other.name];
    }];
}

@end
