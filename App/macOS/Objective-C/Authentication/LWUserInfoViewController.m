//
//  Created by Frank Gregor on 23/03/2017.
//  Copyright © 2017 LAYERED. All rights reserved.
//

#import "LWUserInfoViewController.h"

@implementation LWUserInfoViewController

- (void)loadView {
    self.view = LWUserInfoView.new;
}

- (NSSize)preferredContentSize {
    return NSMakeSize(280.0, 250.0);
}

- (void)setDelegate:(id<LWUserInfoViewDelegate>)delegate {
    [(LWUserInfoView *)self.view setDelegate:delegate];
}

- (void)dealloc {
    LWLog(@"dealloc");
}

@end
