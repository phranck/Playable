//
//  Created by Frank Gregor on 28/03/2017.
//  Copyright © 2017 LAYERED. All rights reserved.
//

#import "LWPlayerPlayPauseButton.h"

@implementation LWPlayerPlayPauseButton

+ (instancetype)buttonWithSize:(NSSize)buttonSize actionHandler:(LWButtonAction)actionHandler {
    let _button = [super buttonWithSize:buttonSize actionHandler:actionHandler];
    _button.style = LWBaseButtonStyleRound;

    return _button;
}

// The button offers what pressing it will do, so a playing stream shows a pause mark.
- (void)drawRect:(NSRect)dirtyRect {
    let playing = (self.state == NSControlStateValueOn);

    [self drawSymbolNamed:(playing ? @"pause.circle.fill" : @"play.circle.fill")
              description:(playing
                           ? NSLocalizedString(@"Pause", @"Player button")
                           : NSLocalizedString(@"Play", @"Player button"))];
}

@end
