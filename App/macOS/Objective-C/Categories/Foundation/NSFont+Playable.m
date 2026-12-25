//
//  Created by Frank Gregor on 31/05/2017.
//  Copyright © 2017 LAYERED. All rights reserved.
//

#import "NSFont+Playable.h"
#import "PlayableMac-Swift.h"

// Both languages use the font names defined in `PlayableFont.swift`.

@implementation NSFont (Playable)

+ (NSString *)playableRegularFontName    { return LWPlayableFont.regularName; }
+ (NSString *)playableMediumFontName     { return LWPlayableFont.mediumName; }
+ (NSString *)playableBoldFontName       { return LWPlayableFont.boldName; }

@end
