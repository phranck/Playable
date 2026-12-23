#import <XCTest/XCTest.h>
#import "LWSettingsPreferences.h"
#import "LWAppLanguage.h"
#import "LWSettingsViewController.h"
#import "LWAppearanceViewController.h"
#import "LWLanguageViewController.h"
#import "LWCatalogViewController.h"
#import "LWArtworkLoader.h"
#import "LWArtworkView.h"
#import "LWPlayerPanel.h"
#import "LWAudioSettingsViewController.h"
#import "LWUserManager.h"
#import "LWAccountSession.h"
#import "PFUser+Playable.h"

/// A detached catalog has no subscription or pending fetch.
@interface LWChannelManager (SettingsTesting)
- (instancetype)initSingleton;
@end

/// Construct an isolated manager without asking for the shared listener.
@interface LWUserManager (SettingsTesting)
- (instancetype)initSingleton;
@end

/// Toolbar navigation is available before guest preparation finishes.
@interface LWSettingsUsers : LWUserManager
@end

@implementation LWSettingsUsers
/// Keep the test independent of the Parse installation and its persistent user.
- (PFUser *)currentUser { return nil; }
@end

/// Exercise the same actions that the navigation items dispatch in the app.
@interface LWCatalogViewController (SettingsTesting)
/// Open the settings sheet from a mounted navigation item.
- (void)showSettings;
/// Open the account sheet from its navigation item.
- (void)showAccount;
/**
 Shared presentation path for the toolbar and Settings.
 @param presenter Controller below the account sheet.
 */
- (void)presentAccountFrom:(UIViewController *)presenter;
@end

/// Opening either entry point must not submit an account request.
@interface LWSettingsAccountService : NSObject <LWAccountService>
@end
@implementation LWSettingsAccountService
- (void)performRequest:(LWAccountRequest *)request reply:(LWAccountReply)reply { XCTFail(@"Unexpected account request"); }
@end

/// Reach the phone window's delegate without connecting a scene or creating the application session.
@interface LWSceneDelegate : UIResponder <UIWindowSceneDelegate>
/// A hidden window owned by the test.
@property (nonatomic, strong) UIWindow *window;
/// Preferences of the isolated suite instead of the standard domain.
@property (nonatomic, strong) LWSettingsPreferences *appearance;
/**
 The handler that production registers for appearance changes.
 @param note Publication from the settings sheet.
 */
- (void)appearanceChanged:(NSNotification *)note;
@end

/// Capture the modal request without attaching a host application or a window.
@interface LWSettingsCatalog : LWCatalogViewController
/// The request is initially absent and is retained for the duration of the assertion.
@property (nonatomic, strong) UIViewController *sheet;
/// Last controller asked to show the account, initially `nil`.
@property (nonatomic, weak) UIViewController *accountPresenter;
@end

@implementation LWSettingsCatalog
/// UIKit cannot present above a detached Settings sheet. Record that request without forwarding it.
- (void)presentAccountFrom:(UIViewController *)presenter {
    self.accountPresenter = presenter;
    if (presenter == self) [super presentAccountFrom:presenter];
}
- (void)presentViewController:(UIViewController *)controller animated:(BOOL)animated completion:(void (^)(void))completion {
    self.sheet = controller;
    if (completion) completion();
}
@end

/// The test checks the override in the suite's persistent domain, excluding inherited languages.
static NSString *const LWLanguageOverride = @"AppleLanguages";
/// Three theme choices, three player colors and two foreground modes.
static const NSUInteger LWPreviewCount = 8;

/// Every test owns a unique suite. No window, app delegate, account or audio service is needed.
@interface LWSettingsTests : XCTestCase
/// Used to reopen the same installation with fresh defaults and preferences objects.
@property (nonatomic, copy) NSString *suite;
/// Initial preferences for the test.
@property (nonatomic, strong) LWSettingsPreferences *preferences;
@end

@implementation LWSettingsTests

- (void)setUp {
    [super setUp];
    NSString *suite = [NSString stringWithFormat:@"%@.%@", NSStringFromClass(self.class), NSUUID.UUID.UUIDString];
    self.suite = suite;
    self.preferences = [self reopen];
    NSUserDefaults *defaults = self.preferences.defaults;
    [self addTeardownBlock:^{ [defaults removePersistentDomainForName:suite]; }];
}

/// Reconstruct both layers so an in-memory selection alone cannot satisfy a relaunch assertion.
- (LWSettingsPreferences *)reopen {
    NSUserDefaults *store = [[NSUserDefaults alloc] initWithSuiteName:self.suite];
    return [[LWSettingsPreferences alloc] initWithDefaults:store];
}

/// The example in the mockup has a dynamic player. A new installation starts with no tint.
- (void)testMacDefaultsOnFirstLaunch {
    XCTAssertEqual(self.preferences.interfaceStyle, UIUserInterfaceStyleUnspecified);
    XCTAssertEqual(self.preferences.playerColor, LWSettingsPlayerColorNone);
    XCTAssertFalse(self.preferences.tintsPlayerDecorations);
    XCTAssertTrue(self.preferences.defaults.showsSpectrumAnalyzer);
    XCTAssertEqual(self.preferences.defaults.spectrumStyle, LWSpectrumStyleFromTheFloor);
    XCTAssertEqual(self.preferences.language, LWSettingsLanguageSystem);
    XCTAssertEqual([self.preferences.defaults persistentDomainForName:self.suite].count, 0U);
}

