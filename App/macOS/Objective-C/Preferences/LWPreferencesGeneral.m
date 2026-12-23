//
//  Created by Frank Gregor on 04/03/2017.
//  Copyright © 2017 LAYERED. All rights reserved.
//

@import ServiceManagement;

#import "LWPreferencesGeneral.h"
#import "NSImage+Playable.h"
#import "NSUserDefaults+Playable.h"

// What the language list says for following the system, which is not a language and therefore not in
// the bundle.
static NSString *const kSystemLanguageItem = @"";


@interface LWPreferencesGeneral ()
@property (nonatomic, strong) NSButton *launchAtLoginCheckbox;
@property (nonatomic, strong) NSPopUpButton *presencePopup;
@property (nonatomic, strong) NSPopUpButton *languagePopup;

/// One code per item in that list, in the same order, with the empty string standing for the system.
@property (nonatomic, strong) NSArray<NSString *> *languageCodes;
@end

@implementation LWPreferencesGeneral

- (instancetype)init {
    self = [super init];
    if (!self) return nil;

    self.preferencesId = LWPreferencesIdGeneral;

    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];

    [self setupUI];
}

- (void)viewWillAppear {
    [super viewWillAppear];

    // Somebody can take Playable out of the login items in System Settings whilst this pane is shut, and
    // the system is what holds that answer, so it is asked again every time the pane is looked at.
    [self updateUI];
}

- (void)setupUI {
    [self addLaunchAtLoginRow];
    [self addPresenceRow];
    [self addLanguageRow];

    [self updateUI];
}

// MARK: - Setup

- (void)addLaunchAtLoginRow {
    let launchAtLoginCheckbox = [NSButton checkboxWithTitle:NSLocalizedString(@"Launch at Login", @"General Checkbox")
                                                     target:self
                                                     action:@selector(toggleLaunchAtLogin:)];
    launchAtLoginCheckbox.translatesAutoresizingMaskIntoConstraints = NO;
    self.launchAtLoginCheckbox = launchAtLoginCheckbox;

    [self.settingsGrid addRowWithViews:@[
        [LWPreferencesBase settingsLabelWithString:NSLocalizedString(@"Start-up", @"General Checkbox Label")],
        launchAtLoginCheckbox
    ]];
}

- (void)addPresenceRow {
    let presencePopup = NSPopUpButton.new;
    presencePopup.translatesAutoresizingMaskIntoConstraints = NO;
    [presencePopup addItemsWithTitles:@[
        NSLocalizedString(@"Dock", @"Application Presence Item"),
        NSLocalizedString(@"Menu Bar", @"Application Presence Item"),
        NSLocalizedString(@"Dock and Menu Bar", @"Application Presence Item")
    ]];
    presencePopup.target = self;
    presencePopup.action = @selector(choosePresence:);
    self.presencePopup = presencePopup;

    [self.settingsGrid addRowWithViews:@[
        [LWPreferencesBase settingsLabelWithString:NSLocalizedString(@"Show Playable in", @"Application Presence Label")],
        presencePopup
    ]];

    [self addDescription:NSLocalizedString(@"Playable keeps running either way. Without the Dock icon the window is opened from the menu bar.", @"Prefs: Application Presence Description")];
}

/**
 What Playable is translated into, plus following the system.

 The list is asked of the bundle rather than written down, so a language added later stands here without
 anything being changed. Each is named in its own tongue, which is how somebody looking for their own
 language finds it.
 */
- (void)addLanguageRow {
    let codes = [NSMutableArray arrayWithObject:kSystemLanguageItem];
    let titles = [NSMutableArray arrayWithObject:NSLocalizedString(@"System", @"Language choice, follows macOS")];

    for (NSString *theCode in [NSBundle.mainBundle.localizations sortedArrayUsingSelector:@selector(compare:)]) {
        // Base is the development region under the name Xcode gives it, and it is not a language.
        if ([theCode isEqualToString:@"Base"]) {
            continue;
        }

        let locale = [NSLocale localeWithLocaleIdentifier:theCode];
        [codes addObject:theCode];
        [titles addObject:([locale localizedStringForLanguageCode:theCode] ?: theCode)];
    }

    self.languageCodes = [NSArray arrayWithArray:codes];

    let languagePopup = NSPopUpButton.new;
    languagePopup.translatesAutoresizingMaskIntoConstraints = NO;
    [languagePopup addItemsWithTitles:titles];
    languagePopup.target = self;
    languagePopup.action = @selector(chooseLanguage:);
    self.languagePopup = languagePopup;

    [self.settingsGrid addRowWithViews:@[
        [LWPreferencesBase settingsLabelWithString:NSLocalizedString(@"Language", @"Language Selector Label")],
        languagePopup
    ]];

    [self addDescription:NSLocalizedString(@"Playable speaks the new language the next time it is started.", @"Prefs: Language Description")];
}

// A sentence under the setting it explains, in the column the setting stands in. The empty cell keeps
// it out of the label column, which is where the name of the next setting goes.
- (void)addDescription:(NSString *)description {
    [self.settingsGrid addRowWithViews:@[
        NSGridCell.emptyContentView,
        [LWPreferencesBase settingsDescriptionWithString:description]
    ]];
}

// MARK: - Actions

// The system holds whether Playable is a login item, so the checkbox is put back to what the system says
// rather than to what was clicked. A refusal then shows as the box springing back, which is the truth.
- (void)toggleLaunchAtLogin:(NSButton *)sender {
    NSError *error = nil;
    let service = SMAppService.mainAppService;
    let succeeded = (sender.state == NSControlStateValueOn
                     ? [service registerAndReturnError:&error]
                     : [service unregisterAndReturnError:&error]);

    if (!succeeded) {
        LWLogError(@"could not change the login item: %@", error.localizedDescription);
    }

    [self updateUI];
}

- (void)choosePresence:(NSPopUpButton *)sender {
    NSUserDefaults.standardUserDefaults.applicationPresence = (LWApplicationPresence)sender.indexOfSelectedItem;
}

- (void)chooseLanguage:(NSPopUpButton *)sender {
    NSUserDefaults.standardUserDefaults.preferredLanguage = self.languageCodes[sender.indexOfSelectedItem];
}

// MARK: - Helper

- (void)updateUI {
    let defaults = NSUserDefaults.standardUserDefaults;

    self.launchAtLoginCheckbox.state = (SMAppService.mainAppService.status == SMAppServiceStatusEnabled
                                        ? NSControlStateValueOn
                                        : NSControlStateValueOff);

    [self.presencePopup selectItemAtIndex:defaults.applicationPresence];

    // Anything the list does not carry reads as following the system, which is what an installation
    // whose language has since been taken out of the app is doing.
    let chosen = (defaults.preferredLanguage ?: kSystemLanguageItem);
    let index = [self.languageCodes indexOfObject:chosen];
    [self.languagePopup selectItemAtIndex:(index == NSNotFound ? 0 : index)];
}

// MARK: - LWPreferencesWindowControllerProtocol

- (NSString *)preferenceIdentifier  { return self.preferencesIdentifier; }
- (NSString *)preferenceTitle       { return NSLocalizedString(@"General", @"Preferences ViewController Title"); }

- (NSImage *)preferenceIcon {
    return [NSImage hierarchicalSymbolNamed:@"gearshape"
                                  pointSize:kLWToolbarSymbolPointSize
                                description:NSLocalizedString(@"General settings", @"Preferences toolbar symbol")];
}

@end
