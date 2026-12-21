//
//  Created by Frank Gregor on 04/04/2017.
//  Copyright © 2017 LAYERED. All rights reserved.
//

#import "LWPlayerStopButton.h"

@implementation LWPlayerStopButton

+ (instancetype)buttonWithSize:(NSSize)buttonSize actionHandler:(LWButtonAction)actionHandler {
    let _button = [super buttonWithSize:buttonSize actionHandler:actionHandler];
    _button.style = LWBaseButtonStyleRound;

    return _button;
}

- (void)drawRect:(NSRect)dirtyRect {
    [self drawSymbolNamed:@"stop.circle.fill" description:NSLocalizedString(@"Stop", @"Player button")];
}

@end
