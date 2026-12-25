//
//  Created by Frank Gregor on 11/03/2017.
//  Copyright © 2017 LAYERED. All rights reserved.
//

#import "NSString+Playable.h"

@implementation NSString (Playable)

+ (NSString *)listenerCountSingularFormatString {
    return NSLocalizedString(@"%li Listener", @"litenerCountSingularFormatString");
}

+ (NSString *)listenerCountPluralFormatString {
    return NSLocalizedString(@"%li Listeners", @"litenerCountPluralFormatString");
}

@end