/// Each combination survives reopening without resetting another group.
- (void)testAppearanceChoicesPersistIndependently {
    for (NSNumber *style in @[@(UIUserInterfaceStyleDark), @(UIUserInterfaceStyleLight), @(UIUserInterfaceStyleUnspecified)]) {
        self.preferences.interfaceStyle = style.integerValue;
        for (NSNumber *color in @[@(LWSettingsPlayerColorDynamic), @(LWSettingsPlayerColorSystem), @(LWSettingsPlayerColorNone)]) {
            self.preferences.playerColor = color.integerValue;
            for (NSNumber *tinted in @[@YES, @NO]) {
                self.preferences.tintsPlayerDecorations = tinted.boolValue;
                LWSettingsPreferences *fresh = [self reopen];
                XCTAssertEqual(fresh.interfaceStyle, style.integerValue);
                XCTAssertEqual(fresh.playerColor, color.integerValue);
                XCTAssertEqual(fresh.tintsPlayerDecorations, tinted.boolValue);
                XCTAssertTrue(fresh.defaults.showsSpectrumAnalyzer);
            }
        }
    }
}

/// Observers can read the stored value synchronously. A repeated choice produces no duplicate event.
- (void)testAppearanceChangeIsScopedToTheInjectedStore {
    __block NSUInteger changes = 0;
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    id token = [center addObserverForName:LWSettingsAppearanceDidChangeNotification object:self.preferences.defaults queue:nil
                              usingBlock:^(NSNotification *event) {
        LWSettingsPreferences *current = [[LWSettingsPreferences alloc] initWithDefaults:event.object];
        XCTAssertEqual(current.playerColor, LWSettingsPlayerColorSystem);
        changes++;
    }];
    [self addTeardownBlock:^{ [center removeObserver:token]; }];
    self.preferences.playerColor = LWSettingsPlayerColorSystem;
    self.preferences.playerColor = LWSettingsPlayerColorSystem;
    XCTAssertEqual(changes, 1U);
}

/**
 Connects the production delegate to the isolated suite. The window never becomes visible.
 @returns A delegate without an application session, so no account or audio service starts.
 */
- (LWSceneDelegate *)detachedScene {
    LWSceneDelegate *scene = LWSceneDelegate.new;
    scene.appearance = self.preferences;
    scene.window = [[UIWindow alloc] initWithFrame:CGRectMake(0, 0, 100, 100)];
    return scene;
}

/// The window behind the settings sheet follows each theme, and Auto removes the override again.
- (void)testPhoneWindowFollowsLightDarkAndAuto {
    LWSceneDelegate *scene = self.detachedScene;
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserver:scene selector:@selector(appearanceChanged:) name:LWSettingsAppearanceDidChangeNotification object:self.preferences.defaults];
    [self addTeardownBlock:^{ [center removeObserver:scene]; }];
    for (NSNumber *style in @[@(UIUserInterfaceStyleDark), @(UIUserInterfaceStyleLight), @(UIUserInterfaceStyleUnspecified)]) {
        self.preferences.interfaceStyle = style.integerValue;
        XCTAssertEqual(scene.window.overrideUserInterfaceStyle, style.integerValue);
        self.preferences.playerColor = LWSettingsPlayerColorSystem;
        self.preferences.playerColor = LWSettingsPlayerColorNone;
        XCTAssertEqual(scene.window.overrideUserInterfaceStyle, style.integerValue);
    }
}

/// Without a cover color, tinted controls stay neutral in both themes.
- (void)testTintedControlsNeedACoverColorInBothThemes {
    for (NSNumber *style in @[@(UIUserInterfaceStyleLight), @(UIUserInterfaceStyleDark)]) {
        UITraitCollection *traits = [UITraitCollection traitCollectionWithUserInterfaceStyle:style.integerValue];
        for (NSNumber *tinted in @[@NO, @YES]) {
            self.preferences.tintsPlayerDecorations = tinted.boolValue;
            UIColor *ink = nil;
            self.preferences.playerColor = LWSettingsPlayerColorSystem;
            UIColor *surface = [LWPlayerPanel surfaceForCover:nil preferences:self.preferences traits:traits foreground:&ink];
            XCTAssertEqualObjects(surface, UIColor.systemBlueColor);
            XCTAssertTrue([ink isEqual:UIColor.whiteColor] || [ink isEqual:UIColor.blackColor]);
            for (NSNumber *color in @[@(LWSettingsPlayerColorNone), @(LWSettingsPlayerColorDynamic)]) {
                self.preferences.playerColor = color.integerValue;
                surface = [LWPlayerPanel surfaceForCover:nil preferences:self.preferences traits:traits foreground:&ink];
                XCTAssertEqualObjects(surface, UIColor.secondarySystemGroupedBackgroundColor);
                XCTAssertEqualObjects(ink, UIColor.labelColor);
            }
        }
    }
}

