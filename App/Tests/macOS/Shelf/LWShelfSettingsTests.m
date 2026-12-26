//
//  LWShelfSettingsTests.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <Carbon/Carbon.h>
#import <QuartzCore/QuartzCore.h>
#import <XCTest/XCTest.h>
#import "LWAboutPage.h"
#import "LWAppLanguage.h"
#import "LWCatalogNotifications.h"
#import "LWChoiceControl.h"
#import "LWFeed.h"
#import "LWInputField.h"
#import "LWPillButton.h"
#import "LWSettingsText.h"
#import "LWShelfSettings.h"
#import "LWShelfStage.h"
#import "LWStatusMenuPlayerRow.h"
#import "LWSwitchControl.h"
#import "LWUserManager+Avatar.h"
#import "Macros.h"
#import "NSUserDefaults+Playable.h"
#import "PlayableMac-Swift.h"
#import "XCTestCase+Playable.h"

static NSString *const kSuite = @"ShelfSettingsTests";

typedef NS_ENUM(NSUInteger, LWTestSection) {
    LWTestSectionAppearance, LWTestSectionListening, LWTestSectionAnnouncements, LWTestSectionGeneral, LWTestSectionAccount, LWTestSectionAbout
};

@interface LWUserManager (SettingsFixture)
- (instancetype)initSingleton;
@end

/// Notes what the settings change outside of the user defaults, and changes nothing.
@interface LWTestSystem : LWSettingsSystem
@property (nonatomic) BOOL refusesLogin, isBlocked, login, remembers;
@property (nonatomic) LWApplicationAppearance look;
@property (nonatomic) NSMutableDictionary<NSNumber *, LWNotificationSound *> *sounds;
@property (nonatomic) LWNotificationSound *played;
@property (nonatomic) NSUInteger openings;
@property (nonatomic) NSArray<NSString *> *spoken;
@property (nonatomic) NSURL *chosenFile;
@property (nonatomic) NSData *saved;
@property (nonatomic) NSError *saveError;
@property (nonatomic) NSUInteger questions;
@end
@implementation LWTestSystem
- (LWApplicationAppearance)appearance { return self.look; }
- (void)setAppearance:(LWApplicationAppearance)appearance { self.look = appearance; }
- (BOOL)startsAtLogin { return self.login; }
- (void)setStartsAtLogin:(BOOL)startsAtLogin { if (!self.refusesLogin) self.login = startsAtLogin; }
- (NSArray<NSString *> *)languages { return @[@"de", @"en"]; }
- (void)speakLanguages:(NSArray<NSString *> *)languages { self.spoken = languages; }
- (void)applyRemembersSpeakerVolume:(BOOL)remembers { self.remembers = remembers; }
- (LWNotificationSound *)soundForScope:(LWLiveAnnouncementScope)scope { return self.sounds[@(scope)] ?: LWNotificationSound.defaultSound; }
- (void)setSound:(LWNotificationSound *)sound forScope:(LWLiveAnnouncementScope)scope {
    if (!self.sounds) self.sounds = NSMutableDictionary.new;
    self.sounds[@(scope)] = sound;
}
- (void)playSound:(LWNotificationSound *)sound { self.played = sound; }
- (void)askWhetherNotificationsAreBlocked:(void (^)(BOOL))answer { answer(self.isBlocked); }
- (void)openNotificationSettings { self.openings++; }
- (void)chooseSubscriptionsIn:(NSWindow *)window completion:(void (^)(NSURL *))completion {
    self.questions++;
    completion(self.chosenFile);
}
- (void)saveSubscriptions:(NSData *)data in:(NSWindow *)window completion:(void (^)(NSError *))completion {
    self.saved = data;
    completion(self.saveError);
}
@end

@interface LWTransferResult ()
@property (nonatomic, readwrite) NSUInteger added, known;
@property (nonatomic, copy, readwrite) NSArray<NSString *> *refused;
@property (nonatomic, readwrite, getter=isCancelled) BOOL cancelled;
@property (nonatomic, strong, readwrite) NSError *error;
@end

/// An import that gets on when the test says so.
@interface LWTestTransfer : LWSubscriptionTransfer
@property (nonatomic) NSURL *file;
@property (nonatomic) NSData *list;
@property (nonatomic) BOOL works, waits;
@property (nonatomic) NSUInteger count, sum, cancellations;
@property (nonatomic) LWTransferResult *outcome;
@end
@implementation LWTestTransfer
- (BOOL)isImporting { return self.works; }
- (NSUInteger)done { return self.count; }
- (NSUInteger)total { return self.sum; }
- (LWTransferResult *)result { return self.outcome; }
- (BOOL)isReady { return !self.waits; }
- (NSData *)exportedFile { return self.list; }
- (void)forgetResult { self.outcome = nil; }
- (void)cancel { self.cancellations++; }
- (void)announce { [NSNotificationCenter.defaultCenter postNotificationName:LWSubscriptionTransferDidChangeNotification object:self]; }
- (void)importFile:(NSURL *)file {
    self.file = file;
    self.works = YES;
    [self announce];
}
- (void)endWith:(LWTransferResult *)result {
    self.works = NO;
    self.outcome = result;
    [self announce];
}
@end

/// A listener that is never saved.
@interface LWTestAccount : PFUser
@property (nonatomic, copy) NSString *testName;
@end
@implementation LWTestAccount
@synthesize testName;
- (NSString *)username { return self.testName; }
@end

/// Answers like the server, at once or when the test says so.
@interface LWTestAccounts : LWUserManager
@property (nonatomic, copy) NSString *address;
@property (nonatomic) LWTestAccount *account;
@property (nonatomic) NSError *error;
@property (nonatomic) BOOL answersLate, refusesDeletion;
/// Parse signs out on the Mac even when the server cannot revoke the session.
@property (nonatomic) BOOL signsOutDespiteError;
@property (nonatomic, copy) dispatch_block_t late;
@property (nonatomic) NSMutableArray<NSString *> *calls;
@end
@implementation LWTestAccounts
- (BOOL)userIsAuthenticated { return self.address != nil; }
- (NSString *)userEmail { return self.address; }
- (PFUser *)currentUser { return self.account; }
- (void)note:(NSString *)call then:(dispatch_block_t)answer {
    if (!self.calls) self.calls = NSMutableArray.new;
    [self.calls addObject:call];
    if (self.answersLate) self.late = answer;
    else answer();
}
- (void)loginInBackgroundWithUsername:(NSString *)username password:(NSString *)password success:(LWLoginSuccessHandler)success failure:(LWLoginFailureHandler)failure {
    [self note:[NSString stringWithFormat:@"login %@ %@", username, password] then:^{
        if (self.error) return failure(self.error);
        self.address = @"frank@example.org";
        success(self.account);
    }];
}
- (void)signupInBackgroundWithUsername:(NSString *)username password:(NSString *)password email:(NSString *)email success:(LWSignUpSuccessHandler)success failure:(LWSignUpFailureHandler)failure {
    [self note:[NSString stringWithFormat:@"signup %@ %@ %@", username, password, email] then:^{
        if (self.error) return failure(self.error);
        self.address = email;
        success(self.account);
    }];
}
- (void)resetPasswordForEmail:(NSString *)email success:(LWResetPasswordSuccessHandler)success failure:(LWResetPasswordFailureHandler)failure {
    [self note:[@"reset " stringByAppendingString:email] then:^{
        if (self.error) failure(self.error);
        else success();
    }];
}
- (void)logOutInBackgroundWithCompletion:(LWLogoutHandler)completion {
    [self note:@"logout" then:^{
        if (!self.error || self.signsOutDespiteError) self.address = nil;
        completion(self.error);
    }];
}
- (void)deleteAccountWithCompletion:(LWDeleteAccountResultHandler)completion {
    [self note:@"delete" then:^{
        if (!self.refusesDeletion) self.address = nil;
        completion(!self.refusesDeletion);
    }];
}
- (void)avatarImageForUser:(PFUser *)user withPlaceholderImage:(NSImage *)placeholder completion:(LWAvatarImageHandler)completion {
    completion(placeholder);
    completion([NSImage imageWithSize:placeholder.size flipped:NO drawingHandler:^BOOL(NSRect rect) {
        [[[NSGradient alloc] initWithStartingColor:NSColor.systemTealColor endingColor:NSColor.systemIndigoColor] drawInRect:rect angle:60];
        return YES;
    }]);
}
@end

