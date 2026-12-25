//
//  LWShelfSettings.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWShelfSettings.h"
#import "LWAboutPage.h"
#import "LWAccountPage.h"
#import "LWChoiceControl.h"
#import "LWPillButton.h"
#import "LWSettingsText.h"
#import "LWSwitchControl.h"
#import "Macros.h"
#import "NSColor+Shelf.h"
#import "NSUserDefaults+Playable.h"

/// A row with a few words to choose from.
static LWSettingsRow *Choice(NSString *title, NSString *note, NSArray<NSString *> *options, NSInteger chosen, void (^choose)(NSInteger)) {
    let control = [[LWChoiceControl alloc] initWithName:title options:options];
    control.chosenIndex = chosen;
    control.choose = choose;
    return [[LWSettingsRow alloc] initWithTitle:title note:note control:control];
}

/// A row with a switch.
static LWSettingsRow *Switch(NSString *title, NSString *note, BOOL isOn, void (^turn)(BOOL)) {
    let control = [[LWSwitchControl alloc] initWithName:title];
    control.on = isOn;
    control.turn = turn;
    return [[LWSettingsRow alloc] initWithTitle:title note:note accessory:control control:nil];
}

@implementation LWShelfSettings {
    NSUserDefaults *_defaults;
    LWSettingsSystem *_system;
    LWUserManager *_users;
    NSUInteger _openIndex;
}

- (instancetype)initWithDefaults:(NSUserDefaults *)defaults system:(LWSettingsSystem *)system users:(LWUserManager *)users {
    if (!(self = [super init])) return nil;

    _defaults = defaults;
    _system = system;
    _users = users;
    return self;
}

- (LWSettingsView *)makeView {
    let users = _users;
    let darkInk = [NSColor colorWithShelfLight:0x15181c dark:0xeef1f2], lightInk = [NSColor colorWithShelfLight:0xffffff dark:0xeef1f2];
    let about = [[LWSettingsSection alloc] initWithName:LWSettingsText(@"About Playable") color:[NSColor colorWithShelfValue:0x15181c]
                                                    ink:NSColor.whiteColor makePage:^{ return LWAboutPage.new; }];
    about.alwaysDark = YES;
    // The blocks keep these settings alive for as long as the sheet is open.
    let view = [[LWSettingsView alloc] initWithSections:@[
        [[LWSettingsSection alloc] initWithName:LWSettingsText(@"Appearance") color:[NSColor colorWithShelfLight:0xcfd6da dark:0x42464a]
                                            ink:darkInk makePage:^{ return [self appearancePage]; }],
        [[LWSettingsSection alloc] initWithName:LWSettingsText(@"Listening") color:[NSColor colorWithShelfLight:0xb7c2c8 dark:0x3d4246]
                                            ink:darkInk makePage:^{ return [self listeningPage]; }],
        [[LWSettingsSection alloc] initWithName:LWSettingsText(@"Announcements") color:[NSColor colorWithShelfLight:0x9dabb4 dark:0x373c41]
                                            ink:darkInk makePage:^{ return [self announcementsPage]; }],
        [[LWSettingsSection alloc] initWithName:LWSettingsText(@"General") color:[NSColor colorWithShelfLight:0x5f727e dark:0x282f34]
                                            ink:lightInk makePage:^{ return [self generalPage]; }],
        [[LWSettingsSection alloc] initWithName:LWSettingsText(@"Account") color:[NSColor colorWithShelfLight:0x40525e dark:0x20272c]
                                            ink:lightInk makePage:^{ return [[LWAccountPage alloc] initWithUsers:users]; }],
        about
    ] openIndex:_openIndex];
    view.didOpen = ^(NSUInteger index) { self->_openIndex = index; };
    return view;
}

// MARK: - Sections

