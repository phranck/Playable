#import "LWApplicationSession.h"
#import "LWCarPlayController.h"
#import "Macros.h"
@import CarPlay;

/// Limit the vehicle's waiting indicator without placing a deadline on playback itself.
static const NSTimeInterval LWCarPlaySelectionTimeout = 30;

/// CarPlay supplies an interface controller without a navigation window for audio apps.
@interface LWCarPlaySceneDelegate : UIResponder <CPTemplateApplicationSceneDelegate>
/// Each connection owns its templates and the pending tap for that display.
@property (nonatomic, strong, nullable) LWCarPlayController *controller;
/// A late disconnect for a replaced interface must leave the new one intact.
@property (nonatomic, weak, nullable) CPInterfaceController *interface;
/// The application retains the session when this display goes away.
@property (nonatomic, strong, nullable) LWApplicationSession *applicationSession;
@end

@implementation LWCarPlaySceneDelegate

/**
 Installs selectable lists before starting catalog preparation, including a car-only launch.
 @param scene CarPlay's template scene.
 @param interfaceController Connected vehicle interface, retained by the scene.
 */
- (void)templateApplicationScene:(CPTemplateApplicationScene *)scene didConnectInterfaceController:(CPInterfaceController *)interfaceController {
    if (self.interface == interfaceController) return;
    [self disconnect];
    self.interface = interfaceController;
    /// The phone may have no window or may already be streaming.
    LWApplicationSession *app = LWApplicationSession.sharedSession;
    if (!app.player) {
        /// A build without backend credentials cannot populate either list.
        CPListTemplate *empty = [[CPListTemplate alloc] initWithTitle:NSLocalizedString(@"Live", @"Broadcast state") sections:@[]];
        empty.emptyViewTitleVariants = @[NSLocalizedString(@"Couldn’t load podcasts.", @"Initial catalog failure")];
        [interfaceController setRootTemplate:empty animated:NO completion:nil];
        return;
    }
    self.applicationSession = app;
    /// Installation can fail synchronously or after another vehicle connects.
    __weak typeof(self) weakSelf = self;
    /// The interface owns the completion until installation finishes.
    __weak CPInterfaceController *expected = interfaceController;
    /// Keep a synchronous failure from attaching the rejected controller.
    LWCarPlayController *controller = [LWCarPlayController connectToInterfaceController:interfaceController catalog:app.catalog
                                                           userManager:app.users favorites:app.favorites player:app.player
                                                      selectionTimeout:LWCarPlaySelectionTimeout completion:^(BOOL success, NSError *error) {
        if (success || !expected || weakSelf.interface != expected) return;
        LWLogError(@"CarPlay could not install the podcast lists (%ld).", (long)error.code);
        [weakSelf disconnect];
    }];
    if (controller && self.interface == interfaceController) {
        self.controller = controller;
        [app setVisible:YES forDisplay:self];
    }
}

/// Connection and foreground entry can both report the same display.
- (void)sceneWillEnterForeground:(UIScene *)scene {
    if (self.controller) [self.applicationSession setVisible:YES forDisplay:self];
}

/// The phone may still need catalog updates while another car app is visible.
- (void)sceneDidEnterBackground:(UIScene *)scene {
    [self.applicationSession setVisible:NO forDisplay:self];
}

/// Retire the last tap and image requests without stopping the application's player.
- (void)disconnect {
    [self.applicationSession setVisible:NO forDisplay:self];
    [self.controller disconnect];
    self.controller = nil;
    self.interface = nil;
    self.applicationSession = nil;
}

/// Match the disconnect to its original interface before releasing the lists.
- (void)templateApplicationScene:(CPTemplateApplicationScene *)scene didDisconnectInterfaceController:(CPInterfaceController *)interfaceController {
    if (self.interface == interfaceController) [self disconnect];
}

/// A later template disconnect is harmless if UIKit tears down the scene first.
- (void)sceneDidDisconnect:(UIScene *)scene {
    [self disconnect];
}
@end
