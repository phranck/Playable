//
//  Created by Frank Gregor on 03/03/2017.
//  Copyright © 2017 LAYERED. All rights reserved.
//

@interface NSViewController (Playable)

+ (instancetype)viewController;
- (void)presentAlertWithTitle:(NSString *)alertTitle messageText:(NSString *)messageText informativeText:(NSString *)informativeText style:(NSAlertStyle)alertStyle;
- (NSInteger)presentConfirmationWithTitle:(NSString *)title messageText:(NSString *)messageText informativeText:(NSString *)informativeText actionButtonTitle:(NSString *)actionButtonTitle;

@end
