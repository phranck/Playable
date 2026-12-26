//
//  LWShelfSettings.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWShelfSettings.h"
#import "LWAboutPage.h"
#import "LWAccountPage.h"
#import "LWChoiceControl.h"
#import "LWPillButton.h"
#import "LWSettingsPreview.h"
#import "LWSettingsText.h"
#import "LWShelfMotion.h"
#import "LWSwitchControl.h"
#import "Macros.h"
#import "NSColor+Shelf.h"
#import "NSUserDefaults+Playable.h"

/// The picture of each value, in the same order.
static NSArray<NSImage *> *Each(NSArray<NSNumber *> *values, NSImage *(^picture)(NSNumber *value)) {
    let pictures = [NSMutableArray<NSImage *> new];
    for (NSNumber *value in values) [pictures addObject:picture(value)];
    return pictures;
}

/// A row with a few words to choose from, each below its picture. `chosen` reads which one is in use.
static LWSettingsRow *PictureChoice(NSString *title, NSString *note, NSArray<NSString *> *options, NSArray<NSImage *> *_Nullable pictures,
                                    NSInteger (^chosen)(void), void (^choose)(NSInteger)) {
    let control = [[LWChoiceControl alloc] initWithName:title options:options];
    if (pictures) control.pictures = pictures;
    let row = [[LWSettingsRow alloc] initWithTitle:title note:note control:control];
    row.update = ^{ control.chosenIndex = chosen(); };
    row.update();
    control.choose = choose;
    return row;
}

/// A row with a few words to choose from. `chosen` reads which one is in use.
static LWSettingsRow *Choice(NSString *title, NSString *note, NSArray<NSString *> *options, NSInteger (^chosen)(void), void (^choose)(NSInteger)) {
    return PictureChoice(title, note, options, nil, chosen, choose);
}

/// A row with a switch. `isOn` reads whether it is on, also after a change, because macOS may refuse one.
static LWSettingsRow *Switch(NSString *title, NSString *note, BOOL (^isOn)(void), void (^turn)(BOOL)) {
    let control = [[LWSwitchControl alloc] initWithName:title];
    let row = [[LWSettingsRow alloc] initWithTitle:title note:note accessory:control control:nil];
    row.update = ^{ control.on = isOn(); };
    row.update();
    @weakify(control);
    control.turn = ^(BOOL wantsOn) {
        @strongify(control);
        turn(wantsOn);
        control.on = isOn();
    };
    return row;
}

/// The places of the account and of what there is to know about Playable among the sections.
static const NSUInteger kAccountIndex = 4, kAboutIndex = 5;

@implementation LWShelfSettings {
    NSUserDefaults *_defaults;
    LWSettingsSystem *_system;
    LWUserManager *_users;
    NSUInteger _openIndex;
    BOOL _asksForFile;
    __weak LWSettingsView *_view;
    __weak LWSettingsRow *_orderRow;
}

- (instancetype)initWithDefaults:(NSUserDefaults *)defaults system:(LWSettingsSystem *)system users:(LWUserManager *)users {
    if (!(self = [super init])) return nil;

    _defaults = defaults;
    _system = system;
    _users = users;
    return self;
}

- (void)setSorting:(LWShelfSorting *)sorting {
    let center = NSNotificationCenter.defaultCenter;
    [center removeObserver:self name:LWShelfSortingDidChangeNotification object:nil];
    if (sorting) [center addObserver:self selector:@selector(orderDidChange) name:LWShelfSortingDidChangeNotification object:sorting];
    _sorting = sorting;
}

/// A book that was carried chooses the own order.
- (void)orderDidChange { if (_orderRow.update) _orderRow.update(); }

- (void)chooseAccount { _openIndex = kAccountIndex; }

- (void)chooseImport {
    [self chooseAccount];
    _asksForFile = YES;
}

- (LWSettingsPage *)accountPage {
    let row = _transfer ? [[LWTransferRow alloc] initWithTransfer:_transfer system:_system] : nil;
    if (_asksForFile) {
        // The sheet has to be in the window before it can ask for anything.
        dispatch_async(dispatch_get_main_queue(), ^{ if (row.window) [row chooseFile]; });
    }
    _asksForFile = NO;
    return [[LWAccountPage alloc] initWithUsers:_users transfer:row];
}

- (void)chooseAbout {
    _openIndex = kAboutIndex;
    if (_view.window) [_view openSectionAtIndex:kAboutIndex];
}

