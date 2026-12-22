#import "LWChannel+PodcastText.h"

@implementation LWChannel (PodcastText)

+ (NSString *)podcastTextFromValue:(id)value {
    if (![value isKindOfClass:NSString.class]) return nil;
    /// A blank field must not leave an empty row in the details.
    NSString *text = [value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    return text.length ? text : nil;
}

- (NSString *)podcastTitle { return [LWChannel podcastTextFromValue:self.name] ?: self.channelId; }
- (NSString *)podcastCreator { return [LWChannel podcastTextFromValue:self.creator]; }
- (NSString *)podcastSummary { return [LWChannel podcastTextFromValue:self.channelDescription]; }

@end
