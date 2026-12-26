//
//  LWEpisodeWords.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWEpisodeWords.h"
#import "LWAppLanguage.h"
#import "LWShelfWords.h"
#import "Macros.h"

@implementation LWEpisodeWords

/// Writes a date by a template. The formatters are kept, because a list asks for every row it shows.
+ (NSString *)textOfDate:(NSDate *)date template:(NSString *)template {
    static NSMutableDictionary<NSString *, NSDateFormatter *> *formatters;
    static NSLocale *locale;
    // The language may have changed since the last call.
    if (![locale isEqual:LWAppLanguage.locale]) {
        locale = LWAppLanguage.locale;
        formatters = NSMutableDictionary.new;
    }
    var formatter = formatters[template];
    if (!formatter) {
        formatter = NSDateFormatter.new;
        formatter.locale = locale;
        [formatter setLocalizedDateFormatFromTemplate:template];
        formatters[template] = formatter;
    }
    return [formatter stringFromDate:date];
}

+ (BOOL)isThisYear:(NSDate *)date { return [NSCalendar.currentCalendar isDate:date equalToDate:NSDate.date toUnitGranularity:NSCalendarUnitYear]; }
+ (NSString *)textOfDate:(NSDate *)date { return [self textOfDate:date template:[self isThisYear:date] ? @"dMMM" : @"dMMMyyyy"]; }
+ (NSString *)longTextOfDate:(NSDate *)date { return [self textOfDate:date template:[self isThisYear:date] ? @"dMMMM" : @"dMMMMyyyy"]; }

/// Joins what there is with commas.
+ (NSString *)join:(NSArray<NSString *> *)parts {
    return [[parts filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"length > 0"]] componentsJoinedByString:@", "];
}

+ (NSString *)lineOfEpisode:(LWEpisode *)episode {
    var summary = [episode.summary stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    // The full stop would stand before the comma.
    if ([summary hasSuffix:@"."] && ![summary hasSuffix:@".."]) summary = [summary substringToIndex:summary.length - 1];
    return [self join:@[summary, episode.date ? [self textOfDate:episode.date] : @""]];
}

+ (NSString *)timeOfEpisode:(LWEpisode *)episode {
    if (episode.duration <= 0) return @"";
    return episode.position > 0 ? [LWShelfWords restOfLength:episode.duration - episode.position] : [LWShelfWords textOfLength:episode.duration];
}

+ (NSString *)factsOfEpisode:(LWEpisode *)episode {
    return [self join:@[episode.date ? [self textOfDate:episode.date] : @"", [self timeOfEpisode:episode]]];
}

+ (NSString *)labelOfEpisode:(LWEpisode *)episode {
    let length = episode.duration > 0 ? [LWAppLanguage textOfDuration:episode.duration] : @"";
    var state = episode.isHeard ? NSLocalizedString(@"Heard", @"VoiceOver state of an episode") : NSLocalizedString(@"Not heard", @"VoiceOver state of an episode");
    if (episode.position > 0 && episode.duration > 0) state = [self timeOfEpisode:episode];
    return [self join:@[episode.title, episode.date ? [self longTextOfDate:episode.date] : @"", length, state]];
}

@end