@interface LWShelfSettingsTests : XCTestCase
@property (nonatomic) NSUserDefaults *defaults;
@property (nonatomic) LWTestSystem *system;
@property (nonatomic) LWTestAccounts *users;
@property (nonatomic) LWShelfSettings *settings;
@property (nonatomic) LWTestTransfer *transfer;
@property (nonatomic) LWSettingsView *view;
@property (nonatomic) LWShelfStage *stage;
@end

@implementation LWShelfSettingsTests

- (void)setUp {
    self.continueAfterFailure = NO;
    self.defaults = [[NSUserDefaults alloc] initWithSuiteName:kSuite];
    [self.defaults removePersistentDomainForName:kSuite];
    self.system = LWTestSystem.new;
    self.system.look = LWApplicationAppearanceAuto;
    self.users = [[LWTestAccounts alloc] initSingleton];
    self.users.account = [[LWTestAccount alloc] initWithClassName:PFUser.parseClassName];
    self.users.account.testName = @"frank";
    self.settings = [[LWShelfSettings alloc] initWithDefaults:self.defaults system:self.system users:self.users];
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wnonnull"
    self.transfer = [[LWTestTransfer alloc] initWithLibrary:nil catalog:nil users:nil];
#pragma clang diagnostic pop
    self.settings.transfer = self.transfer;
    self.view = [self.settings makeView];
    self.view.frame = NSMakeRect(0, 0, 804, 800);
}

- (void)tearDown {
    [self.stage close];
    [self.defaults removePersistentDomainForName:kSuite];
}

// MARK: - Helpers

- (NSArray<NSView *> *)viewsOf:(Class)type in:(NSView *)root {
    let found = NSMutableArray.new;
    for (NSView *view in root.subviews) {
        if (view.isHidden) continue;
        if ([view isKindOfClass:type]) [found addObject:view];
        [found addObjectsFromArray:[self viewsOf:type in:view]];
    }
    return found;
}

- (NSView *)viewOf:(Class)type named:(NSString *)key {
    for (NSView *view in [self viewsOf:type in:self.view.page]) if ([view.accessibilityLabel isEqualToString:LWSettingsText(key)]) return view;
    XCTFail(@"%@ is missing", key);
    return nil;
}

- (void)press:(NSString *)option of:(NSString *)name {
    let choice = [self viewOf:LWChoiceControl.class named:name];
    for (NSView *pill in [self viewsOf:LWPillButton.class in:choice]) {
        if ([pill.accessibilityLabel isEqualToString:LWSettingsText(option)]) {
            [pill accessibilityPerformPress];
            return;
        }
    }
    XCTFail(@"%@ has no %@", name, option);
}

- (NSInteger)chosenOf:(NSString *)name { return ((LWChoiceControl *)[self viewOf:LWChoiceControl.class named:name]).chosenIndex; }
- (void)turn:(NSString *)name { [[self viewOf:LWSwitchControl.class named:name] accessibilityPerformPress]; }
- (void)press:(NSString *)name { [[self viewOf:LWPillButton.class named:name] accessibilityPerformPress]; }

- (void)type:(NSString *)text into:(LWInputKind)kind {
    for (LWInputField *field in [self viewsOf:LWInputField.class in:self.view.page]) if (field.kind == kind) {
        field.text = text;
        return;
    }
    XCTFail(@"No field of kind %ld", kind);
}

/// Whether a text can be read in the open section.
- (BOOL)reads:(NSString *)text {
    for (NSTextField *label in [self viewsOf:NSTextField.class in:self.view.page]) if ([label.stringValue isEqualToString:text]) return YES;
    return NO;
}

- (BOOL)reads:(NSString *)key with:(NSString *)value { return [self reads:[NSString stringWithFormat:LWSettingsText(key), value]]; }

- (NSError *)parseError:(NSInteger)code { return [NSError errorWithDomain:PFParseErrorDomain code:code userInfo:nil]; }

- (void)openStageWithSize:(CGSize)size dark:(BOOL)isDark {
    [self.stage close];
    self.stage = [[LWShelfStage alloc] initWithSize:size subscriptions:16 dark:isDark];
    __weak typeof(self) weakSelf = self;
    [self.stage.shelf setContentProvider:^NSView *{
        weakSelf.view = [weakSelf.settings makeView];
        return weakSelf.view;
    } forPage:LWShelfPageSettings];
    [self.stage.shelf togglePage:LWShelfPageSettings];
    [self.stage wait:1.2];
}

// MARK: - What is set

- (void)testTheAppearanceKeepsEveryOldSetting {
    XCTAssertEqual([self chosenOf:@"Brightness"], 0);
    [self press:@"Dark" of:@"Brightness"];
    XCTAssertEqual(self.system.look, LWApplicationAppearanceDark);

    XCTAssertEqual([self chosenOf:@"Color of the player"], 0);
    [self press:@"Neutral" of:@"Color of the player"];
    XCTAssertEqualObjects([self.defaults objectForKey:@"PlayerTintMode"], @(LWPlayerTintModeNone));
    [self press:@"From the cover" of:@"Color of the player"];
    XCTAssertEqual([self.defaults integerForKey:@"PlayerTintMode"], LWPlayerTintModeDynamic);
    [self press:@"From the Mac" of:@"Color of the player"];
    XCTAssertEqual([self.defaults integerForKey:@"PlayerTintMode"], LWPlayerTintModeSystem);

    [self turn:@"Color the text and buttons of the player"];
    XCTAssertTrue([self.defaults boolForKey:@"TintsPlayerDecorations"]);
    [self press:@"Turn gray" of:@"Colors in the background"];
    XCTAssertTrue([self.defaults boolForKey:@"DesaturateWhenWindowIsInactive"]);

    let hadBars = self.defaults.showsSpectrumAnalyzer;
    [self turn:@"Show sound bars"];
    XCTAssertNotEqual(self.defaults.showsSpectrumAnalyzer, hadBars);
}

/// Tells the red, green and blue of a point of a picture, drawn in one of the appearances.
- (NSColor *)colorOf:(NSImage *)picture at:(NSPoint)point dark:(BOOL)isDark {
    let bitmap = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:(NSInteger)picture.size.width pixelsHigh:(NSInteger)picture.size.height
                                                      bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO
                                                     colorSpaceName:NSCalibratedRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
    [[NSAppearance appearanceNamed:isDark ? NSAppearanceNameDarkAqua : NSAppearanceNameAqua] performAsCurrentDrawingAppearance:^{
        [NSGraphicsContext saveGraphicsState];
        NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithBitmapImageRep:bitmap];
        [picture drawInRect:NSMakeRect(0, 0, picture.size.width, picture.size.height)];
        [NSGraphicsContext restoreGraphicsState];
    }];
    return [bitmap colorAtX:(NSInteger)(point.x * picture.size.width) y:(NSInteger)(point.y * picture.size.height)];
}

