//
//  LWShelfPlayerWords.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWShelfPlayerWords.h"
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
                                    : NSLocalizedString(@"Listen to %@ live", @"VoiceOver label on a live spine");
    return [NSString stringWithFormat:format, player.name ?: @""];
}

+ (NSString *)textOfListeners:(NSInteger)count {
    if (count <= 0) return @"";
    return [NSString stringWithFormat:count == 1 ? NSString.listenerCountSingularFormatString : NSString.listenerCountPluralFormatString, (long)count];
}

+ (NSString *)soundPage { return NSLocalizedString(@"Player Sound", @"Page of the player for speakers and volume"); }
+ (NSString *)tryAgain { return NSLocalizedString(@"Once More", @"Player, tries to connect again"); }

@end