/// An earlier build stored this flag and covered the artwork with a gray copy before the app switcher appeared.
- (void)testStoredGrayscaleChoiceLeavesCoversUnchanged {
    NSDictionary *stored = @{@"GrayscaleCoversInAppSwitcher": @YES, @"InterfaceStyle": @(UIUserInterfaceStyleDark), @"PlayerTintMode": @1};
    [self.preferences.defaults setPersistentDomain:stored forName:self.suite];
    self.preferences = [self reopen];
    /// The other choices of the same installation survive the update.
    XCTAssertEqual(self.preferences.interfaceStyle, UIUserInterfaceStyleDark);
    XCTAssertEqual(self.preferences.playerColor, LWSettingsPlayerColorDynamic);

    LWSceneDelegate *delegate = self.detachedScene;
    LWArtworkView *cover = [[LWArtworkView alloc] initWithFrame:delegate.window.bounds];
    UIImage *image = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(1, 1)] imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [UIColor.redColor setFill];
        [context fillRect:CGRectMake(0, 0, 1, 1)];
    }];
    cover.image = image;
    [delegate.window addSubview:cover];
    /// The delegate ignores the scene argument in both callbacks.
    UIScene *scene = (id)NSNull.null;
    if ([delegate respondsToSelector:@selector(sceneWillResignActive:)]) [delegate sceneWillResignActive:scene];
    [delegate sceneDidEnterBackground:scene];
    XCTAssertEqual(cover.image, image);
    XCTAssertEqual(cover.subviews.count, 0U);
    XCTAssertEqual(delegate.window.subviews.lastObject, cover);
}

/// Check the exact array that the app requests at launch and the absence of an override for System.
- (void)testLanguageSelectionAndSystemFallbackAfterRelaunch {
    LWLanguageViewController *page = [[LWLanguageViewController alloc] initWithPreferences:self.preferences];
    UITableView *table = page.tableView;
    NSArray *names = @[@"System", @"Deutsch", @"English", @"Español", @"Français", @"Türkçe"];
    /// System has no entry because it removes the override.
    NSDictionary *codes = @{@(LWSettingsLanguageGerman): @"de", @(LWSettingsLanguageEnglish): @"en",
                            @(LWSettingsLanguageSpanish): @"es", @(LWSettingsLanguageFrench): @"fr",
                            @(LWSettingsLanguageTurkish): @"tr"};
    XCTAssertEqual([table numberOfRowsInSection:0], (NSInteger)names.count);
    for (NSNumber *choice in @[@(LWSettingsLanguageGerman), @(LWSettingsLanguageEnglish), @(LWSettingsLanguageSpanish),
                               @(LWSettingsLanguageFrench), @(LWSettingsLanguageTurkish), @(LWSettingsLanguageSystem)]) {
        NSIndexPath *path = [NSIndexPath indexPathForRow:choice.integerValue inSection:0];
        [page tableView:table didSelectRowAtIndexPath:path];
        LWSettingsPreferences *fresh = [self reopen];
        XCTAssertEqual(fresh.language, choice.integerValue);
        NSDictionary *domain = [fresh.defaults persistentDomainForName:self.suite];
        NSString *identifier = codes[choice];
        XCTAssertEqualObjects(domain[LWLanguageOverride], identifier ? @[identifier] : nil);
        LWLanguageViewController *reopened = [[LWLanguageViewController alloc] initWithPreferences:fresh];
        for (NSUInteger index = 0; index < names.count; index++) {
            NSIndexPath *row = [NSIndexPath indexPathForRow:index inSection:0];
            UITableViewCell *cell = [reopened tableView:reopened.tableView cellForRowAtIndexPath:row];
            UIListContentConfiguration *content = (UIListContentConfiguration *)cell.contentConfiguration;
            XCTAssertEqualObjects(content.text, names[index]);
            XCTAssertEqual(cell.accessoryType, row.row == path.row ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone);
        }
    }
}

/**
 Finds the mounted controls by their actual target in display order.
 @param view Root or nested content container.
 @param target Controller that owns the registered actions.
 @param controls Collected choices followed by the analyzer switch.
 */
- (void)collectControlsIn:(UIView *)view target:(UIViewController *)target into:(NSMutableArray<UIControl *> *)controls {
    if ([view isKindOfClass:UIControl.class] && [((UIControl *)view).allTargets containsObject:target]) {
        /// `LWAppIconTests` covers the icons, which iOS stores instead of these preferences.
        NSArray *actions = [(UIControl *)view actionsForTarget:target forControlEvent:UIControlEventTouchUpInside];
        if (![actions containsObject:@"selectIcon:"]) [controls addObject:(UIControl *)view];
        return;
    }
    NSArray *children = [view isKindOfClass:UIStackView.class] ? ((UIStackView *)view).arrangedSubviews : view.subviews;
    for (UIView *child in children) [self collectControlsIn:child target:target into:controls];
}

/**
 A hostless test has no UIApplication to dispatch target actions. Invoke the selector registered by the page.
 @param control The mounted preview or switch.
 @param page The expected action receiver.
 @param event A tap or a switch value change.
 */
- (void)activate:(UIControl *)control on:(LWAppearanceViewController *)page event:(UIControlEvents)event {
    NSArray<NSString *> *actions = [control actionsForTarget:page forControlEvent:event];
    XCTAssertTrue(control.enabled);
    XCTAssertEqual(actions.count, 1U);
    if (!control.enabled || actions.count != 1) return;
    SEL action = NSSelectorFromString(actions.firstObject);
    NSMethodSignature *signature = [page methodSignatureForSelector:action];
    const NSUInteger senderIndex = 2;
    XCTAssertEqual(signature.numberOfArguments, senderIndex + 1);
    if (signature.numberOfArguments != senderIndex + 1) return;
    NSInvocation *invocation = [NSInvocation invocationWithMethodSignature:signature];
    invocation.selector = action;
    [invocation setArgument:&control atIndex:senderIndex];
    [invocation invokeWithTarget:page];
}

