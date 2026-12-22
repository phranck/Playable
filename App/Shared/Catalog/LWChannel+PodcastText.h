#import "LWChannel.h"

NS_ASSUME_NONNULL_BEGIN

/// Text rules common to every place that names a podcast. Values always reflect the latest adopted object.
@interface LWChannel (PodcastText)
/// A nonempty display name, falling back to the catalog identifier if necessary.
@property (nonatomic, readonly) NSString *podcastTitle;
/// The speaker or publisher. Empty and null fields yield `nil`.
@property (nonatomic, readonly, nullable) NSString *podcastCreator;
/// The full selectable description or `nil` if absent.
@property (nonatomic, readonly, nullable) NSString *podcastSummary;
/**
 Normalizes an optional Parse field for display.
 @param value A string, missing field or null marker.
 @returns Text without surrounding whitespace, or `nil` for absent content.
 */
+ (nullable NSString *)podcastTextFromValue:(nullable id)value;
@end

NS_ASSUME_NONNULL_END