- (LWSettingsPage *)appearancePage {
    let defaults = _defaults;
    let system = _system;
    let page = [[LWSettingsPage alloc] initWithTitle:LWSettingsText(@"Appearance")];
    NSArray<NSNumber *> *looks = @[@(LWApplicationAppearanceAuto), @(LWApplicationAppearanceLight), @(LWApplicationAppearanceDark)];
    NSArray<NSNumber *> *tints = @[@(LWPlayerTintModeDynamic), @(LWPlayerTintModeSystem), @(LWPlayerTintModeNone)];
    page.rows = @[
        Choice(LWSettingsText(@"Brightness"), nil, @[LWSettingsText(@"Like the Mac"), LWSettingsText(@"Light"), LWSettingsText(@"Dark")],
               [looks indexOfObject:@(system.appearance)], ^(NSInteger index) { system.appearance = looks[index].integerValue; }),
        Choice(LWSettingsText(@"Color of the player"), nil,
               @[LWSettingsText(@"From the cover"), LWSettingsText(@"From the Mac"), LWSettingsText(@"Neutral")],
               [tints indexOfObject:@(defaults.playerTintMode)], ^(NSInteger index) { defaults.playerTintMode = tints[index].integerValue; }),
        Switch(LWSettingsText(@"Color the text and buttons of the player"), LWSettingsText(@"Otherwise they are black or white."),
               defaults.tintsPlayerDecorations, ^(BOOL isOn) { defaults.tintsPlayerDecorations = isOn; }),
        Choice(LWSettingsText(@"Colors in the background"), LWSettingsText(@"When you work in another app."),
               @[LWSettingsText(@"Stay colorful"), LWSettingsText(@"Turn gray")], defaults.desaturatesWhenWindowIsInactive,
               ^(NSInteger index) { defaults.desaturatesWhenWindowIsInactive = index == 1; }),
        Switch(LWSettingsText(@"Show sound bars"), LWSettingsText(@"They move with what you hear."),
               defaults.showsSpectrumAnalyzer, ^(BOOL isOn) { defaults.showsSpectrumAnalyzer = isOn; })
    ];
    return page;
}

- (LWSettingsPage *)listeningPage {
    let defaults = _defaults;
    let system = _system;
    let page = [[LWSettingsPage alloc] initWithTitle:LWSettingsText(@"Listening")];
    page.rows = @[
        Choice(LWSettingsText(@"Remember the volume"), nil, @[LWSettingsText(@"The same for all"), LWSettingsText(@"For each podcast")],
               defaults.volumeLevelPersistenceBehaviour == LWPlayerVolumeLevelPersistenceBehaviourPerChannel,
               ^(NSInteger index) {
                   defaults.volumeLevelPersistenceBehaviour = index ? LWPlayerVolumeLevelPersistenceBehaviourPerChannel
                                                                    : LWPlayerVolumeLevelPersistenceBehaviourGlobal;
               }),
        Switch(LWSettingsText(@"Remember the volume of the AirPlay speakers"), nil, defaults.remembersAirPlaySpeakerVolume, ^(BOOL isOn) {
            defaults.remembersAirPlaySpeakerVolume = isOn;
            [system applyRemembersSpeakerVolume:isOn];
        })
    ];
    return page;
}

- (LWSettingsPage *)announcementsPage {
    let page = [[LWSettingsPage alloc] initWithTitle:LWSettingsText(@"Announcements")];
    @weakify(page);
    dispatch_block_t refresh = ^{
        [self->_system askWhetherNotificationsAreBlocked:^(BOOL isBlocked) {
            @strongify(page);
            page.rows = [self announcementRowsBlocked:isBlocked];
        }];
    };
    page.rows = [self announcementRowsBlocked:NO];
    page.refresh = refresh;
    refresh();
    return page;
}

