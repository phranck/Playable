#import "LWPodcastGrouping.h"

NSString *const LWPodcastGroupingParameter = @"channelGrouping";

/// A shorter rest than this no longer tells podcasts apart. "Der Livestream" must not become "der".
static const NSUInteger LWMinimumNameLength = 4;

/**
 Lists the words that a registration appends to the podcast's own name.
 @returns Longer words before those they end with, so `derpodcast` is tried before `podcast` and `cast`.
 */
static NSArray<NSString *> *LWNameSuffixes(void) {
    static NSArray<NSString *> *suffixes;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        suffixes = @[@"derpodcast", @"livestream", @"liveshow", @"official", @"podcast", @"stream", @"live", @"cast"];
    });
    return suffixes;
}

/**
 Removes one trailing word, never leaving a stub or another of the trailing words.
 @param name Normalized name.
 @returns The shorter name, or `nil` when nothing can be removed.
 */
static NSString *LWNameWithoutSuffix(NSString *name) {
    for (NSString *suffix in LWNameSuffixes()) {
        if (![name hasSuffix:suffix]) continue;
        NSString *rest = [name substringToIndex:name.length - suffix.length];
        if (rest.length >= LWMinimumNameLength && ![LWNameSuffixes() containsObject:rest]) return rest;
        /// "Wunder Podcast" also ends with "derpodcast". Any other word is not cut in the middle.
        if (![suffix isEqual:@"derpodcast"]) return nil;
    }
    return nil;
}

/**
 Reduces a name to what the same podcast keeps across its registrations.
 @param name Raw name, possibly absent.
 @returns A comparison key, or `nil` without letters, digits or anything beyond a trailing word such as "Live".
 */
static NSString *LWNameKey(NSString *name) {
    NSString *folded = [name stringByFoldingWithOptions:NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch | NSWidthInsensitiveSearch locale:nil];
    /// The Turkish dotless i has no decomposition, so folding leaves it distinct from i.
    folded = [folded stringByReplacingOccurrencesOfString:@"ı" withString:@"i"];
    NSString *key = [[folded componentsSeparatedByCharactersInSet:NSCharacterSet.alphanumericCharacterSet.invertedSet] componentsJoinedByString:@""];
    for (NSString *shorter = key; shorter; shorter = LWNameWithoutSuffix(shorter)) key = shorter;
    return key.length && ![LWNameSuffixes() containsObject:key] ? key : nil;
}

/**
 Reduces an address to host and path. The host alone is no identity because podcasts share hosting services.
 @param address Raw website or feed address, possibly absent.
 @returns A comparison key, or `nil` for a blank address.
 */
static NSString *LWAddressKey(NSString *address) {
    NSString *key = [address stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].lowercaseString;
    NSRange scheme = [key rangeOfString:@"^[a-z][a-z0-9+.-]*://" options:NSRegularExpressionSearch];
    if (scheme.length) key = [key substringFromIndex:NSMaxRange(scheme)];
    if ([key hasPrefix:@"www."]) key = [key substringFromIndex:4];
    NSRange query = [key rangeOfString:@"?"];
    if (query.length) key = [key substringToIndex:query.location];
    while ([key hasSuffix:@"/"]) key = [key substringToIndex:key.length - 1];
    return key.length ? key : nil;
}

/**
 Compares two optional texts.
 @param one Text or `nil`.
 @param other Text or `nil`.
 @returns `YES` for equal texts and for two absent ones.
 */
static BOOL LWSameText(NSString *one, NSString *other) {
    return one == other || [one isEqualToString:other];
}

@interface LWPodcastIdentity ()
/// Raw name behind `nameKey`, kept to recognize an unchanged registration without normalizing again.
@property (nonatomic, copy, readonly, nullable) NSString *name;
/// Raw address behind `websiteKey`.
@property (nonatomic, copy, readonly, nullable) NSString *website;
/// Raw address behind `feedKey`.
@property (nonatomic, copy, readonly, nullable) NSString *feed;
@end

@implementation LWPodcastIdentity

- (instancetype)initWithIdentifier:(NSString *)identifier name:(NSString *)name website:(NSString *)website feed:(NSString *)feed {
    self = [super init];
    if (!self) return nil;
    _identifier = [identifier copy];
    _name = [name copy];
    _website = [website copy];
    _feed = [feed copy];
    _nameKey = LWNameKey(name);
    _websiteKey = LWAddressKey(website);
    _feedKey = LWAddressKey(feed);
    return self;
}

