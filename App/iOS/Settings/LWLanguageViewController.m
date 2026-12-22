#import "LWLanguageViewController.h"
#import "LWSettingsUI.h"

/// Each language keeps its own name regardless of the current app language.
static NSArray<NSString *> *LWLanguageNames(void) {
    return @[LWSettingsText(@"System", @"Follow the system language or use the system player color"),
             LWSettingsText(@"Deutsch", @"German in its own language"),
             LWSettingsText(@"English", @"English in its own language"),
             LWSettingsText(@"Español", @"Spanish in its own language"),
             LWSettingsText(@"Français", @"French in its own language"),
             LWSettingsText(@"Türkçe", @"Turkish in its own language")];
}

@interface LWLanguageViewController ()
/// A selection changes the requested language immediately and the app language on relaunch.
@property (nonatomic, strong) LWSettingsPreferences *preferences;
@end

@implementation LWLanguageViewController

- (instancetype)initWithPreferences:(LWSettingsPreferences *)preferences {
    self = [super initWithStyle:UITableViewStyleInsetGrouped];
    if (self) {
        _preferences = preferences;
        self.title = LWSettingsText(@"Language", @"Language page and settings row");
    }
    return self;
}

+ (NSString *)selectedLanguageNameForPreferences:(LWSettingsPreferences *)preferences {
    return LWLanguageNames()[preferences.language];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return LWLanguageNames().count;
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    return LWSettingsText(@"The change takes effect the next time you open the app.", @"Language changes require a relaunch");
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = LWSettingsCell(LWLanguageNames()[indexPath.row], nil, nil);
    if (indexPath.row == self.preferences.language) {
        cell.accessoryType = UITableViewCellAccessoryCheckmark;
        cell.accessibilityTraits |= UIAccessibilityTraitSelected;
    }
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:LWMotionForView(tableView) != LWViewMotionNone];
    LWSettingsLanguage previous = self.preferences.language;
    if (previous == indexPath.row) return;
    self.preferences.language = (LWSettingsLanguage)indexPath.row;
    NSIndexPath *oldPath = [NSIndexPath indexPathForRow:previous inSection:indexPath.section];
    LWCrossfade(tableView);
    [tableView reloadRowsAtIndexPaths:@[oldPath, indexPath] withRowAnimation:UITableViewRowAnimationNone];
}

@end