- (LWSettingsView *)makeView {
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
                                            ink:lightInk makePage:^{ return [self accountPage]; }],
        about
    ] openIndex:_openIndex];
    view.didOpen = ^(NSUInteger index) { self->_openIndex = index; };
    _view = view;
    return view;
}

// MARK: - Sections

- (LWSettingsPage *)appearancePage {
    let defaults = _defaults;
    let system = _system;
    let page = [[LWSettingsPage alloc] initWithTitle:LWSettingsText(@"Appearance")];
    NSArray<NSNumber *> *looks = @[@(LWApplicationAppearanceAuto), @(LWApplicationAppearanceLight), @(LWApplicationAppearanceDark)];
    let rows = [@[
        PictureChoice(LWSettingsText(@"Brightness"), LWSettingsText(@"“Like the Mac” follows the setting of macOS."),
                      @[LWSettingsText(@"Like the Mac"), LWSettingsText(@"Light"), LWSettingsText(@"Dark")],
                      Each(looks, ^(NSNumber *look) { return [LWSettingsPreview pictureOfLook:look.integerValue]; }),
                      ^{ return (NSInteger)[looks indexOfObject:@(system.appearance)]; }, ^(NSInteger index) { system.appearance = looks[index].integerValue; }),
        Switch(LWSettingsText(@"Tint player"), LWSettingsText(@"The player in the menu bar takes on the color of the cover."),
               ^{ return defaults.tintsMenuBarPlayer; }, ^(BOOL isOn) { defaults.tintsMenuBarPlayer = isOn; }),
        PictureChoice(LWSettingsText(@"Colors in the background"),
                      LWSettingsText(@"While another window is in front, the shelf keeps its colors or gives them up. Then whatever you are working on is the only thing with color on the screen."),
                      @[LWSettingsText(@"Stay colorful"), LWSettingsText(@"Turn gray")],
                      Each(@[@NO, @YES], ^(NSNumber *isGray) { return [LWSettingsPreview pictureOfBackgroundInGray:isGray.boolValue]; }),
                      ^NSInteger { return defaults.desaturatesWhenWindowIsInactive; },
                      ^(NSInteger index) { defaults.desaturatesWhenWindowIsInactive = index == 1; }),
        Switch(LWSettingsText(@"Show sound bars"),
               LWSettingsText(@"They move with what you hear, in the player, in the menu bar and in the panel it opens. When they are off, nothing is measured."),
               ^{ return defaults.showsSpectrumAnalyzer; }, ^(BOOL isOn) { defaults.showsSpectrumAnalyzer = isOn; })
    ] mutableCopy];
    if (self.sorting) [rows insertObject:[self orderRow] atIndex:1];
    page.rows = rows;
    return page;
}

/// What the books are sorted by.
- (LWSettingsRow *)orderRow {
    let sorting = self.sorting;
    NSArray<NSNumber *> *kinds = @[@(LWShelfOrderKindAlphabet), @(LWShelfOrderKindColor), @(LWShelfOrderKindOwn)];
    let row = PictureChoice(LWSettingsText(@"Order of the books"),
                            LWSettingsText(@"Hold a book until it lifts, then carry it to its place. From then on your own order counts."),
                            @[LWSettingsText(@"Alphabet"), LWSettingsText(@"Color"), LWSettingsText(@"Your own")],
                            Each(kinds, ^(NSNumber *kind) { return [LWSettingsPreview pictureOfOrder:kind.integerValue]; }),
                            ^{ return (NSInteger)[kinds indexOfObject:@(sorting.kind)]; }, ^(NSInteger index) { sorting.kind = kinds[index].integerValue; });
    _orderRow = row;
    return row;
}

- (LWSettingsPage *)listeningPage {
    let defaults = _defaults;
    let system = _system;
    let page = [[LWSettingsPage alloc] initWithTitle:LWSettingsText(@"Listening")];
    @weakify(page);
    page.rows = @[
        [self volumeRowWithArrange:^{
            @strongify(page);
            [page arrange];
        }],
        Switch(LWSettingsText(@"Remember the volume of the AirPlay speakers"),
               LWSettingsText(@"Connecting brings back your last volume, even if somebody changed it on the speaker meanwhile."),
               ^{ return defaults.remembersAirPlaySpeakerVolume; }, ^(BOOL isOn) {
                   defaults.remembersAirPlaySpeakerVolume = isOn;
                   [system applyRemembersSpeakerVolume:isOn];
               })
    ];
    return page;
}

/**
 Whether every podcast has a volume of its own.

 @param arrange Called after the explanation has changed.
 @return The row. It explains only the choice that is in use.
 */