- (NSArray<LWSettingsRow *> *)announcementRowsBlocked:(BOOL)isBlocked {
    let defaults = _defaults;
    let system = _system;
    let sounds = LWNotificationSound.availableSounds;
    let loud = LWSettingsText(@"With sound"), quiet = LWSettingsText(@"Without sound");

    let sound = [[LWChoiceControl alloc] initWithName:LWSettingsText(@"Sound") options:[sounds valueForKey:@"name"]];
    sound.chosenIndex = [sounds indexOfObject:[system soundForScope:LWLiveAnnouncementScopeFollowed]];
    sound.choose = ^(NSInteger index) {
        // The page has one sound for everything, the user defaults keep one for each kind of podcast.
        [system setSound:sounds[index] forScope:LWLiveAnnouncementScopeFollowed];
        [system setSound:sounds[index] forScope:LWLiveAnnouncementScopeOther];
        [system playSound:sounds[index]];
    };
    @weakify(sound);
    dispatch_block_t update = ^{
        @strongify(sound);
        sound.enabled = defaults.followedLiveAnnouncement == LWLiveAnnouncementWithSound || defaults.otherLiveAnnouncement == LWLiveAnnouncementWithSound;
    };
    update();

    NSArray<NSNumber *> *others = @[@(LWLiveAnnouncementWithSound), @(LWLiveAnnouncementSilent), @(LWLiveAnnouncementNone)];
    let rows = [NSMutableArray<LWSettingsRow *> arrayWithObjects:
        // macOS shows these before Playable is asked, so they cannot be switched off here.
        Choice(LWSettingsText(@"Your podcasts go live"), nil, @[loud, quiet], defaults.followedLiveAnnouncement != LWLiveAnnouncementWithSound,
               ^(NSInteger index) {
                   defaults.followedLiveAnnouncement = index ? LWLiveAnnouncementSilent : LWLiveAnnouncementWithSound;
                   update();
               }),
        [[LWSettingsRow alloc] initWithTitle:LWSettingsText(@"Sound") note:LWSettingsText(@"A click plays it.") control:sound],
        Choice(LWSettingsText(@"All others go live"), LWSettingsText(@"Also what you have not subscribed to."),
               @[loud, quiet, LWSettingsText(@"Not at all")], [others indexOfObject:@(defaults.otherLiveAnnouncement)],
               ^(NSInteger index) {
                   defaults.otherLiveAnnouncement = others[index].integerValue;
                   update();
               }),
        nil];
    if (isBlocked) {
        let open = [[LWPillButton alloc] initWithTitle:LWSettingsText(@"Open") height:LWPillHeight];
        open.action = ^{ [system openNotificationSettings]; };
        [rows insertObject:[[LWSettingsRow alloc] initWithTitle:LWSettingsText(@"macOS blocks the notifications.") note:nil accessory:open control:nil] atIndex:0];
    }
    return rows;
}

- (LWSettingsPage *)generalPage {
    let page = [[LWSettingsPage alloc] initWithTitle:LWSettingsText(@"General")];
    @weakify(page);
    page.refresh = ^{
        @strongify(page);
        page.rows = [self generalRows];
    };
    page.rows = [self generalRows];
    return page;
}

- (NSArray<LWSettingsRow *> *)generalRows {
    let defaults = _defaults;
    let system = _system;
    let languages = system.languages;
    let names = [NSMutableArray<NSString *> arrayWithObject:LWSettingsText(@"Like the Mac")];
    for (NSString *code in languages) {
        // Each in its own tongue, so everybody finds theirs.
        let locale = [NSLocale localeWithLocaleIdentifier:code];
        [names addObject:[[locale localizedStringForLanguageCode:code] capitalizedStringWithLocale:locale] ?: code];
    }
    let language = defaults.preferredLanguage ? [languages indexOfObject:defaults.preferredLanguage] : NSNotFound;

    let login = [[LWSwitchControl alloc] initWithName:LWSettingsText(@"Start at login")];
    login.on = system.startsAtLogin;
    @weakify(login);
    login.turn = ^(BOOL isOn) {
        @strongify(login);
        system.startsAtLogin = isOn;
        login.on = system.startsAtLogin;
    };
    return @[
        Choice(LWSettingsText(@"Language"), LWSettingsText(@"Changes the next time Playable starts."), names, language == NSNotFound ? 0 : language + 1,
               ^(NSInteger index) { defaults.preferredLanguage = index ? languages[index - 1] : nil; }),
        [[LWSettingsRow alloc] initWithTitle:LWSettingsText(@"Start at login") note:LWSettingsText(@"Playable is there as soon as your Mac runs.")
                                   accessory:login control:nil],
        Choice(LWSettingsText(@"Show Playable"), nil, @[LWSettingsText(@"In the Dock"), LWSettingsText(@"In the menu bar"), LWSettingsText(@"Both")],
               defaults.applicationPresence, ^(NSInteger index) { defaults.applicationPresence = index; })
    ];
}

@end
