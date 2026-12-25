//
//  LWShelfPlayerWords.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWShelfPlayerWords.h"
#import "LWAppLanguage.h"
#import "LWEpisode.h"
#import "LWPlaybackSession.h"
#import "LWShelfWords.h"
#import "Macros.h"
#import "NSString+Playable.h"

@implementation LWShelfPlayerWords

+ (NSString *)textOfTime:(NSTimeInterval)seconds {
    let all = (long)MAX(0, seconds);
    if (all >= 3600) return [NSString stringWithFormat:@"%ld:%02ld:%02ld", all / 3600, all / 60 % 60, all % 60];
    return [NSString stringWithFormat:@"%ld:%02ld", all / 60, all % 60];
}

+ (NSString *)messageOfPlayer:(LWShelfPlayer *)player {
    switch (player.state.sound) {
        case LWShelfPlayerSoundConnecting:
            return player.showsLoading ? NSLocalizedString(@"Connecting…", @"Player") : nil;
        case LWShelfPlayerSoundReconnecting:
            return NSLocalizedString(@"Reconnecting", @"Player");
        case LWShelfPlayerSoundMissing:
            return NSLocalizedString(@"Nothing is coming in right now.", @"Player");
        case LWShelfPlayerSoundEnded:
            return NSLocalizedString(@"The broadcast is over.", @"Player");
        default:
            return nil;
    }
}

+ (NSString *)labelOfButton:(LWShelfPlayer *)player {
    let format = player.offersPause ? NSLocalizedString(@"Pause %@", @"VoiceOver label on a live spine")
                                    : player.episode ? NSLocalizedString(@"Play %@", @"VoiceOver label of the button of an episode")
                                    : NSLocalizedString(@"Listen to %@ live", @"VoiceOver label on a live spine");
    return [NSString stringWithFormat:format, player.episode.title ?: player.name ?: @""];
}

+ (NSString *)lineOfPlayer:(LWShelfPlayer *)player {
    return [self messageOfPlayer:player] ?: (player.episode ? player.name ?: @"" : [self textOfTime:player.heardTime]);
}

+ (NSString *)restOfPlayer:(LWShelfPlayer *)player {
    return player.episode && player.length > 0 ? [LWShelfWords restOfLength:player.length - player.heardTime] : @"";
}

+ (NSString *)progressOfPlayer:(LWShelfPlayer *)player {
    let heard = [LWAppLanguage textOfDuration:player.heardTime], length = [LWAppLanguage textOfDuration:player.length];
    let index = player.chapterIndex;
    if (index == NSNotFound) return [NSString stringWithFormat:NSLocalizedString(@"%@ of %@", @"VoiceOver value of the band"), heard, length];
    return [NSString stringWithFormat:NSLocalizedString(@"%@ of %@, chapter %@", @"VoiceOver value of the band"), heard, length, player.chapters[index].title];
}

+ (NSString *)textOfListeners:(NSInteger)count {
    if (count <= 0) return @"";
    return [NSString stringWithFormat:count == 1 ? NSString.listenerCountSingularFormatString : NSString.listenerCountPluralFormatString, (long)count];
}

+ (NSString *)soundPage { return NSLocalizedString(@"Player Sound", @"Page of the player for speakers and volume"); }
+ (NSString *)chaptersPage { return NSLocalizedString(@"Chapters", @"Page of the player"); }
+ (NSString *)skipBack { return [NSString stringWithFormat:NSLocalizedString(@"%ld seconds back", @"Button of the player"), (long)LWSkipBackTime]; }
+ (NSString *)skipAhead { return [NSString stringWithFormat:NSLocalizedString(@"%ld seconds ahead", @"Button of the player"), (long)LWSkipAheadTime]; }
+ (NSString *)tryAgain { return NSLocalizedString(@"Retry", @"Player, tries to connect again"); }

@end