- (BOOL)matchesName:(NSString *)name website:(NSString *)website feed:(NSString *)feed {
    return LWSameText(self.name, name) && LWSameText(self.website, website) && LWSameText(self.feed, feed);
}

@end

@implementation LWPodcastGrouping

/// These share a website or feed with another podcast or event and would otherwise disappear into its card.
+ (NSDictionary<NSString *, NSArray *> *)defaultCorrections {
    return @{@"split": @[
        @"BE0WrCNZhw", /// Podstock 2020, indoor stage
        @"N70SFELqDw", /// Podstock 2021, indoor stage
        @"qR3WC8ZPvf", /// Podstock 2019, joined with 2017
        @"QQgwEBHFuj", /// 36C3 Sendetisch, joined with the Sendezentrum stage
        @"YJ8yf6pdxT", /// Sendegarten at 36C3
        @"cLjp6C7ONi", /// Antenne Internet, joined with both registrations of Gleich und Mäßig
        @"B39eaHXn17", /// Die Zwei, joined with Brettspielradio
    ]};
}

/**
 Reads one correction list without trusting the server's shape.
 @param corrections Untrusted config value.
 @param key `merge` or `split`.
 @returns The list, or an empty one for any other shape.
 */
+ (NSArray *)listInCorrections:(id)corrections forKey:(NSString *)key {
    id list = [corrections isKindOfClass:NSDictionary.class] ? corrections[key] : nil;
    return [list isKindOfClass:NSArray.class] ? list : @[];
}

+ (NSArray<NSArray<NSString *> *> *)groupsForIdentities:(NSArray<LWPodcastIdentity *> *)identities corrections:(id)corrections {
    /// Every registration points to the shared list of its group.
    NSMutableDictionary<NSString *, NSMutableArray<NSString *> *> *groups = NSMutableDictionary.new;
    void (^join)(NSString *, NSString *) = ^(NSString *one, NSString *other) {
        NSMutableArray<NSString *> *larger = groups[one], *smaller = groups[other];
        if (larger == smaller) return;
        if (larger.count < smaller.count) {
            larger = groups[other];
            smaller = groups[one];
        }
        [larger addObjectsFromArray:smaller];
        for (NSString *member in smaller) groups[member] = larger;
    };

    /// The first registration seen with a key stands for all that share it. Websites never match feeds.
    NSMutableDictionary<NSString *, NSString *> *names = NSMutableDictionary.new;
    NSMutableDictionary<NSString *, NSString *> *websites = NSMutableDictionary.new;
    NSMutableDictionary<NSString *, NSString *> *feeds = NSMutableDictionary.new;
    void (^match)(NSMutableDictionary *, NSString *, NSString *) = ^(NSMutableDictionary *seen, NSString *key, NSString *identifier) {
        if (!key) return;
        if (seen[key]) join(seen[key], identifier);
        else seen[key] = identifier;
    };
    for (LWPodcastIdentity *identity in identities) {
        NSString *identifier = identity.identifier;
        if (!groups[identifier]) groups[identifier] = [NSMutableArray arrayWithObject:identifier];
        match(names, identity.nameKey, identifier);
        match(websites, identity.websiteKey, identifier);
        match(feeds, identity.feedKey, identifier);
    }

    for (id entry in [self listInCorrections:corrections forKey:@"merge"]) {
        if (![entry isKindOfClass:NSArray.class]) continue;
        /// The first known registration takes the others in.
        NSString *first = nil;
        for (id identifier in entry) {
            if (![identifier isKindOfClass:NSString.class] || !groups[identifier]) continue;
            if (first) join(first, identifier);
            else first = identifier;
        }
    }
    for (id identifier in [self listInCorrections:corrections forKey:@"split"]) {
        if (![identifier isKindOfClass:NSString.class] || groups[identifier].count < 2) continue;
        [groups[identifier] removeObject:identifier];
        groups[identifier] = [NSMutableArray arrayWithObject:identifier];
    }

    /// Visiting the identifiers in order meets every group at its smallest member.
    NSMutableArray<NSArray<NSString *> *> *result = NSMutableArray.new;
    NSMutableSet<NSString *> *visited = NSMutableSet.new;
    for (NSString *identifier in [groups.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
        if ([visited containsObject:identifier]) continue;
        [visited addObjectsFromArray:groups[identifier]];
        [result addObject:[groups[identifier] sortedArrayUsingSelector:@selector(compare:)]];
    }
    return result;
}

@end