- (NSArray<NSImage *> *)picturesOf:(NSString *)name { return ((LWChoiceControl *)[self viewOf:LWChoiceControl.class named:name]).pictures; }

- (void)testTheChoicesOfTheAppearanceShowWhatTheyDo {
    // In the free part of the desktop the brightness is seen, and in the middle of the window a cover.
    let left = NSMakePoint(0.08, 0.5), right = NSMakePoint(0.92, 0.5), cover = NSMakePoint(0.5, 0.6);
    let looks = [self picturesOf:@"Brightness"];
    XCTAssertEqual(looks.count, 3);
    for (NSNumber *isDark in @[@NO, @YES]) {
        CGFloat (^light)(NSUInteger, NSPoint) = ^(NSUInteger index, NSPoint point) { return [self colorOf:looks[index] at:point dark:isDark.boolValue].brightnessComponent; };
        XCTAssertGreaterThan(light(0, left), 0.7);
        XCTAssertLessThan(light(0, right), 0.3);
        XCTAssertGreaterThan(light(1, right), 0.7);
        XCTAssertLessThan(light(2, left), 0.3);

        let backgrounds = [self picturesOf:@"Colors in the background"];
        XCTAssertEqual(backgrounds.count, 2);
        XCTAssertGreaterThan([self colorOf:backgrounds[0] at:cover dark:isDark.boolValue].saturationComponent, 0.3);
        XCTAssertLessThan([self colorOf:backgrounds[1] at:cover dark:isDark.boolValue].saturationComponent, 0.05);
        XCTAssertEqual([self colorOf:backgrounds[0] at:left dark:isDark.boolValue].brightnessComponent < 0.5, isDark.boolValue);
    }
}

- (void)testTheColorOfThePlayerIsShownOnTheCardOfTheMenuBar {
    // The middle of the cover, the free room next to it and the middle of the button that stops.
    let cover = NSMakePoint(0.2, 0.5), card = NSMakePoint(0.33, 0.5), button = NSMakePoint(0.834, 0.5);
    let players = [self picturesOf:@"Color of the player"];
    XCTAssertEqual(players.count, 3);
    for (NSNumber *isDark in @[@NO, @YES]) {
        NSColor *(^color)(NSUInteger, NSPoint) = ^(NSUInteger index, NSPoint point) { return [self colorOf:players[index] at:point dark:isDark.boolValue]; };
        for (NSUInteger index = 0; index < 3; index++) {
            XCTAssertGreaterThan(color(index, cover).saturationComponent, 0.3, @"The cover keeps its colors");
            XCTAssertNotEqualWithAccuracy(color(index, button).brightnessComponent, color(index, card).brightnessComponent, 0.03);
        }
        let plain = color(2, card), tinted = color(0, card), source = color(0, cover);
        XCTAssertLessThan(plain.saturationComponent, 0.05);
        let wash = kLWStatusMenuPlayerWashOpacity;
        XCTAssertEqualWithAccuracy(tinted.redComponent, plain.redComponent * (1 - wash) + source.redComponent * wash, 0.02);
        XCTAssertEqualWithAccuracy(tinted.greenComponent, plain.greenComponent * (1 - wash) + source.greenComponent * wash, 0.02);
    }
}

- (void)testThePicturesFollowANewAccentColorAtOnce {
    [self openStageWithSize:NSMakeSize(1080, 680) dark:NO];
    let choice = (LWChoiceControl *)[self viewOf:LWChoiceControl.class named:@"Color of the player"];
    __block NSUInteger drawings = 0;
    let picture = [NSImage imageWithSize:NSMakeSize(70, 42) flipped:NO drawingHandler:^BOOL(NSRect rect) {
        drawings++;
        return YES;
    }];
    picture.cacheMode = NSImageCacheNever;
    choice.pictures = @[picture, picture, picture];
    [self.stage wait:0.5];
    let before = drawings;
    XCTAssertGreaterThan(before, 0);
    [NSNotificationCenter.defaultCenter postNotificationName:NSSystemColorsDidChangeNotification object:nil];
    [self.stage wait:0.5];
    XCTAssertEqual(drawings, before + 3);
}

- (void)testAPictureChangesNeitherTheKeyboardNorVoiceOver {
    let choice = (LWChoiceControl *)[self viewOf:LWChoiceControl.class named:@"Brightness"];
    let plain = [[LWChoiceControl alloc] initWithName:@"Plain" options:@[@"One"]];
    let pills = [self viewsOf:LWPillButton.class in:choice];
    XCTAssertGreaterThan([choice heightForWidth:600], [plain heightForWidth:600] + 40);
    XCTAssertGreaterThan([choice heightForWidth:120], 2 * [choice heightForWidth:600], @"The cards wrap");
    XCTAssertEqualObjects(pills[1].accessibilityLabel, LWSettingsText(@"Light"));
    XCTAssertEqualObjects(pills[1].accessibilityRole, NSAccessibilityRadioButtonRole);
    XCTAssertTrue(pills[1].acceptsFirstResponder);
    for (NSView *pill in pills) XCTAssertLessThanOrEqual(NSMaxY(pill.frame), NSHeight(choice.frame));
}

/// The explanations come from Podlive. VoiceOver reads each of them at its control.
- (void)testTheSettingsExplainThemselves {
    NSDictionary<NSNumber *, NSDictionary<NSString *, NSString *> *> *notes = @{
        @(LWTestSectionAppearance): @{
            @"Brightness": @"“Like the Mac” follows the setting of macOS.",
            @"Color of the player": @"“From the cover” takes the color of the cover that is playing, so the player in the menu bar changes with the podcast. “From the Mac” takes the accent color of System Settings.",
            @"Color the text and buttons of the player": @"When the color comes from the cover, the buttons and sound bars of the player in the menu bar take it on as well. Otherwise they are black or white, whichever is easy to read.",
            @"Colors in the background": @"While another window is in front, the shelf keeps its colors or gives them up. Then whatever you are working on is the only thing with color on the screen.",
            @"Show sound bars": @"They move with what you hear, in the player, in the menu bar and in the panel it opens. When they are off, nothing is measured."
        },
        @(LWTestSectionAnnouncements): @{
            @"Your podcasts go live": @"macOS tells you when a podcast you have subscribed to goes live.",
            @"All others go live": @"Playable can also tell you when any other podcast goes live."
        },
        @(LWTestSectionGeneral): @{
            @"Language": @"Playable speaks the new language right away.",
            @"Show Playable": @"Playable keeps running either way. Without the Dock icon you open the window from the menu bar."
        }
    };
    let german = [NSBundle bundleWithPath:[NSBundle.mainBundle pathForResource:@"de" ofType:@"lproj"]];
    for (NSNumber *section in notes) {
        [self.view openSectionAtIndex:section.unsignedIntegerValue];
        for (NSString *name in notes[section]) {
            NSString *key = notes[section][name];
            XCTAssertTrue([self reads:LWSettingsText(key)], @"%@", key);
            XCTAssertEqualObjects([self viewOf:NSView.class named:name].accessibilityHelp, LWSettingsText(key));
            XCTAssertNotEqualObjects([german localizedStringForKey:key value:key table:@"Settings"], key, @"No German text");
        }
    }
}

