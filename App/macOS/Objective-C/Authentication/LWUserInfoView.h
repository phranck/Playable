//
//  Created by Frank Gregor on 23/03/2017.
//  Copyright © 2017 LAYERED. All rights reserved.
//


@protocol LWUserInfoViewDelegate <NSObject>
- (void)userInfoViewControllerWantsLogoutAction;
- (void)userInfoViewControllerWantsUserDeleteAction;
@end

@interface LWUserInfoView : NSView

@property (nonatomic, weak) id<LWUserInfoViewDelegate> delegate;

@end