/// Validate each preview binding, including Auto at the end of the first row.
- (void)testGraphicalChoicesUpdateSelectionAndStoredValues {
    LWAppearanceViewController *page = [[LWAppearanceViewController alloc] initWithPreferences:self.preferences];
    NSMutableArray<UIControl *> *controls = NSMutableArray.new;
    [self collectControlsIn:page.view target:page into:controls];
    XCTAssertEqual(controls.count, LWPreviewCount + 1);
    if (controls.count != LWPreviewCount + 1) return;
    NSArray *initial = @[@NO, @NO, @YES, @YES, @NO, @NO, @YES, @NO];
    for (NSUInteger index = 0; index < LWPreviewCount; index++) {
        UIControl *control = controls[index];
        XCTAssertEqual(control.selected, [initial[index] boolValue]);
        XCTAssertTrue(control.accessibilityLabel.length > 0);
        XCTAssertTrue((control.accessibilityTraits & UIAccessibilityTraitButton) != 0);
    }
    /// Visit the initial selections again after selecting their alternatives.
    for (NSUInteger step = 0; step < 2 * LWPreviewCount; step++) {
        NSUInteger index = step % LWPreviewCount;
        UIControl *control = controls[index];
        [self activate:control on:page event:UIControlEventTouchUpInside];
        XCTAssertTrue(control.selected);
        XCTAssertTrue((control.accessibilityTraits & UIAccessibilityTraitSelected) != 0);
        NSUInteger selected = 0;
        for (UIControl *peer in ((UIStackView *)control.superview).arrangedSubviews) {
            if (peer.selected) selected++;
        }
        XCTAssertEqual(selected, 1U);
        LWSettingsPreferences *stored = [self reopen];
        NSArray *matches = @[@(stored.interfaceStyle == UIUserInterfaceStyleLight), @(stored.interfaceStyle == UIUserInterfaceStyleDark),
                             @(stored.interfaceStyle == UIUserInterfaceStyleUnspecified),
                             @(stored.playerColor == LWSettingsPlayerColorNone), @(stored.playerColor == LWSettingsPlayerColorDynamic),
                             @(stored.playerColor == LWSettingsPlayerColorSystem), @(!stored.tintsPlayerDecorations), @(stored.tintsPlayerDecorations)];
        XCTAssertTrue([matches[index] boolValue]);
    }
}

/// The analyzer switch must use the shared playback property without changing the saved style.
- (void)testAnalyzerSwitchPreservesStyleAcrossRelaunch {
    self.preferences.defaults.spectrumStyle = LWSpectrumStyleFromTheMiddle;
    for (NSNumber *enabled in @[@NO, @YES]) {
        LWAppearanceViewController *page = [[LWAppearanceViewController alloc] initWithPreferences:[self reopen]];
        NSMutableArray<UIControl *> *controls = NSMutableArray.new;
        [self collectControlsIn:page.view target:page into:controls];
        UISwitch *toggle = (UISwitch *)controls.lastObject;
        XCTAssertTrue([toggle isKindOfClass:UISwitch.class]);
        if (![toggle isKindOfClass:UISwitch.class]) return;
        XCTAssertNotEqual(toggle.on, enabled.boolValue);
        toggle.on = enabled.boolValue;
        [self activate:toggle on:page event:UIControlEventValueChanged];
        NSUserDefaults *fresh = [self reopen].defaults;
        XCTAssertEqual(fresh.showsSpectrumAnalyzer, enabled.boolValue);
        XCTAssertEqual(fresh.spectrumStyle, LWSpectrumStyleFromTheMiddle);
    }
}

/// Without external flows, only Appearance and Language remain. Both push onto the same stack.
- (void)testMissingDestinationsLeaveOnlyTheBuiltInPages {
    self.preferences.interfaceStyle = UIUserInterfaceStyleDark;
    self.preferences.language = LWSettingsLanguageGerman;
    LWSettingsViewController *root = [[LWSettingsViewController alloc] initWithDefaults:self.preferences.defaults
        username:nil presentAccount:nil audio:nil about:nil acknowledgments:nil];
    UINavigationController *sheet = root.settingsSheet;
    XCTAssertEqual(sheet.overrideUserInterfaceStyle, UIUserInterfaceStyleDark);
    XCTAssertEqual(root.tableView.numberOfSections, 1);
    NSArray *pages = @[LWAppearanceViewController.class, LWLanguageViewController.class];
    XCTAssertEqual([root.tableView numberOfRowsInSection:0], (NSInteger)pages.count);
    for (NSUInteger index = 0; index < pages.count; index++) {
        NSIndexPath *path = [NSIndexPath indexPathForRow:index inSection:0];
        UITableViewCell *cell = [root tableView:root.tableView cellForRowAtIndexPath:path];
        UIListContentConfiguration *content = (UIListContentConfiguration *)cell.contentConfiguration;
        XCTAssertNotNil(content.image);
        if (pages[index] == LWLanguageViewController.class) XCTAssertEqualObjects(content.secondaryText, @"Deutsch");
        [root tableView:root.tableView didSelectRowAtIndexPath:path];
        XCTAssertTrue([sheet.topViewController isKindOfClass:pages[index]]);
        [sheet popViewControllerAnimated:NO];
    }
}