- (void)testTheExplanationOfTheVolumeFollowsTheChoice {
    let forAll = LWSettingsText(@"The volume of the podcast you are listening to also counts for all others.");
    let forEach = LWSettingsText(@"Playable remembers the volume only for the podcast you are listening to. When you switch to another one, it changes to the volume of that one.");
    [self.view openSectionAtIndex:LWTestSectionListening];
    XCTAssertTrue([self reads:forEach]);
    [self press:@"The same for all" of:@"Remember the volume"];
    XCTAssertTrue([self reads:forAll]);
    XCTAssertFalse([self reads:forEach]);
    XCTAssertEqualObjects([self viewOf:LWChoiceControl.class named:@"Remember the volume"].accessibilityHelp, forAll);
    self.defaults.volumeLevelPersistenceBehaviour = LWPlayerVolumeLevelPersistenceBehaviourPerChannel;
    [NSNotificationCenter.defaultCenter postNotificationName:NSApplicationDidBecomeActiveNotification object:NSApp];
    XCTAssertTrue([self reads:forEach]);
}

- (void)testListeningKeepsTheVolumes {
    [self.view openSectionAtIndex:LWTestSectionListening];
    XCTAssertEqual([self chosenOf:@"Remember the volume"], 1);
    [self press:@"The same for all" of:@"Remember the volume"];
    XCTAssertEqual([self.defaults integerForKey:@"VolumePersistanceBehaviour"], LWPlayerVolumeLevelPersistenceBehaviourGlobal);

    XCTAssertTrue([self reads:LWSettingsText(@"Connecting brings back your last volume, even if somebody changed it on the speaker meanwhile.")]);
    [self turn:@"Remember the volume of the AirPlay speakers"];
    XCTAssertTrue([self.defaults boolForKey:@"RememberAirPlaySpeakerVolume"]);
    XCTAssertTrue(self.system.remembers);
}

- (void)testAnnouncementsChooseTheirSound {
    [self.view openSectionAtIndex:LWTestSectionAnnouncements];
    XCTAssertEqual([self chosenOf:@"Your podcasts go live"], 0);
    XCTAssertEqual([self chosenOf:@"All others go live"], 1);

    let sound = LWNotificationSound.availableSounds.lastObject;
    [self press:sound.name of:@"Sound"];
    XCTAssertEqual(self.system.played, sound);
    XCTAssertEqual(self.system.sounds[@(LWLiveAnnouncementScopeFollowed)], sound);
    XCTAssertEqual(self.system.sounds[@(LWLiveAnnouncementScopeOther)], sound);

    [self press:@"Without sound" of:@"Your podcasts go live"];
    XCTAssertEqual(self.defaults.followedLiveAnnouncement, LWLiveAnnouncementSilent);
    let choice = (LWChoiceControl *)[self viewOf:LWChoiceControl.class named:@"Sound"];
    XCTAssertFalse(choice.isEnabled, @"Nothing sounds, so there is nothing to choose");
    [self press:@"With sound" of:@"All others go live"];
    XCTAssertTrue(choice.isEnabled);
    [self press:@"Not at all" of:@"All others go live"];
    XCTAssertEqual(self.defaults.otherLiveAnnouncement, LWLiveAnnouncementNone);
}

/// Opens the announcements with a sound of its own for each kind of podcast.
- (void)openAnnouncementsFollowed:(LWLiveAnnouncement)followed other:(LWLiveAnnouncement)other {
    let sounds = LWNotificationSound.availableSounds;
    XCTAssertGreaterThan(sounds.count, 2);
    self.system.sounds = [@{@(LWLiveAnnouncementScopeFollowed): sounds[0], @(LWLiveAnnouncementScopeOther): sounds[1]} mutableCopy];
    self.defaults.followedLiveAnnouncement = followed;
    self.defaults.otherLiveAnnouncement = other;
    [self.view openSectionAtIndex:LWTestSectionAnnouncements];
}

- (void)expectSoundForFollowed:(NSUInteger)followed other:(NSUInteger)other {
    let sounds = LWNotificationSound.availableSounds;
    XCTAssertEqualObjects(self.system.sounds[@(LWLiveAnnouncementScopeFollowed)], sounds[followed]);
    XCTAssertEqualObjects(self.system.sounds[@(LWLiveAnnouncementScopeOther)], sounds[other]);
}

- (void)testTheSoundRowShowsTheSoundInUse {
    let sounds = LWNotificationSound.availableSounds;
    [self openAnnouncementsFollowed:LWLiveAnnouncementSilent other:LWLiveAnnouncementWithSound];
    XCTAssertEqual([self chosenOf:@"Sound"], 1);
    XCTAssertTrue([self reads:LWSettingsText(@"A click plays it.")]);

    [self press:sounds[1].name of:@"Sound"];
    XCTAssertEqualObjects(self.system.played, sounds[1]);
    [self expectSoundForFollowed:0 other:1];

    [self press:sounds[2].name of:@"Sound"];
    XCTAssertEqual([self chosenOf:@"Sound"], 2);
    [self expectSoundForFollowed:0 other:2];

    [self press:@"Not at all" of:@"All others go live"];
    XCTAssertEqual([self chosenOf:@"Sound"], NSNotFound, @"Nothing sounds");
    [self press:@"With sound" of:@"Your podcasts go live"];
    XCTAssertEqual([self chosenOf:@"Sound"], 0);
}

- (void)testTwoDifferentSoundsAreBothNamed {
    let sounds = LWNotificationSound.availableSounds;
    [self openAnnouncementsFollowed:LWLiveAnnouncementWithSound other:LWLiveAnnouncementWithSound];
    let both = [NSString stringWithFormat:LWSettingsText(@"Your podcasts: %1$@. All others: %2$@. A click sets both."), sounds[0].name, sounds[1].name];
    XCTAssertEqual([self chosenOf:@"Sound"], NSNotFound);
    XCTAssertTrue([self reads:both]);
    XCTAssertEqualObjects([self viewOf:LWChoiceControl.class named:@"Sound"].accessibilityHelp, both);
    [self expectSoundForFollowed:0 other:1];

    [self press:sounds[1].name of:@"Sound"];
    XCTAssertEqual([self chosenOf:@"Sound"], 1);
    [self expectSoundForFollowed:1 other:1];
    XCTAssertFalse([self reads:both]);
    XCTAssertTrue([self reads:LWSettingsText(@"A click plays it.")]);
}

/// Somebody who comes back from another app goes on where they were.
- (void)testComingBackKeepsTheKeyboardWhereItWas {
    [self openStageWithSize:CGSizeMake(1480, 900) dark:NO];
    let sections = @{@(LWTestSectionAnnouncements): @"All others go live", @(LWTestSectionGeneral): @"Show Playable"};
    for (NSNumber *section in sections) {
        [self.view openSectionAtIndex:section.unsignedIntegerValue];
        [self.stage wait:0.8];
        let pill = [self viewsOf:LWPillButton.class in:[self viewOf:LWChoiceControl.class named:sections[section]]].lastObject;
        XCTAssertTrue([self.stage.window makeFirstResponder:pill]);
        for (NSNumber *isBlocked in @[@NO, @YES, @NO]) {
            self.system.isBlocked = isBlocked.boolValue;
            self.system.login = isBlocked.boolValue;
            [NSNotificationCenter.defaultCenter postNotificationName:NSApplicationDidBecomeActiveNotification object:NSApp];
            XCTAssertEqual(self.stage.window.firstResponder, pill);
            XCTAssertEqual(pill.window, self.stage.window);
        }
    }
}

