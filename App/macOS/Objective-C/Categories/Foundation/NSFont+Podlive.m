//
//  Created by Frank Gregor on 31/05/2017.
//  Copyright © 2017 LAYERED. All rights reserved.
//

#import "NSFont+Podlive.h"
#import "PlayableMac-Swift.h"

// Both languages use the font names defined in `PodliveFont.swift`.

@implementation NSFont (Podlive)

+ (NSString *)podliveRegularFontName    { return LWPodliveFont.regularName; }
+ (NSString *)podliveMediumFontName     { return LWPodliveFont.mediumName; }
+ (NSString *)podliveBoldFontName       { return LWPodliveFont.boldName; }

@end