/// The existing account presenter owns the modal. Injected pages use the settings stack only on demand.
- (void)testAccountRefreshAndInjectedDestinations {
    __block NSString *username = nil;
    __block UIViewController *presenter = nil;
    __block NSUInteger audioRequests = 0;
    UIViewController *audio = UIViewController.new;
    UIViewController *about = UIViewController.new;
    UIViewController *credits = UIViewController.new;
    LWSettingsViewController *root = [[LWSettingsViewController alloc] initWithDefaults:self.preferences.defaults
        username:^{ return username; } presentAccount:^(UIViewController *source, dispatch_block_t refresh) {
            presenter = source;
            username = @"listener";
            refresh();
        } audio:^{ audioRequests++; return audio; } about:^{ return about; } acknowledgments:^{ return credits; }];
    UINavigationController *sheet = root.settingsSheet;
    XCTAssertEqual(root.tableView.numberOfSections, 3);
    XCTAssertEqual([root.tableView numberOfRowsInSection:0], 1);
    XCTAssertEqual([root.tableView numberOfRowsInSection:1], 3);
    XCTAssertEqual([root.tableView numberOfRowsInSection:2], 2);
    NSIndexPath *account = [NSIndexPath indexPathForRow:0 inSection:0];
    UITableViewCell *signedOut = [root tableView:root.tableView cellForRowAtIndexPath:account];
    UIListContentConfiguration *detail = (UIListContentConfiguration *)signedOut.contentConfiguration;
    XCTAssertTrue(detail.secondaryText.length > 0);
    [root tableView:root.tableView didSelectRowAtIndexPath:account];
    XCTAssertEqual(presenter, root);
    presenter = nil;
    XCTAssertEqual(sheet.topViewController, root);
    UITableViewCell *signedIn = [root tableView:root.tableView cellForRowAtIndexPath:account];
    XCTAssertEqualObjects(((UIListContentConfiguration *)signedIn.contentConfiguration).secondaryText, username);
    XCTAssertEqual(audioRequests, 0U);
    NSArray *paths = @[[NSIndexPath indexPathForRow:1 inSection:1], [NSIndexPath indexPathForRow:0 inSection:2],
                       [NSIndexPath indexPathForRow:1 inSection:2]];
    NSArray *destinations = @[audio, about, credits];
    for (NSUInteger index = 0; index < paths.count; index++) {
        [root tableView:root.tableView didSelectRowAtIndexPath:paths[index]];
        XCTAssertEqual(sheet.topViewController, destinations[index]);
        [sheet popViewControllerAnimated:NO];
    }
    XCTAssertEqual(audioRequests, 1U);
}

/// Each tab keeps its own gear. The sheet uses the catalog's preferences.
- (void)testSettingsActionIsOnAllThreeTabs {
    /// A dark sheet distinguishes this suite from the default automatic appearance.
    self.preferences.interfaceStyle = UIUserInterfaceStyleDark;
    LWChannelManager *catalog = [[LWChannelManager alloc] initSingleton];
    LWSettingsUsers *users = [[LWSettingsUsers alloc] initSingleton];
    LWSettingsCatalog *root = [[LWSettingsCatalog alloc] initWithCatalog:catalog userManager:users
        defaults:self.preferences.defaults refresh:^{ XCTFail(@"Opening settings must not refresh the catalog"); }];
    /// All, Favorites and Search keep independent navigation stacks.
    UITabBarController *tabs = root.catalogTabs;
    XCTAssertEqual(tabs.viewControllers.count, 3U);
    for (UINavigationController *stack in tabs.viewControllers) {
        /// The last action presents settings. Only the Podcasts tab sorts, at the trailing edge.
        LWCatalogViewController *page = (LWCatalogViewController *)stack.topViewController;
        [page loadViewIfNeeded];
        NSArray<UIBarButtonItem *> *buttons = page.navigationItem.rightBarButtonItems;
        BOOL sorts = stack == tabs.viewControllers.firstObject;
        XCTAssertEqual(buttons.count, sorts ? 2U : 1U);
        XCTAssertEqual(buttons.firstObject.menu != nil, sorts);
        XCTAssertEqual(buttons.lastObject.target, page);
        XCTAssertEqual(buttons.lastObject.action, @selector(showSettings));
        XCTAssertNotNil(buttons.lastObject.image);
        XCTAssertTrue(buttons.lastObject.accessibilityLabel.length > 0);
    }
    [root showSettings];
    XCTAssertTrue([root.sheet isKindOfClass:UINavigationController.class]);
    XCTAssertEqual(root.sheet.overrideUserInterfaceStyle, UIUserInterfaceStyleDark);
    XCTAssertTrue([((UINavigationController *)root.sheet).topViewController isKindOfClass:LWSettingsViewController.class]);
}