- (void)testTheFocusOfARowThatGoesMovesToTheHeading {
    self.system.isBlocked = YES;
    [self openStageWithSize:CGSizeMake(1480, 900) dark:NO];
    [self.view openSectionAtIndex:LWTestSectionAnnouncements];
    [self.stage wait:0.8];
    XCTAssertTrue([self.stage.window makeFirstResponder:[self viewOf:LWPillButton.class named:@"Open"]]);
    self.system.isBlocked = NO;
    [NSNotificationCenter.defaultCenter postNotificationName:NSApplicationDidBecomeActiveNotification object:NSApp];
    XCTAssertEqual(self.stage.window.firstResponder, self.view.page.heading);
}

- (void)testAnExplanationUsesTheWidthOfItsRow {
    let row = [[LWSettingsRow alloc] initWithTitle:@"Title" note:LWSettingsText(@"Then your subscriptions are the same on Mac and iPhone.") control:nil];
    let line = [[LWSettingsRow alloc] initWithTitle:@"Title" note:@"One line" control:nil];
    XCTAssertEqual([row heightForWidth:600], [line heightForWidth:600]);
}

- (void)testBlockedNotificationsLeadToSystemSettings {
    self.system.isBlocked = YES;
    [self.view openSectionAtIndex:LWTestSectionAnnouncements];
    XCTAssertTrue([self reads:LWSettingsText(@"macOS blocks the notifications.")]);
    [self press:@"Open"];
    XCTAssertEqual(self.system.openings, 1);

    self.system.isBlocked = NO;
    [NSNotificationCenter.defaultCenter postNotificationName:NSApplicationDidBecomeActiveNotification object:NSApp];
    XCTAssertFalse([self reads:LWSettingsText(@"macOS blocks the notifications.")]);
}

