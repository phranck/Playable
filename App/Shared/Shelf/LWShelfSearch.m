//
//  LWShelfSearch.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWShelfSearch.h"
#import "Macros.h"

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
    let folded = [plain stringByFoldingWithOptions:NSDiacriticInsensitiveSearch | NSCaseInsensitiveSearch | NSWidthInsensitiveSearch locale:nil];
    let parts = [folded componentsSeparatedByCharactersInSet:NSCharacterSet.alphanumericCharacterSet.invertedSet];
    return [parts filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"length > 0"]];
}

/**
 Tells whether a typed word is the beginning of another one apart from small typos.

 A wrong, a missing, an additional and two swapped letters count as one typo each.

 @param typed The typed word.
 @param word  The word it may mean.
 @return `YES` with at most one typo from four letters on, or two from eight on.
 */
static BOOL IsNearly(NSString *typed, NSString *word) {
    let length = typed.length, limit = MIN(word.length, (NSUInteger)kLongestTypo);
    let allowed = length < 4 ? 0U : length < 8 ? 1U : 2U;
    if (!allowed || length > kLongestTypo || limit + allowed < length) return NO;

    unichar a[kLongestTypo], b[kLongestTypo];
    [typed getCharacters:a range:NSMakeRange(0, length)];
    [word getCharacters:b range:NSMakeRange(0, limit)];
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

/// One spelling of what can be found of a podcast.
@interface LWSearchEntry : NSObject
@property (nonatomic, copy) NSArray<NSString *> *name, *creator;
/// All words without the spaces between them.
@property (nonatomic, copy) NSString *joinedName, *joinedCreator;
@end

@implementation LWSearchEntry

- (instancetype)initWithPodcast:(LWShelfPodcast *)podcast wide:(BOOL)isWide {
    if (!(self = [super init])) return nil;

    _name = Words(podcast.name, isWide);
    _creator = Words(podcast.creator, isWide);
    _joinedName = [_name componentsJoinedByString:@""];
    _joinedCreator = [_creator componentsJoinedByString:@""];
    return self;
}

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
        for (LWShelfPodcast *podcast in _podcasts) [entries addObject:[[LWSearchEntry alloc] initWithPodcast:podcast wide:spelling == 1]];
        [spellings addObject:entries];
    }
    _entries = spellings;
    return self;
}

- (NSArray<LWShelfPodcast *> *)podcastsMatching:(NSString *)text {
    let exact = [self podcastsMatching:text forgiving:NO];
    return exact.count ? exact : [self podcastsMatching:text forgiving:YES];
}

- (NSArray<LWShelfPodcast *> *)podcastsMatching:(NSString *)text forgiving:(BOOL)isForgiving {
    NSArray<NSArray<NSString *> *> *words = @[Words(text, NO), Words(text, YES)];
    if (!words[0].count) return @[];

    let ranks = [NSMapTable<LWShelfPodcast *, NSNumber *> strongToStrongObjectsMapTable];
    [_podcasts enumerateObjectsUsingBlock:^(LWShelfPodcast *podcast, NSUInteger index, BOOL *stop) {
        var rank = LWSearchRankNone;
        for (NSUInteger spelling = 0; spelling < kSpellings; spelling++) {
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