/// Every tab and its Settings row use one account. A new identity updates the open row.
- (void)testAccountEntryPointsShareSessionAndRefreshSettings {
    LWChannelManager *catalog = [[LWChannelManager alloc] initSingleton];
    LWSettingsUsers *users = [[LWSettingsUsers alloc] initSingleton];
    LWSettingsCatalog *root = [[LWSettingsCatalog alloc] initWithCatalog:catalog userManager:users
        defaults:self.preferences.defaults refresh:^{ XCTFail(@"Opening the account must not refresh the catalog"); }];
    LWPodcastFavorites *favorites = [[LWPodcastFavorites alloc] initWithUsers:users defaults:self.preferences.defaults];
    LWAccountSession *session = [[LWAccountSession alloc] initWithService:LWSettingsAccountService.new profile:nil favorites:NSSet.set];
    UITabBarController *tabs = [root catalogTabsWithPlayer:nil favorites:favorites account:session];
    XCTAssertEqual(tabs.viewControllers.count, 3U);
    NSIndexPath *row = [NSIndexPath indexPathForRow:0 inSection:0];
    for (UINavigationController *stack in tabs.viewControllers) {
        [session replaceProfile:nil favorites:NSSet.set];
        LWSettingsCatalog *page = (LWSettingsCatalog *)stack.topViewController;
        [page loadViewIfNeeded];
        /// UIKit places the last trailing item to the left of the gear.
        NSArray<UIBarButtonItem *> *buttons = page.navigationItem.rightBarButtonItems;
        XCTAssertEqual(buttons.count, stack == tabs.viewControllers.firstObject ? 3U : 2U);
        XCTAssertEqual(buttons.lastObject.target, page);
        XCTAssertEqual(buttons.lastObject.action, @selector(showAccount));
        XCTAssertNotNil(buttons.lastObject.image);
        XCTAssertTrue(buttons.lastObject.accessibilityLabel.length > 0);
        [page showAccount];
        XCTAssertEqual(page.accountPresenter, page);
        XCTAssertEqual([((UINavigationController *)page.sheet).topViewController valueForKey:@"session"], session);

        [page showSettings];
        LWSettingsViewController *settings = (LWSettingsViewController *)((UINavigationController *)page.sheet).topViewController;
        XCTAssertTrue([settings isKindOfClass:LWSettingsViewController.class]);
        [settings tableView:settings.tableView didSelectRowAtIndexPath:row];
        XCTAssertEqual(page.accountPresenter, settings);
        /// Observe the refresh callback separately from the row's current value.
        dispatch_block_t refresh = [page valueForKey:@"accountRefresh"];
        XCTAssertNotNil(refresh);
        __block NSUInteger refreshes = 0;
        [page setValue:^{ refreshes++; refresh(); } forKey:@"accountRefresh"];
        LWAccountProfile *profile = [[LWAccountProfile alloc] initWithIdentifier:@"id" username:@"listener" email:@"listener@example.com" avatarURL:nil];
        [session replaceProfile:profile favorites:NSSet.set];
        [session replaceProfile:profile favorites:NSSet.set];
        XCTAssertEqual(refreshes, 1U);
        UITableViewCell *cell = [settings tableView:settings.tableView cellForRowAtIndexPath:row];
        XCTAssertEqualObjects(((UIListContentConfiguration *)cell.contentConfiguration).secondaryText, profile.username);
    }
}

/// The toolbar follows the identity through a guest, a photo and an account without one.
- (void)testToolbarShowsAvatarOfSignedInListener {
    LWSettingsUsers *users = [[LWSettingsUsers alloc] initSingleton];
    LWSettingsCatalog *root = [[LWSettingsCatalog alloc] initWithCatalog:[[LWChannelManager alloc] initSingleton]
        userManager:users defaults:self.preferences.defaults refresh:^{}];
    LWPodcastFavorites *favorites = [[LWPodcastFavorites alloc] initWithUsers:users defaults:self.preferences.defaults];
    LWAccountSession *session = [[LWAccountSession alloc] initWithService:LWSettingsAccountService.new profile:nil favorites:NSSet.set];
    UITabBarController *tabs = [root catalogTabsWithPlayer:nil favorites:favorites account:session];
    XCTAssertEqual(tabs.viewControllers.count, 3U);
    [root loadViewIfNeeded];
    UIBarButtonItem *button = root.navigationItem.rightBarButtonItems.lastObject;
    UIImage *guest = [UIImage systemImageNamed:@"person.crop.circle.badge.questionmark"];
    XCTAssertEqualObjects(button.image, guest);

    /// A cached image keeps the toolbar off the network.
    NSURL *url = [NSURL URLWithString:@"https://avatar.invalid/toolbar"];
    UIImage *photo = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(16, 8)] imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [UIColor.blueColor setFill];
        [context fillRect:CGRectMake(0, 0, 16, 8)];
    }];
    [[LWArtworkLoader.shared valueForKey:@"images"] setObject:photo forKey:@[url, @(LWAccountAvatarPixels)]];
    [session replaceProfile:[[LWAccountProfile alloc] initWithIdentifier:@"id" username:@"listener" email:@"listener@example.com" avatarURL:url] favorites:NSSet.set];
    XCTAssertFalse(button.image.isSymbolImage);
    XCTAssertEqual(button.image.renderingMode, UIImageRenderingModeAlwaysOriginal);
    XCTAssertEqual(button.image.size.width, button.image.size.height);

    [session replaceProfile:[[LWAccountProfile alloc] initWithIdentifier:@"other" username:@"other" email:@"" avatarURL:nil] favorites:NSSet.set];
    XCTAssertEqualObjects(button.image, [UIImage systemImageNamed:@"person.circle"]);
    [session replaceProfile:nil favorites:NSSet.set];
    XCTAssertEqualObjects(button.image, guest);
}