- (void)testGeneralShowsWhatMacOSAnswers {
    [self.view openSectionAtIndex:LWTestSectionGeneral];
    [self turn:@"Start at login"];
    XCTAssertTrue(self.system.login);

    self.system.login = NO;
    self.system.refusesLogin = YES;
    [NSNotificationCenter.defaultCenter postNotificationName:NSApplicationDidBecomeActiveNotification object:NSApp];
    [self turn:@"Start at login"];
    XCTAssertFalse(((LWSwitchControl *)[self viewOf:LWSwitchControl.class named:@"Start at login"]).isOn, @"macOS refused");

    XCTAssertEqual([self chosenOf:@"Language"], 0);
    [self press:@"English" of:@"Language"];
    XCTAssertEqualObjects([self.defaults persistentDomainForName:kSuite][@"AppleLanguages"], @[@"en"]);
    XCTAssertNil(self.system.spoken, @"The row finishes with the press first");
    [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
    XCTAssertEqualObjects(self.system.spoken, @[@"en"]);
    [self press:@"Like the Mac" of:@"Language"];
    XCTAssertNil([self.defaults persistentDomainForName:kSuite][@"AppleLanguages"]);
    [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
    XCTAssertEqualObjects(self.system.spoken, [NSUserDefaults.standardUserDefaults stringArrayForKey:@"AppleLanguages"]);

    XCTAssertEqual([self chosenOf:@"Show Playable"], LWApplicationPresenceBoth);
    [self press:@"In the Dock" of:@"Show Playable"];
    XCTAssertEqual([self.defaults integerForKey:@"ApplicationPresence"], LWApplicationPresenceDock);
}

// MARK: - Account

- (void)testSigningInTellsWhatIsWrongAndKeepsWhatWasTyped {
    [self.view openSectionAtIndex:LWTestSectionAccount];
    [self press:@"Sign in"];
    XCTAssertTrue([self reads:LWSettingsText(@"Enter your username.")]);
    XCTAssertNil(self.users.calls);

    [self type:@" frank " into:LWInputKindUsername];
    [self type:@"secret " into:LWInputKindPassword];
    self.users.error = [self parseError:kPFErrorObjectNotFound];
    [self press:@"Sign in"];
    XCTAssertEqualObjects(self.users.calls, (@[@"login frank secret "]));
    XCTAssertTrue([self reads:LWSettingsText(@"The username or the password is wrong.")]);
    XCTAssertEqualObjects(((LWInputField *)[self viewsOf:LWInputField.class in:self.view.page].firstObject).text, @" frank ");

    self.users.error = [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorNotConnectedToInternet userInfo:nil];
    [self press:@"Sign in"];
    XCTAssertTrue([self reads:LWSettingsText(@"Playable cannot reach the server. Check your internet connection.")]);

    self.users.error = nil;
    [self press:@"Sign in"];
    XCTAssertTrue([self reads:@"Signed in as %@" with:@"frank@example.org"]);
}

- (LWTransferResult *)resultWithAdded:(NSUInteger)added known:(NSUInteger)known refused:(NSArray<NSString *> *)refused {
    let result = LWTransferResult.new;
    result.added = added;
    result.known = known;
    result.refused = refused;
    return result;
}

- (void)testAnImportShowsHowFarItIsAndWhatItBrought {
    [self openStageWithSize:NSMakeSize(1080, 680) dark:NO];
    [self.view openSectionAtIndex:LWTestSectionAccount];
    self.system.chosenFile = [NSURL fileURLWithPath:@"/abos.opml"];
    let import = [self viewOf:LWPillButton.class named:@"Import subscriptions"];
    [self.stage.window makeFirstResponder:import];
    [self press:@"Import subscriptions"];
    XCTAssertEqualObjects(self.transfer.file, self.system.chosenFile);
    let cancel = [self viewOf:LWPillButton.class named:@"Cancel the import"];
    XCTAssertEqual(self.stage.window.firstResponder, cancel, @"The keyboard stays where the button was");
    XCTAssertTrue(import.isHidden);

    self.transfer.count = 12;
    self.transfer.sum = 300;
    [self.transfer announce];
    let progress = [NSString localizedStringWithFormat:LWSettingsText(@"%1$ld of %2$ld podcasts"), 12L, 300L];
    XCTAssertFalse([self reads:progress], @"Whatever is quick shows nothing");
    [self.stage wait:0.6];
    XCTAssertTrue([self reads:progress]);
    [self press:@"Cancel the import"];
    XCTAssertEqual(self.transfer.cancellations, 1);

    [self.transfer endWith:[self resultWithAdded:1 known:2 refused:@[@"A", @"B", @"C", @"D"]]];
    let sentence = [NSString stringWithFormat:@"%@ %@ %@ A, B, C …", [NSString localizedStringWithFormat:LWSettingsText(@"%ld podcasts are new."), 1L],
                    [NSString localizedStringWithFormat:LWSettingsText(@"You already had %ld."), 2L], [NSString localizedStringWithFormat:LWSettingsText(@"%ld could not be read:"), 4L]];
    XCTAssertTrue([self reads:sentence]);
    XCTAssertFalse([sentence containsString:@"1 podcasts"] || [sentence containsString:@"1 Podcasts"], @"%@", sentence);
    XCTAssertEqual(self.stage.window.firstResponder, import);

    [self.view openSectionAtIndex:LWTestSectionGeneral];
    [self.stage wait:0.6];
    XCTAssertNil(self.transfer.outcome, @"It was read");
}

- (void)testAFileThatIsOfNoUseIsExplained {
    [self.view openSectionAtIndex:LWTestSectionAccount];
    let result = [self resultWithAdded:0 known:0 refused:@[]];
    result.error = [NSError errorWithDomain:LWFeedErrorDomain code:LWFeedErrorNoPodcast userInfo:nil];
    [self.transfer endWith:result];
    XCTAssertTrue([self reads:LWSettingsText(@"There are no podcasts in this file.")]);
    result.error = [NSError errorWithDomain:LWFeedErrorDomain code:LWFeedErrorTooLarge userInfo:nil];
    [self.transfer endWith:result];
    XCTAssertTrue([self reads:LWSettingsText(@"This file is too large.")]);
    result.error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileReadNoSuchFileError userInfo:nil];
    [self.transfer endWith:result];
    XCTAssertTrue([self reads:LWSettingsText(@"Playable cannot open this file.")]);
    [self press:@"Import subscriptions"];
    XCTAssertNil(self.transfer.file, @"Nobody chose a file");
}

- (void)testAnExportSavesWhatThereIs {
    [self.view openSectionAtIndex:LWTestSectionAccount];
    self.transfer.waits = YES;
    [self press:@"Export subscriptions"];
    XCTAssertNil(self.system.saved);
    XCTAssertTrue([self reads:LWSettingsText(@"Playable is still loading your subscriptions. Try again in a moment.")]);
    self.transfer.waits = NO;
    [self press:@"Export subscriptions"];
    XCTAssertNil(self.system.saved);
    XCTAssertTrue([self reads:LWSettingsText(@"You have not subscribed to anything yet.")]);
    self.transfer.list = [NSData dataWithBytes:"x" length:1];
    self.system.saveError = [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileWriteOutOfSpaceError userInfo:nil];
    [self press:@"Export subscriptions"];
    XCTAssertEqualObjects(self.system.saved, self.transfer.list);
    XCTAssertTrue([self reads:LWSettingsText(@"The file could not be saved. Try another place.")]);
    self.users.address = @"frank@example.org";
    [self.view openSectionAtIndex:LWTestSectionGeneral];
    [self.view openSectionAtIndex:LWTestSectionAccount];
    [self viewOf:LWPillButton.class named:@"Export subscriptions"];
    [self press:@"Delete the account"];
    XCTAssertFalse([self reads:LWSettingsText(@"Take your subscriptions along")], @"One question at a time");
}

- (void)testTheFirstStartAsksForTheFileOnce {
    [self.settings chooseImport];
    [self openStageWithSize:NSMakeSize(1080, 680) dark:NO];
    XCTAssertEqual(self.view.openIndex, LWTestSectionAccount);
    XCTAssertEqual(self.system.questions, 1);
    [self.view openSectionAtIndex:LWTestSectionGeneral];
    [self.view openSectionAtIndex:LWTestSectionAccount];
    [self.stage wait:0.3];
    XCTAssertEqual(self.system.questions, 1);
}

- (void)testCreatingAnAccount {
    [self.view openSectionAtIndex:LWTestSectionAccount];
    [self press:@"Create account"];
    [self type:@"frank" into:LWInputKindUsername];
    [self type:@"nowhere" into:LWInputKindEmail];
    [self type:@"secret" into:LWInputKindNewPassword];
    [self press:@"Create account"];
    XCTAssertTrue([self reads:LWSettingsText(@"This is not a valid email address.")]);
    XCTAssertNil(self.users.calls);

    [self type:@"new@example.org" into:LWInputKindEmail];
    self.users.error = [self parseError:kPFErrorUsernameTaken];
    [self press:@"Create account"];
    XCTAssertTrue([self reads:LWSettingsText(@"This username is taken.")]);
    self.users.error = [self parseError:kPFErrorInternalServer];
    [self press:@"Create account"];
    XCTAssertTrue([self reads:LWSettingsText(@"That did not work. Try again in a moment.")]);

    self.users.error = nil;
    [self press:@"Create account"];
    XCTAssertEqualObjects(self.users.calls.lastObject, @"signup frank secret new@example.org");
    XCTAssertTrue([self reads:@"Signed in as %@" with:@"new@example.org"]);
}

/// The catalog tells of the new listener as well, and that must not take the welcome away.
- (void)testANewListenerIsWelcomedAndHearsOfTheEmail {
    [self openStageWithSize:NSMakeSize(1080, 680) dark:NO];
    [self.view openSectionAtIndex:LWTestSectionAccount];
    [self press:@"Create account"];
    [self type:@"frank" into:LWInputKindUsername];
    [self type:@"new@example.org" into:LWInputKindEmail];
    [self type:@"secret" into:LWInputKindNewPassword];
    [self press:@"Create account"];
    [NSNotificationCenter.defaultCenter postNotificationName:LWSignUpSuccessNotification object:nil];
    [self runQueuedWork];
    let email = [NSString stringWithFormat:LWSettingsText(@"Your account is ready. To confirm your address, we have sent an email to %@."), @"new@example.org"];
    XCTAssertTrue([self reads:@"Welcome, %@!" with:@"frank"]);
    XCTAssertTrue([self reads:email]);
    XCTAssertTrue([self.stage.announcements.lastObject containsString:email], @"VoiceOver says it");

    [self press:@"Delete the account"];
    [self press:@"Cancel"];
    XCTAssertFalse([self reads:email], @"It was read");
}

- (void)testTheAccountShowsTheUsernameThatSigningInNeeds {
    self.users.address = @"frank@example.org";
    [self.view openSectionAtIndex:LWTestSectionAccount];
    NSString *(^note)(void) = ^{ return [NSString stringWithFormat:@"%@ %@", [NSString stringWithFormat:LWSettingsText(@"Your username is %@. You sign in with it."), @"frank"],
                                         LWSettingsText(@"Your subscriptions are the same on Mac and iPhone.")]; };
    XCTAssertTrue([self reads:@"Signed in as %@" with:@"frank@example.org"]);
    XCTAssertTrue([self reads:note()]);
    self.users.account.testName = nil;
    [NSNotificationCenter.defaultCenter postNotificationName:LWLogInSuccessNotification object:nil];
    [self runQueuedWork];
    XCTAssertTrue([self reads:LWSettingsText(@"Your subscriptions are the same on Mac and iPhone.")]);
}

- (void)testResettingThePassword {
    [self.view openSectionAtIndex:LWTestSectionAccount];
    [self press:@"Forgot password?"];
    [self type:@"who@example.org" into:LWInputKindEmail];
    self.users.error = [self parseError:kPFErrorUserWithEmailNotFound];
    [self press:@"Send link"];
    XCTAssertTrue([self reads:LWSettingsText(@"There is no account with this email address.")]);

    self.users.error = nil;
    [self press:@"Send link"];
    XCTAssertTrue([self reads:@"The email with the link is on its way to %@." with:@"who@example.org"]);
    [self press:@"Cancel"];
    [self viewOf:LWPillButton.class named:@"Sign in"];
}

- (void)testSigningOut {
    self.users.address = @"frank@example.org";
    [self.view openSectionAtIndex:LWTestSectionAccount];
    self.users.error = [self parseError:kPFErrorConnectionFailed];
    [self press:@"Sign out"];
    XCTAssertTrue([self reads:LWSettingsText(@"Playable cannot reach the server. Check your internet connection.")]);
    self.users.error = nil;
    [self press:@"Sign out"];
    [self viewOf:LWPillButton.class named:@"Sign in"];
}

- (void)testSigningOutFollowsTheMacEvenWhenTheServerFails {
    self.users.address = @"frank@example.org";
    [self.view openSectionAtIndex:LWTestSectionAccount];
    self.users.error = [self parseError:kPFErrorConnectionFailed];
    self.users.signsOutDespiteError = YES;
    [self press:@"Sign out"];
    [self viewOf:LWPillButton.class named:@"Sign in"];
    XCTAssertFalse([self reads:@"Signed in as %@" with:@"frank@example.org"]);
}

- (void)testADeletionGoesOnAfterTheSettingsClosed {
    @autoreleasepool {
        self.users.address = @"frank@example.org";
        [self.view openSectionAtIndex:LWTestSectionAccount];
        [self press:@"Delete the account"];
        [self type:@"secret" into:LWInputKindPassword];
        self.users.answersLate = YES;
        [self press:@"Delete for good"];
        self.view = nil;
        self.settings = nil;
    }
    let calls = @[@"login frank secret", @"delete"];
    self.users.late();
    XCTAssertEqualObjects(self.users.calls, calls);
    self.users.late();
    XCTAssertNil(self.users.address);
    XCTAssertEqualObjects(self.users.calls, calls);
}

- (void)testDeletingNeedsThePassword {
    self.users.address = @"frank@example.org";
    [self.view openSectionAtIndex:LWTestSectionAccount];
    [self press:@"Delete the account"];
    [self press:@"Delete for good"];
    XCTAssertTrue([self reads:LWSettingsText(@"Enter your password.")]);
    XCTAssertNil(self.users.calls);

    [self type:@"wrong" into:LWInputKindPassword];
    self.users.error = [self parseError:kPFErrorObjectNotFound];
    [self press:@"Delete for good"];
    XCTAssertTrue([self reads:LWSettingsText(@"The password is wrong.")]);
    XCTAssertFalse([self.users.calls containsObject:@"delete"]);

    self.users.error = nil;
    self.users.refusesDeletion = YES;
    [self press:@"Delete for good"];
    XCTAssertTrue([self reads:LWSettingsText(@"That did not work. Try again in a moment.")]);
    self.users.refusesDeletion = NO;
    [self press:@"Delete for good"];
    [self viewOf:LWPillButton.class named:@"Sign in"];
}

- (void)testALateAnswerBlocksEverythingAndShowsThatItWaits {
    [self.view openSectionAtIndex:LWTestSectionAccount];
    self.users.answersLate = YES;
    [self type:@"frank" into:LWInputKindUsername];
    [self type:@"secret" into:LWInputKindPassword];
    [self press:@"Sign in"];
    [self press:@"Sign in"];
    XCTAssertEqual(self.users.calls.count, 1);
    XCTAssertEqual([self viewsOf:NSProgressIndicator.class in:self.view.page].count, 0, @"Not before 400 ms");
    [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.6]];
    XCTAssertEqual([self viewsOf:NSProgressIndicator.class in:self.view.page].count, 1);
    self.users.late();
    XCTAssertTrue([self reads:@"Signed in as %@" with:@"frank@example.org"]);
}

