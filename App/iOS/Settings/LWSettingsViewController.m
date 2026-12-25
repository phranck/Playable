#import "LWSettingsViewController.h"
#import "LWAppearanceViewController.h"
#import "LWLanguageViewController.h"
#import "LWSettingsUI.h"

/// The row keeps its action when an optional neighbor disappears.
@interface LWSettingsRow : NSObject
/// Localized primary label.
@property (nonatomic, copy) NSString *title;
/// Hierarchical SF Symbol for the leading image.
@property (nonatomic, copy) NSString *symbol;
/// Optional live detail evaluated when the cell is configured.
@property (nonatomic, copy) NSString *(^detail)(void);
/// Only the modal account row has no push destination.
@property (nonatomic, copy) LWSettingsDestination destination;
@end

@implementation LWSettingsRow

/**
 Describes one destination without creating its controller.
 @param title Localized row label.
 @param symbol System image name.
 @param destination Factory for the selected page, or nil for the account sheet.
 @return A row that can be placed in any section.
 */
+ (instancetype)row:(NSString *)title symbol:(NSString *)symbol destination:(LWSettingsDestination)destination {
    LWSettingsRow *row = self.new;
    row.title = title;
    row.symbol = symbol;
    row.destination = destination;
    return row;
}

@end

@interface LWSettingsViewController ()
/// Shared by the two built-in pages and the modal stack.
@property (nonatomic, strong) LWSettingsPreferences *preferences;
/// The owning account flow manages presentation and dismissal.
@property (nonatomic, copy) LWSettingsAccountPresenter presentAccount;
/// Every section contains at least one usable row.
@property (nonatomic, copy) NSArray<NSArray<LWSettingsRow *> *> *sections;
@end

@implementation LWSettingsViewController

- (instancetype)initWithDefaults:(NSUserDefaults *)defaults
                        username:(LWSettingsUsernameProvider)username
                  presentAccount:(LWSettingsAccountPresenter)presentAccount
                           audio:(LWSettingsDestination)audio
                           about:(LWSettingsDestination)about
                 acknowledgments:(LWSettingsDestination)acknowledgments {
    self = [super initWithStyle:UITableViewStyleInsetGrouped];
    if (!self) return nil;
    LWSettingsPreferences *preferences = [[LWSettingsPreferences alloc] initWithDefaults:defaults];
    _preferences = preferences;
    _presentAccount = [presentAccount copy];
    self.title = LWSettingsText(@"Settings", @"Settings sheet title");
    self.navigationItem.backButtonDisplayMode = UINavigationItemBackButtonDisplayModeMinimal;
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemClose
                                                                                           target:self action:@selector(closeSettings)];

    NSMutableArray *sections = NSMutableArray.new;
    if (presentAccount) {
        LWSettingsRow *account = [LWSettingsRow row:LWSettingsText(@"Account", @"Opens the account sheet")
                                             symbol:@"person.crop.circle" destination:nil];
        account.detail = ^NSString *{
            NSString *name = username ? username() : nil;
            return name.length ? name : LWSettingsText(@"Sign In", @"Account detail when signed out");
        };
        [sections addObject:@[account]];
    }

    NSMutableArray *options = NSMutableArray.new;
    [options addObject:[LWSettingsRow row:LWSettingsText(@"Appearance", @"Appearance page and settings row")
                                   symbol:@"paintpalette" destination:^UIViewController *{
        return [[LWAppearanceViewController alloc] initWithPreferences:preferences];
    }]];
    if (audio) [options addObject:[LWSettingsRow row:LWSettingsText(@"Audio", @"Audio settings") symbol:@"speaker.wave.2" destination:audio]];
    LWSettingsRow *language = [LWSettingsRow row:LWSettingsText(@"Language", @"Language page and settings row")
                                          symbol:@"globe" destination:^UIViewController *{
        return [[LWLanguageViewController alloc] initWithPreferences:preferences];
    }];
    language.detail = ^{ return [LWLanguageViewController selectedLanguageNameForPreferences:preferences]; };
    [options addObject:language];
    [sections addObject:options];

    NSMutableArray *information = NSMutableArray.new;
    if (about) [information addObject:[LWSettingsRow row:LWSettingsText(@"About Playable", @"App information") symbol:@"info.circle" destination:about]];
    if (acknowledgments) {
        [information addObject:[LWSettingsRow row:LWSettingsText(@"Acknowledgments", @"Credits and licenses")
                                           symbol:@"heart" destination:acknowledgments]];
    }
    if (information.count) [sections addObject:information];
    _sections = sections.copy;
    return self;
}

- (UINavigationController *)settingsSheet {
    UINavigationController *sheet = [[UINavigationController alloc] initWithRootViewController:self];
    sheet.modalPresentationStyle = UIModalPresentationPageSheet;
    sheet.sheetPresentationController.prefersGrabberVisible = YES;
    sheet.overrideUserInterfaceStyle = self.preferences.interfaceStyle;
    return sheet;
}

- (UIViewController *)languagePage {
    return [[LWLanguageViewController alloc] initWithPreferences:self.preferences];
}

/// The close button dismisses the entire settings stack.
- (void)closeSettings {
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self.tableView reloadData];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return self.sections.count;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return self.sections[section].count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    LWSettingsRow *row = self.sections[indexPath.section][indexPath.row];
    UITableViewCell *cell = LWSettingsCell(row.title, row.detail ? row.detail() : nil, row.symbol);
    cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    LWSettingsRow *row = self.sections[indexPath.section][indexPath.row];
    LWViewMotion motion = LWMotionForView(tableView);
    [tableView deselectRowAtIndexPath:indexPath animated:motion != LWViewMotionNone];
    if (row.destination) {
        if (motion == LWViewMotionFade) LWCrossfade(self.navigationController.view);
        [self.navigationController pushViewController:row.destination() animated:motion == LWViewMotionMove];
        return;
    }
    __weak typeof(self) weakSelf = self;
    self.presentAccount(self, ^{
        UITableView *list = weakSelf.tableView;
        if (!list) return;
        LWCrossfade(list);
        [list reloadRowsAtIndexPaths:@[indexPath] withRowAnimation:UITableViewRowAnimationNone];
    });
}

@end