/// The catalog's Audio row edits the domain that supplies the player's volume.
- (void)testCatalogSettingsOpenAudioWithPlayerPreferences {
    LWSettingsCatalog *root = [[LWSettingsCatalog alloc] initWithCatalog:[[LWChannelManager alloc] initSingleton]
        userManager:[[LWSettingsUsers alloc] initSingleton] defaults:self.preferences.defaults refresh:^{}];
    [root showSettings];
    UINavigationController *sheet = (UINavigationController *)root.sheet;
    LWSettingsViewController *settings = (LWSettingsViewController *)sheet.topViewController;
    /// Without an account section, Audio is the second row of the first group.
    [settings tableView:settings.tableView didSelectRowAtIndexPath:[NSIndexPath indexPathForRow:1 inSection:0]];
    XCTAssertTrue([sheet.topViewController isKindOfClass:LWAudioSettingsViewController.class]);
    LWAudioSettingsPreferences *audio = [sheet.topViewController valueForKey:@"preferences"];
    audio.volumeMode = LWPlayerVolumeLevelPersistenceBehaviourGlobal;
    XCTAssertEqual(self.preferences.defaults.volumeLevelPersistenceBehaviour, LWPlayerVolumeLevelPersistenceBehaviourGlobal);
    XCTAssertFalse(audio.canPreview);
}

/// Resolve the German catalog without changing the language of the test process.
- (void)testGermanSettingsCatalogInClassBundle {
    NSBundle *bundle = [NSBundle bundleForClass:LWSettingsPreferences.class];
    NSString *table = @"Settings";
    NSURL *resource = [bundle URLForResource:table withExtension:@"strings" subdirectory:nil localization:@"de"];
    XCTAssertNotNil(resource);
    if (!resource) return;
    NSBundle *german = [NSBundle bundleWithURL:resource.URLByDeletingLastPathComponent];
    XCTAssertEqualObjects([german localizedStringForKey:table value:nil table:table], @"Einstellungen");
    XCTAssertEqualObjects([german localizedStringForKey:@"Appearance" value:nil table:table], @"Darstellung");
    XCTAssertEqualObjects([german localizedStringForKey:@"Language" value:nil table:table], @"Sprache");
}

/// Resolve the stored override against the built languages, as the system does at the next launch.
- (void)testStoredLanguageLoadsItsOwnCatalogAfterRelaunch {
    NSBundle *bundle = [NSBundle bundleForClass:LWSettingsPreferences.class];
    NSDictionary<NSNumber *, NSArray<NSString *> *> *expected = @{@(LWSettingsLanguageGerman): @[@"de", @"Sprache"],
                                                                 @(LWSettingsLanguageEnglish): @[@"en", @"Language"]};
    for (NSNumber *choice in expected) {
        self.preferences.language = choice.integerValue;
        NSArray *override = [[self reopen].defaults persistentDomainForName:self.suite][LWLanguageOverride];
        XCTAssertNotNil(override);
        if (!override) continue;
        NSString *language = [NSBundle preferredLocalizationsFromArray:bundle.localizations forPreferences:override].firstObject;
        XCTAssertEqualObjects(language, expected[choice].firstObject);
        NSURL *resource = [bundle URLForResource:@"Settings" withExtension:@"strings" subdirectory:nil localization:language];
        XCTAssertNotNil(resource);
        if (!resource) continue;
        NSDictionary *strings = [NSDictionary dictionaryWithContentsOfURL:resource error:nil];
        XCTAssertEqualObjects(strings[@"Language"], expected[choice].lastObject);
    }
    /// System has no override, so the device order decides, including regional variants.
    self.preferences.language = LWSettingsLanguageSystem;
    XCTAssertNil([[self reopen].defaults persistentDomainForName:self.suite][LWLanguageOverride]);
    NSDictionary<NSString *, NSString *> *devices = @{@"de-AT": @"de", @"en-GB": @"en"};
    for (NSString *device in devices) {
        XCTAssertEqualObjects([NSBundle preferredLocalizationsFromArray:bundle.localizations forPreferences:@[device]].firstObject, devices[device]);
    }
}

/// Give the loaded bundle its launch language back for the other tests.
- (void)restoreLanguageAfterTest {
    NSBundle *bundle = [NSBundle bundleForClass:LWSettingsPreferences.class];
    NSString *language = bundle.preferredLocalizations.firstObject;
    [self addTeardownBlock:^{ [LWAppLanguage useLanguages:@[language] inBundle:bundle]; }];
}