- (void)testAnAccountThatChangesElsewhereIsShown {
    [self.view openSectionAtIndex:LWTestSectionAccount];
    self.users.address = @"frank@example.org";
    [NSNotificationCenter.defaultCenter postNotificationName:LWLogInSuccessNotification object:nil];
    [self runQueuedWork];
    XCTAssertTrue([self reads:@"Signed in as %@" with:@"frank@example.org"]);
}

// MARK: - Sections

- (void)testTheSectionStaysOpenForTheNextTime {
    [self.view openSectionAtIndex:LWTestSectionGeneral];
    XCTAssertEqual([self.settings makeView].openIndex, LWTestSectionGeneral);
}

- (void)testEverySectionKeepsItsSpineAndOnlyOneIsOpen {
    XCTAssertEqual(self.view.spines.count, 6);
    for (NSUInteger index = 0; index < 6; index++) {
        [self.view openSectionAtIndex:index];
        for (NSUInteger other = 0; other < 6; other++) XCTAssertEqual(self.view.spines[other].isHidden, other == index);
        XCTAssertEqualWithAccuracy(NSWidth(self.view.page.frame), 804 - 5 * LWSettingsSpineWidth, 0.01);
    }
}

- (void)testASecondSectionTakesOverWhilstTheFirstGlides {
    [self openStageWithSize:CGSizeMake(1480, 900) dark:NO];
    self.view.prefersNoMotion = NO;
    [self.view.spines[LWTestSectionGeneral] accessibilityPerformPress];
    XCTAssertGreaterThan(self.view.subviews[LWTestSectionListening].layer.animationKeys.count, 0);
    [self.view.spines[LWTestSectionAccount] accessibilityPerformPress];
    [self.stage wait:0.8];
    XCTAssertEqual(self.view.openIndex, LWTestSectionAccount);
    XCTAssertEqual([self viewsOf:LWSettingsPage.class in:self.view].count, 1, @"What closed is gone");
    XCTAssertEqual(self.stage.window.firstResponder, self.view.page.heading);
}

- (void)testAClickOnTheGroundKeepsTheSettingsOpen {
    [self openStageWithSize:CGSizeMake(1480, 900) dark:NO];
    let place = [self.view convertPoint:NSMakePoint(400, 780) toView:nil];
    [self.stage.window sendEvent:[NSEvent mouseEventWithType:NSEventTypeLeftMouseDown location:place modifierFlags:0 timestamp:0
        windowNumber:self.stage.window.windowNumber context:nil eventNumber:0 clickCount:1 pressure:1]];
    XCTAssertEqual(self.stage.shelf.state.openPage, LWShelfPageSettings);
}

- (void)pressKey:(unsigned short)code text:(NSString *)text flags:(NSEventModifierFlags)flags {
    [self.stage.window sendEvent:[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:flags timestamp:0
        windowNumber:self.stage.window.windowNumber context:nil characters:text charactersIgnoringModifiers:text isARepeat:NO keyCode:code]];
}

- (void)testTheTabulatorReachesEverySettingAndEverySection {
    [self openStageWithSize:CGSizeMake(1480, 900) dark:NO];
    let missing = [NSMutableSet<NSView *> new];
    let choices = [self viewsOf:LWChoiceControl.class in:self.view.page];
    XCTAssertEqual(choices.count, 3);
    [missing addObjectsFromArray:choices];
    [missing addObjectsFromArray:[self viewsOf:LWSwitchControl.class in:self.view.page]];
    for (NSView *spine in self.view.spines) if (!spine.isHidden) [missing addObject:spine];
    XCTAssertEqual(missing.count, 10);

    [self.stage.window makeFirstResponder:self.view.page.heading];
    for (NSUInteger i = 0; i < 80 && missing.count > 0; i++) {
        // AppKit answers the key itself only in the active window, and this one never becomes that.
        [self.stage.window selectNextKeyView:nil];
        for (NSView *view = (NSView *)self.stage.window.firstResponder; [view isKindOfClass:NSView.class]; view = view.superview) [missing removeObject:view];
    }
    XCTAssertEqualObjects(missing, NSSet.set);
}

- (void)testReduceMotionOpensASectionWithoutGliding {
    [self openStageWithSize:CGSizeMake(1480, 900) dark:NO];
    self.view.prefersNoMotion = YES;
    [self.view.spines[LWTestSectionGeneral] accessibilityPerformPress];
    for (NSView *view in self.view.subviews) XCTAssertEqual(view.layer.animationKeys.count, 0);
    XCTAssertEqual([self viewsOf:LWSettingsPage.class in:self.view].count, 1);
    XCTAssertEqual(self.stage.window.firstResponder, self.view.page.heading);
}

- (void)testVoiceOverHearsWhatEverySectionAndSettingIs {
    for (NSUInteger index = 0; index < 6; index++) {
        [self.view openSectionAtIndex:index];
        XCTAssertGreaterThan(self.view.page.heading.accessibilityLabel.length, 0);
        for (NSView *spine in self.view.spines) XCTAssertGreaterThan(spine.accessibilityLabel.length, 0);
        for (Class type in @[LWChoiceControl.class, LWSwitchControl.class, LWPillButton.class, NSTextView.class]) {
            for (NSView *control in [self viewsOf:type in:self.view.page]) XCTAssertGreaterThan(control.accessibilityLabel.length, 0, @"%@", control);
        }
        for (NSTextField *field in [self viewsOf:NSTextField.class in:self.view.page]) if (field.isEditable) XCTAssertGreaterThan(field.accessibilityLabel.length, 0);
    }
}