- (LWSettingsRow *)volumeRowWithArrange:(dispatch_block_t)arrange {
    let defaults = _defaults;
    BOOL (^isForEach)(void) = ^BOOL { return defaults.volumeLevelPersistenceBehaviour == LWPlayerVolumeLevelPersistenceBehaviourPerChannel; };
    let control = [[LWChoiceControl alloc] initWithName:LWSettingsText(@"Remember the volume")
                                                options:@[LWSettingsText(@"The same for all"), LWSettingsText(@"For each podcast")]];
    let row = [[LWSettingsRow alloc] initWithTitle:LWSettingsText(@"Remember the volume") note:@"" control:control];
    @weakify(row);
    row.update = ^{
        @strongify(row);
        control.chosenIndex = isForEach();
        let note = isForEach() ? LWSettingsText(@"Playable remembers the volume only for the podcast you are listening to. When you switch to another one, it changes to the volume of that one.")
                               : LWSettingsText(@"The volume of the podcast you are listening to also counts for all others.");
        if ([note isEqualToString:row.note]) return;
        if (row.superview.layer) LWShelfDissolve(row.superview.layer, LWShelfFadeTime);
        row.note = note;
        arrange();
    };
    row.update();
    control.choose = ^(NSInteger index) {
        @strongify(row);
        defaults.volumeLevelPersistenceBehaviour = index ? LWPlayerVolumeLevelPersistenceBehaviourPerChannel : LWPlayerVolumeLevelPersistenceBehaviourGlobal;
        row.update();
    };
    return row;
}

- (LWSettingsPage *)announcementsPage {
    let defaults = _defaults;
    let system = _system;
    let page = [[LWSettingsPage alloc] initWithTitle:LWSettingsText(@"Announcements")];
    let loud = LWSettingsText(@"With sound"), quiet = LWSettingsText(@"Without sound");
    @weakify(page);
    let sound = [self soundRowWithArrange:^{
        @strongify(page);
        [page arrange];
    }];
    NSArray<NSNumber *> *others = @[@(LWLiveAnnouncementWithSound), @(LWLiveAnnouncementSilent), @(LWLiveAnnouncementNone)];
    let rows = @[
        // macOS shows these before Playable is asked, so they cannot be switched off here.
        Choice(LWSettingsText(@"Your podcasts go live"), LWSettingsText(@"macOS tells you when a podcast you have subscribed to goes live."), @[loud, quiet],
               ^NSInteger { return defaults.followedLiveAnnouncement != LWLiveAnnouncementWithSound; },
               ^(NSInteger index) {
                   defaults.followedLiveAnnouncement = index ? LWLiveAnnouncementSilent : LWLiveAnnouncementWithSound;
                   sound.update();
               }),
        sound,
        Choice(LWSettingsText(@"All others go live"), LWSettingsText(@"Playable can also tell you when any other podcast goes live."),
               @[loud, quiet, LWSettingsText(@"Not at all")], ^{ return (NSInteger)[others indexOfObject:@(defaults.otherLiveAnnouncement)]; },
               ^(NSInteger index) {
                   defaults.otherLiveAnnouncement = others[index].integerValue;
                   sound.update();
               })
    ];
    let open = [[LWPillButton alloc] initWithTitle:LWSettingsText(@"Open") height:LWPillHeight];
    open.action = ^{ [system openNotificationSettings]; };
    let blocked = @[[[LWSettingsRow alloc] initWithTitle:LWSettingsText(@"macOS blocks the notifications.") note:nil accessory:open control:nil]];
    page.rows = rows;
    page.refresh = ^{
        [system askWhetherNotificationsAreBlocked:^(BOOL isBlocked) {
            @strongify(page);
            page.rows = isBlocked ? [blocked arrayByAddingObjectsFromArray:rows] : rows;
        }];
    };
    page.refresh();
    return page;
}

/**
 The one sound for both kinds of podcasts. The user defaults keep one for each kind, and earlier versions could make them differ.

 @param arrange Called after the explanation has changed.
 @return The row. It shows only what is in use: the sound of every kind that is announced with one.
 */