/// Texts, plural forms and documents follow each choice within the same process.
- (void)testLoadedBundleSwitchesLanguageWithoutRelaunch {
    [self restoreLanguageAfterTest];
    NSBundle *bundle = [NSBundle bundleForClass:LWSettingsPreferences.class];
    NSDictionary<NSNumber *, NSArray<NSString *> *> *expected = @{
        @(LWSettingsLanguageGerman): @[@"Sprache", @"0 Zuhörende", @"1 Zuhörende"],
        @(LWSettingsLanguageEnglish): @[@"Language", @"0 listeners", @"1 listener"],
        @(LWSettingsLanguageSpanish): @[@"Idioma", @"0 oyentes", @"1 oyente"],
        @(LWSettingsLanguageFrench): @[@"Langue", @"0 auditeur", @"1 auditeur"],
        @(LWSettingsLanguageTurkish): @[@"Dil", @"0 dinleyici", @"1 dinleyici"]
    };
    NSMutableSet *stories = NSMutableSet.new;
    for (NSNumber *choice in expected) {
        XCTestExpectation *change = [self expectationForNotification:LWSettingsLanguageDidChangeNotification object:self.preferences.defaults handler:nil];
        self.preferences.language = choice.integerValue;
        [self waitForExpectations:@[change] timeout:0];
        [LWAppLanguage useLanguages:self.preferences.effectiveLanguages inBundle:bundle];
        XCTAssertEqualObjects([bundle localizedStringForKey:@"Language" value:nil table:@"Settings"], expected[choice][0]);
        NSString *format = [bundle localizedStringForKey:@"%ld listeners" value:nil table:nil];
        for (long count = 0; count < 2; count++) {
            NSString *text = [[NSString alloc] initWithFormat:format locale:LWAppLanguage.locale, count];
            XCTAssertEqualObjects(text, expected[choice][count + 1]);
        }
        NSURL *story = [bundle URLForResource:@"AboutStory" withExtension:@"md"];
        XCTAssertNotNil(story);
        if (story) [stories addObject:[NSString stringWithContentsOfURL:story encoding:NSUTF8StringEncoding error:nil]];
    }
    XCTAssertEqual(stories.count, expected.count);
    /// System follows the device list, which every process inherits from the global domain.
    self.preferences.language = LWSettingsLanguageSystem;
    XCTAssertTrue(self.preferences.effectiveLanguages.count > 0);
}

/// Open pages change their text but keep the tab, query and filter. The replaced pages are released.
- (void)testReloadKeepsTabQueryAndFilter {
    [self restoreLanguageAfterTest];
    NSBundle *bundle = [NSBundle bundleForClass:LWSettingsPreferences.class];
    __weak LWCatalogViewController *replaced = nil;
    UITabBarController *tabs = nil;
    @autoreleasepool {
        [LWAppLanguage useLanguages:@[@"en"] inBundle:bundle];
        LWCatalogViewController *root = [[LWCatalogViewController alloc] initWithCatalog:[[LWChannelManager alloc] initSingleton]
            userManager:[[LWSettingsUsers alloc] initSingleton] defaults:self.preferences.defaults
            refresh:^{ XCTFail(@"A language change must not refresh the catalog"); }];
        replaced = root;
        tabs = root.catalogTabs;
        for (UINavigationController *stack in tabs.viewControllers) [stack.topViewController loadViewIfNeeded];
        LWCatalogViewController *search = (LWCatalogViewController *)((UINavigationController *)tabs.viewControllers[2]).topViewController;
        ((UITextField *)[search valueForKey:@"searchField"]).text = @"radio";
        ((UISegmentedControl *)[root valueForKey:@"filter"]).selectedSegmentIndex = 0;
        tabs.selectedIndex = 2;
        XCTAssertEqualObjects(root.navigationItem.rightBarButtonItems.lastObject.accessibilityLabel, @"Settings");
        [LWAppLanguage useLanguages:@[@"es"] inBundle:bundle];
        [LWCatalogViewController reloadLanguageInTabs:tabs];
    }
    XCTAssertNil(replaced);
    XCTAssertEqual(tabs.selectedIndex, 2U);
    XCTAssertEqual(tabs.viewControllers.count, 3U);
    for (UINavigationController *stack in tabs.viewControllers) {
        XCTAssertEqualObjects(stack.topViewController.navigationItem.rightBarButtonItems.lastObject.accessibilityLabel, @"Ajustes");
    }
    UIViewController *first = ((UINavigationController *)tabs.viewControllers[0]).topViewController;
    UIViewController *search = ((UINavigationController *)tabs.viewControllers[2]).topViewController;
    XCTAssertEqual(tabs.delegate, (id)first);
    XCTAssertEqual(((UISegmentedControl *)[first valueForKey:@"filter"]).selectedSegmentIndex, 0);
    XCTAssertEqualObjects(((UITextField *)[search valueForKey:@"searchField"]).text, @"radio");
}

/// Compare the built tables because a missing translation would silently show English.
- (void)testTranslatedCatalogsCoverEveryGermanKey {
    NSBundle *bundle = [NSBundle bundleForClass:LWSettingsPreferences.class];
    /// Counts are compiled into a separate plural table.
    NSDictionary<NSString *, NSArray<NSString *> *> *tables = @{
        @"strings": @[@"Localizable", @"Playback", @"Settings", @"About", @"Account", @"AudioSettings", @"Links", @"AirPlay", @"InfoPlist"],
        @"stringsdict": @[@"Localizable"]
    };
    for (NSString *extension in tables) {
        for (NSString *table in tables[extension]) {
            NSURL *german = [bundle URLForResource:table withExtension:extension subdirectory:nil localization:@"de"];
            XCTAssertNotNil(german, @"%@.%@", table, extension);
            if (!german) continue;
            NSDictionary *expected = [NSDictionary dictionaryWithContentsOfURL:german error:nil];
            XCTAssertTrue(expected.count > 0, @"%@.%@", table, extension);
            for (NSString *language in @[@"es", @"fr", @"tr"]) {
                NSURL *resource = [bundle URLForResource:table withExtension:extension subdirectory:nil localization:language];
                XCTAssertNotNil(resource, @"%@ %@.%@", language, table, extension);
                if (!resource) continue;
                NSDictionary *translated = [NSDictionary dictionaryWithContentsOfURL:resource error:nil];
                XCTAssertEqualObjects([NSSet setWithArray:translated.allKeys], [NSSet setWithArray:expected.allKeys], @"%@ %@.%@", language, table, extension);
            }
        }
    }
}

@end