- (void)testTheKeyboardReachesEveryLinkOfTheStory {
    [self openStageWithSize:CGSizeMake(1480, 900) dark:NO];
    [self.view openSectionAtIndex:LWTestSectionAbout];
    [self.stage wait:0.8];
    let text = (NSTextView *)[self viewsOf:NSTextView.class in:self.view.page].firstObject;
    __block NSUInteger links = 0;
    [text.textStorage enumerateAttribute:NSLinkAttributeName inRange:NSMakeRange(0, text.textStorage.length) options:0
                              usingBlock:^(id link, NSRange range, BOOL *stop) { if (link) links++; }];
    XCTAssertGreaterThan(links, 1);
    [self.stage.window makeFirstResponder:text];
    for (NSUInteger i = 0; i < links; i++) {
        [self pressKey:kVK_Tab text:@"\t" flags:0];
        XCTAssertNotNil([text.textStorage attribute:NSLinkAttributeName atIndex:text.selectedRange.location effectiveRange:NULL]);
        XCTAssertGreaterThan(text.selectedRange.length, 0);
    }
    [self pressKey:kVK_Tab text:@"\t" flags:0];
    XCTAssertNotEqual(self.stage.window.firstResponder, text);
}

- (void)testEscapeClosesTheSettingsFromTheTextAboutPlayable {
    [self openStageWithSize:CGSizeMake(1480, 900) dark:NO];
    [self.view openSectionAtIndex:LWTestSectionAbout];
    [self.stage.window makeFirstResponder:[self viewsOf:NSTextView.class in:self.view.page].firstObject];
    [self pressKey:kVK_Escape text:@"\e" flags:0];
    XCTAssertEqual(self.stage.shelf.state.openPage, LWShelfPageNone);
}

- (void)testAboutReadsTheTextsOfTheOldWindow {
    [self.view openSectionAtIndex:LWTestSectionAbout];
    let page = (LWAboutPage *)self.view.page;
    let text = (NSTextView *)[self viewsOf:NSTextView.class in:page].firstObject;
    XCTAssertTrue([text.string hasPrefix:LWAboutTexts.story.firstObject.string]);
    page.part = LWAboutPartProjects;
    for (LWAboutEntry *entry in LWAboutTexts.projects) XCTAssertTrue([text.string containsString:entry.name]);
    page.part = LWAboutPartThanks;
    XCTAssertGreaterThan(LWAboutTexts.thanks.count, 1);
    for (LWAboutEntry *entry in LWAboutTexts.thanks) XCTAssertTrue([text.string containsString:entry.detail]);
}

- (void)testAboutReservesAllRights {
    let rights = @{@"de": @"Alle Rechte vorbehalten.", @"en": @"All rights reserved."};
    let spoken = NSBundle.mainBundle.preferredLocalizations.firstObject;
    for (NSString *language in rights) {
        [LWAppLanguage useLanguages:@[language] inBundle:NSBundle.mainBundle];
        let line = LWAboutTexts.copyright;
        [LWAppLanguage useLanguages:@[spoken] inBundle:NSBundle.mainBundle];
        XCTAssertTrue([line hasSuffix:rights[language]], @"%@", line);
        XCTAssertTrue([line containsString:@"Frank Gregor"]);
    }
}

// MARK: - For the eye

/// `TEST_RUNNER_SHELF_PICTURES=1 Scripts/run-tests.sh LWShelfSettingsTests/testPictures`
- (void)testPictures {
    XCTSkipUnless(NSProcessInfo.processInfo.environment[@"SHELF_PICTURES"], @"Only on request");
    let names = @[@"appearance", @"listening", @"announcements", @"general", @"account", @"about"];
    let spoken = NSBundle.mainBundle.preferredLocalizations.firstObject;
    for (NSString *language in @[@"de", @"en"]) for (NSValue *size in @[@(NSMakeSize(1080, 680)), @(NSMakeSize(1480, 900))]) for (NSNumber *isDark in @[@NO, @YES]) {
        [LWAppLanguage useLanguages:@[language] inBundle:NSBundle.mainBundle];
        self.users.address = nil;
        self.users.error = nil;
        self.system.isBlocked = NO;
        NSString *end = [NSString stringWithFormat:@"%@-%.0f-%@", language, size.sizeValue.width, isDark.boolValue ? @"dark" : @"light"];
        void (^keep)(NSString *) = ^(NSString *name) {
            [self.stage wait:0.8];
            [self.stage keep:[NSString stringWithFormat:@"settings-%@-%@", name, end]];
        };
        [self openStageWithSize:size.sizeValue dark:isDark.boolValue];
        for (NSUInteger index = 0; index < names.count; index++) {
            [self.view openSectionAtIndex:index];
            keep(names[index]);
            let last = [self viewsOf:LWSettingsRow.class in:self.view.page].lastObject;
            if (!last || NSContainsRect(last.visibleRect, last.bounds)) continue;
            [last scrollRectToVisible:last.bounds];
            keep([names[index] stringByAppendingString:@"-end"]);
        }
        ((LWAboutPage *)self.view.page).part = LWAboutPartProjects;
        keep(@"about-projects");
        ((LWAboutPage *)self.view.page).part = LWAboutPartThanks;
        keep(@"about-thanks");

        self.system.isBlocked = YES;
        [self.view openSectionAtIndex:LWTestSectionAnnouncements];
        keep(@"announcements-blocked");

        self.system.isBlocked = NO;
        [self.view openSectionAtIndex:LWTestSectionGeneral];
        [self openAnnouncementsFollowed:LWLiveAnnouncementWithSound other:LWLiveAnnouncementWithSound];
        keep(@"announcements-two-sounds");
        self.system.sounds = nil;

        [self.view openSectionAtIndex:LWTestSectionAccount];
        [self type:@"frank" into:LWInputKindUsername];
        [self type:@"secret" into:LWInputKindPassword];
        self.users.error = [self parseError:kPFErrorObjectNotFound];
        [self press:@"Sign in"];
        keep(@"account-wrong");
        [self press:@"Forgot password?"];
        keep(@"account-reset");
        [self press:@"Cancel"];
        [self press:@"Create account"];
        [self press:@"Create account"];
        keep(@"account-create-missing");
        self.users.error = nil;
        [self type:@"frank" into:LWInputKindUsername];
        [self type:@"frank@example.org" into:LWInputKindEmail];
        [self type:@"secret" into:LWInputKindNewPassword];
        [self press:@"Create account"];
        keep(@"account-welcome");

        self.users.address = @"frank@example.org";
        [self.view openSectionAtIndex:LWTestSectionGeneral];
        [self.view openSectionAtIndex:LWTestSectionAccount];
        keep(@"account-signed-in");
        [self press:@"Delete the account"];
        keep(@"account-delete");
        [self press:@"Cancel"];
        self.system.chosenFile = [NSURL fileURLWithPath:@"/abos.opml"];
        self.transfer.count = 128;
        self.transfer.sum = 300;
        [self press:@"Import subscriptions"];
        keep(@"account-importing");
        [self.transfer endWith:[self resultWithAdded:296 known:3 refused:@[@"Verschollen"]]];
        keep(@"account-imported");
    }
    [LWAppLanguage useLanguages:@[spoken] inBundle:NSBundle.mainBundle];
}

@end
