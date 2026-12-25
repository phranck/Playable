//
//  LWChaptersFile.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWChaptersFile.h"
#import "LWPlainText.h"
#import "LWWebAddress.h"

const NSUInteger LWChaptersFileLargestSize = 2 << 20;

static const NSUInteger kMostChapters = 1000;
/// Nothing anybody listens to is longer, in seconds.
static const NSTimeInterval kLatestStart = 1000 * 3600;

NSArray<LWEpisodeChapter *> *LWChaptersFromFile(NSData *data, NSURL *address) {
    NSDictionary *file = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    NSArray *list = [file isKindOfClass:NSDictionary.class] ? file[@"chapters"] : nil;
    if (![list isKindOfClass:NSArray.class]) return @[];

    NSMutableArray<LWEpisodeChapter *> *chapters = NSMutableArray.new;
    for (NSDictionary *each in list) {
        if (chapters.count >= kMostChapters) break;
        if (![each isKindOfClass:NSDictionary.class]) continue;
        NSString *(^text)(NSString *) = ^NSString *(NSString *key) { return [each[key] isKindOfClass:NSString.class] ? each[key] : nil; };
        NSNumber *start = each[@"startTime"];
        NSString *title = LWPlainName(text(@"title"));
        BOOL isHidden = [each[@"toc"] isEqual:@NO];
        if (isHidden || !title.length || ![start isKindOfClass:NSNumber.class]) continue;
        if (!(start.doubleValue >= 0 && start.doubleValue <= kLatestStart)) continue;
        [chapters addObject:[[LWEpisodeChapter alloc] initWithStart:start.doubleValue title:title address:LWWebAddress(text(@"url"), address)]];
    }
    return [chapters sortedArrayUsingDescriptors:@[[NSSortDescriptor sortDescriptorWithKey:@"start" ascending:YES]]];
}