- (LWSettingsRow *)soundRowWithArrange:(dispatch_block_t)arrange {
    let defaults = _defaults;
    let system = _system;
    let sounds = LWNotificationSound.availableSounds;
    NSInteger (^stored)(LWLiveAnnouncementScope) = ^(LWLiveAnnouncementScope scope) { return (NSInteger)[sounds indexOfObject:[system soundForScope:scope]]; };
    BOOL (^isInUse)(LWLiveAnnouncementScope) = ^BOOL(LWLiveAnnouncementScope scope) {
        return (scope == LWLiveAnnouncementScopeFollowed ? defaults.followedLiveAnnouncement : defaults.otherLiveAnnouncement) == LWLiveAnnouncementWithSound;
    };
    BOOL (^differ)(void) = ^BOOL {
        return isInUse(LWLiveAnnouncementScopeFollowed) && isInUse(LWLiveAnnouncementScopeOther)
            && stored(LWLiveAnnouncementScopeFollowed) != stored(LWLiveAnnouncementScopeOther);
    };
    NSInteger (^shown)(void) = ^NSInteger {
        if (differ()) return NSNotFound;
        if (isInUse(LWLiveAnnouncementScopeFollowed)) return stored(LWLiveAnnouncementScopeFollowed);
        return isInUse(LWLiveAnnouncementScopeOther) ? stored(LWLiveAnnouncementScopeOther) : NSNotFound;
    };

    let control = [[LWChoiceControl alloc] initWithName:LWSettingsText(@"Sound") options:[sounds valueForKey:@"name"]];
    let row = [[LWSettingsRow alloc] initWithTitle:LWSettingsText(@"Sound") note:LWSettingsText(@"A click plays it.") control:control];
    @weakify(row);
    row.update = ^{
        @strongify(row);
        control.chosenIndex = shown();
        control.enabled = isInUse(LWLiveAnnouncementScopeFollowed) || isInUse(LWLiveAnnouncementScopeOther);
        row.note = !differ() ? LWSettingsText(@"A click plays it.")
            : [NSString stringWithFormat:LWSettingsText(@"Your podcasts: %1$@. All others: %2$@. A click sets both."),
               [system soundForScope:LWLiveAnnouncementScopeFollowed].name, [system soundForScope:LWLiveAnnouncementScopeOther].name];
        arrange();
    };
    row.update();
    control.choose = ^(NSInteger index) {
        @strongify(row);
        let before = shown();
        if (index != before) {
            for (NSNumber *kind in @[@(LWLiveAnnouncementScopeFollowed), @(LWLiveAnnouncementScopeOther)]) {
                let scope = (LWLiveAnnouncementScope)kind.integerValue;
                // A kind that is silent now follows along, unless it has a sound of its own that nobody can see here.
                if (isInUse(scope) || stored(scope) == before) [system setSound:sounds[index] forScope:scope];
            }
        }
        row.update();
        [system playSound:sounds[index]];
    };
    return row;
}

- (LWSettingsPage *)generalPage {
    let defaults = _defaults;
    let system = _system;
    let languages = system.languages;
    let names = [NSMutableArray<NSString *> arrayWithObject:LWSettingsText(@"Like the Mac")];
    for (NSString *code in languages) {
        // Each in its own tongue, so everybody finds theirs.
        let locale = [NSLocale localeWithLocaleIdentifier:code];
        [names addObject:[[locale localizedStringForLanguageCode:code] capitalizedStringWithLocale:locale] ?: code];
    }
    let page = [[LWSettingsPage alloc] initWithTitle:LWSettingsText(@"General")];
    page.rows = @[
        Choice(LWSettingsText(@"Language"), LWSettingsText(@"Playable speaks the new language right away."), names, ^NSInteger {
                   let language = defaults.preferredLanguage ? [languages indexOfObject:defaults.preferredLanguage] : NSNotFound;
                   return language == NSNotFound ? 0 : (NSInteger)language + 1;
               }, ^(NSInteger index) {
                   defaults.preferredLanguage = index ? languages[index - 1] : nil;
                   // The row that was pressed is replaced, so it finishes with the press first.
                   dispatch_async(dispatch_get_main_queue(), ^{ [system speakLanguages:[defaults stringArrayForKey:@"AppleLanguages"] ?: @[]]; });
               }),
        Switch(LWSettingsText(@"Start at login"), LWSettingsText(@"Playable is there as soon as your Mac runs."),
               ^{ return system.startsAtLogin; }, ^(BOOL isOn) { system.startsAtLogin = isOn; }),
        Choice(LWSettingsText(@"Show Playable"), LWSettingsText(@"Playable keeps running either way. Without the Dock icon you open the window from the menu bar."),
               @[LWSettingsText(@"In the Dock"), LWSettingsText(@"In the menu bar"), LWSettingsText(@"Both")],
               ^{ return (NSInteger)defaults.applicationPresence; }, ^(NSInteger index) { defaults.applicationPresence = index; })
    ];
    return page;
}

@end
