#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Name of the Parse config parameter whose value `groupsForIdentities:corrections:` accepts.
FOUNDATION_EXPORT NSString *const LWPodcastGroupingParameter;

/**
 What identifies the podcast behind one registration. Immutable, with every comparison key computed once.

 A podcast can be registered several times. The name, the website and the feed say which registrations
 belong together. Each key is `nil` when its source is absent or says nothing about the podcast.
 */
@interface LWPodcastIdentity : NSObject

/// The registration's own `objectId`.
@property (nonatomic, copy, readonly) NSString *identifier;
/// The name in lowercase without accents, spaces, punctuation and trailing words such as `live`.
@property (nonatomic, copy, readonly, nullable) NSString *nameKey;
/// The whole website address without scheme, `www.`, query and trailing slash.
@property (nonatomic, copy, readonly, nullable) NSString *websiteKey;
/// The feed address, normalized like the website and never compared with one.
@property (nonatomic, copy, readonly, nullable) NSString *feedKey;

/**
 Normalizes the fields of one registration.
 @param identifier Nonempty `objectId`.
 @param name Raw name, possibly absent.
 @param website Raw website address, possibly absent.
 @param feed Raw feed address, possibly absent.
 */
- (instancetype)initWithIdentifier:(NSString *)identifier name:(nullable NSString *)name
                           website:(nullable NSString *)website feed:(nullable NSString *)feed NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

/**
 Tells whether the normalized form of these raw fields is already known.
 @param name Raw name, possibly absent.
 @param website Raw website address, possibly absent.
 @param feed Raw feed address, possibly absent.
 @returns `YES` when all three equal the values this identity was created from.
 */
- (BOOL)matchesName:(nullable NSString *)name website:(nullable NSString *)website feed:(nullable NSString *)feed;

@end

/// Decides which registrations are the same podcast. Pure and free of Parse, for the apps and for tools.
@interface LWPodcastGrouping : NSObject

/// Corrections for the production catalog, in force until the Parse config supplies its own.
@property (class, nonatomic, readonly) NSDictionary<NSString *, NSArray *> *defaultCorrections;

/**
 Groups registrations by name, website and feed, then applies the corrections made by hand.

 Any single match joins two registrations, and matches carry over: a shared name between A and B and a
 shared website between B and C put all three together. After the rule every `merge` entry joins its
 registrations with their groups, and finally every `split` entry leaves its group. The rest of that
 group stays together even if only the removed registration connected it.

 The result does not depend on the order of the input.

 @param identities One entry per registration. A repeated identifier counts once.
 @param corrections Untrusted `{"merge": [["idA", "idB"]], "split": ["idC"]}`. Entries of another shape
        and unknown identifiers are ignored.
 @returns Every identifier exactly once. Members are sorted, groups are ordered by their first member.
 */
+ (NSArray<NSArray<NSString *> *> *)groupsForIdentities:(NSArray<LWPodcastIdentity *> *)identities
                                            corrections:(nullable id)corrections;

@end

NS_ASSUME_NONNULL_END
