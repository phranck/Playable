//
//  Created by Frank Gregor on 30/06/2017.
//  Copyright © 2017 LAYERED. All rights reserved.
//

#import "LWPreferencesAudio.h"
#import "LWNotificationSound.h"
#import "NSImage+Playable.h"

#import "NSUserDefaults+Playable.h"
#import "LWPlayer.h"

// What the play button beside the sound list shows. Drawn at the size a push button of this height
// carries a symbol at, so the button reads as one of the system's own.
static const CGFloat kPreviewSymbolPointSize = 12.0;

@interface LWPreferencesAudio ()
@property (nonatomic, strong) NSPopUpButton *volumePopup;
@property (nonatomic, strong) NSTextField *volumeDescriptionLabel;
@property (nonatomic, strong) NSButton *rememberAirPlayVolumeCheckbox;

// One pair per scope: how much is said, and what it sounds like.
@property (nonatomic, strong) NSPopUpButton *followedAnnouncementPopup;
@property (nonatomic, strong) NSPopUpButton *followedSoundPopup;
@property (nonatomic, strong) NSPopUpButton *otherAnnouncementPopup;
@property (nonatomic, strong) NSPopUpButton *otherSoundPopup;
@end

@implementation LWPreferencesAudio

- (instancetype)init {
    self = [super init];
    if (!self) return nil;

    self.preferencesId = LWPreferencesIdAudio;

    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];

    [self setupUI];
}

- (void)setupUI {
    let volumePopup = NSPopUpButton.new;
    volumePopup.translatesAutoresizingMaskIntoConstraints = NO;
    [volumePopup addItemsWithTitles:@[
        NSLocalizedString(@"Globally", @"Volume Level Selector Item"),
        NSLocalizedString(@"Per Podcast", @"Volume Level Selector Item")
    ]];
    volumePopup.target = self;
    volumePopup.action = @selector(volumePopupAction:);
    self.volumePopup = volumePopup;

    [self.settingsGrid addRowWithViews:@[
        [LWPreferencesBase settingsLabelWithString:NSLocalizedString(@"Save Volume Level", @"Volume Level Selector Label")],
        volumePopup
    ]];


    // The description sits under the popup rather than beside it, so the empty cell keeps it out of the
    // label column.
    let volumeDescriptionLabel = [LWPreferencesBase settingsDescriptionWithString:@""];
    self.volumeDescriptionLabel = volumeDescriptionLabel;

    [self.settingsGrid addRowWithViews:@[ NSGridCell.emptyContentView, volumeDescriptionLabel ]];

    let remember = [NSButton checkboxWithTitle:NSLocalizedString(@"Remember AirPlay speaker volumes", @"Prefs: AirPlay Volume")
                                      target:self action:@selector(rememberAirPlayVolumeAction:)];
    self.rememberAirPlayVolumeCheckbox = remember;
    [self.settingsGrid addRowWithViews:@[
        [LWPreferencesBase settingsLabelWithString:NSLocalizedString(@"AirPlay Speakers", @"Prefs: AirPlay Volume")],
        remember
    ]];
    [self.settingsGrid addRowWithViews:@[
        NSGridCell.emptyContentView,
        [LWPreferencesBase settingsDescriptionWithString:NSLocalizedString(@"Restore each speaker's last volume when reconnecting. Changes made while disconnected may be overwritten.", @"Prefs: AirPlay Volume")]
    ]];

    // What is chosen here is played by Playable itself, because macOS plays one alert sound for every
    // notification on the machine and ignores the sound that is asked for. That leaves the choice
    // silent whilst Playable is not running. Issue #16 holds what was measured, and on iOS the same
    // feature works as documented.
    [self addAnnouncementRowsForScope:LWLiveAnnouncementScopeFollowed];
    [self addAnnouncementRowsForScope:LWLiveAnnouncementScopeOther];

    [self updateUI];
}

// Two rows per scope: how much is said, and which sound says it. The list and the button that plays
// what is listed sit in one cell, because the grid gives a row one cell per column and those two
// belong to the same setting.
- (void)addAnnouncementRowsForScope:(LWLiveAnnouncementScope)scope {
    let followed = (scope == LWLiveAnnouncementScopeFollowed);

    let announcementPopup = NSPopUpButton.new;
    announcementPopup.translatesAutoresizingMaskIntoConstraints = NO;

    // Nothing at all is offered for the podcasts somebody does not follow only. The other
    // notification is sent by the backend and shown by the system before Playable is asked.
    if (!followed) {
        [announcementPopup addItemWithTitle:NSLocalizedString(@"Nothing", @"Prefs: Live Announcement")];
    }

    [announcementPopup addItemWithTitle:NSLocalizedString(@"A notification", @"Prefs: Live Announcement")];
    [announcementPopup addItemWithTitle:NSLocalizedString(@"A notification with a sound", @"Prefs: Live Announcement")];

    announcementPopup.target = self;
    announcementPopup.action = (followed ? @selector(followedAnnouncementAction:) : @selector(otherAnnouncementAction:));

    let soundPopup = NSPopUpButton.new;
    soundPopup.translatesAutoresizingMaskIntoConstraints = NO;

    for (LWNotificationSound *sound in LWNotificationSound.availableSounds) {
        [soundPopup addItemWithTitle:sound.name];
    }

    soundPopup.target = self;
    soundPopup.action = (followed ? @selector(followedSoundAction:) : @selector(otherSoundAction:));

    let previewButton = [NSButton buttonWithImage:self.previewSymbol
                                           target:self
                                           action:(followed ? @selector(previewFollowedSoundAction:) : @selector(previewOtherSoundAction:))];
    previewButton.translatesAutoresizingMaskIntoConstraints = NO;
    previewButton.bezelStyle = NSBezelStyleRounded;
    previewButton.toolTip = NSLocalizedString(@"Play the selected sound", @"Prefs: Notification Sound Preview");

    let soundRow = [NSStackView stackViewWithViews:@[ soundPopup, previewButton ]];
    soundRow.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    soundRow.alignment = NSLayoutAttributeCenterY;
    soundRow.spacing = kLWSettingsControlSpacing;

    if (followed) {
        self.followedAnnouncementPopup = announcementPopup;
        self.followedSoundPopup = soundPopup;
    }
    else {
        self.otherAnnouncementPopup = announcementPopup;
        self.otherSoundPopup = soundPopup;
    }

    let title = (followed
                 ? NSLocalizedString(@"Podcasts You Follow", @"Prefs: Live Announcement Label")
                 : NSLocalizedString(@"Every Other Podcast", @"Prefs: Live Announcement Label"));

    [self.settingsGrid addRowWithViews:@[ [LWPreferencesBase settingsLabelWithString:title], announcementPopup ]];

    [self.settingsGrid addRowWithViews:@[
        [LWPreferencesBase settingsLabelWithString:NSLocalizedString(@"Sound", @"Prefs: Notification Sound Selector Label")],
        soundRow
    ]];

    let description = (followed
                       ? NSLocalizedString(@"This is what you hear when a podcast you follow goes live.", @"Prefs: Live Announcement Description")
                       : NSLocalizedString(@"Playable can tell you when any other podcast goes live, with a sound of its own.", @"Prefs: Live Announcement Description"));

    [self.settingsGrid addRowWithViews:@[
        NSGridCell.emptyContentView,
        [LWPreferencesBase settingsDescriptionWithString:description]
    ]];
}

// A template image rather than one of the app's own coloured symbols, so the button greys out when it
// is disabled and inverts whilst it is held, as every other button in the settings does.
- (NSImage *)previewSymbol {
    let symbol = [NSImage imageWithSystemSymbolName:@"play.fill"
                           accessibilityDescription:NSLocalizedString(@"Play the selected sound", @"Prefs: Notification Sound Preview")];

    return [symbol imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPointSize:kPreviewSymbolPointSize
                                                                                                weight:NSFontWeightRegular]];
}

- (void)updateUI {
    let defaults = NSUserDefaults.standardUserDefaults;

    [self.volumePopup selectItemAtIndex:defaults.volumeLevelPersistenceBehaviour];
    self.volumeDescriptionLabel.stringValue = [self descriptionForVolumeLevelPersistenceBehaviour:defaults.volumeLevelPersistenceBehaviour];
    self.rememberAirPlayVolumeCheckbox.state = defaults.remembersAirPlaySpeakerVolume ? NSControlStateValueOn : NSControlStateValueOff;

    let followedAnnouncement = defaults.followedLiveAnnouncement;
    let otherAnnouncement = defaults.otherLiveAnnouncement;

    // The followed list leaves out Nothing, so its first item is the second announcement.
    [self.followedAnnouncementPopup selectItemAtIndex:followedAnnouncement - LWLiveAnnouncementSilent];
    [self.otherAnnouncementPopup selectItemAtIndex:otherAnnouncement];

    [self.followedSoundPopup selectItemAtIndex:[self indexOfSelectedSoundForScope:LWLiveAnnouncementScopeFollowed]];
    [self.otherSoundPopup selectItemAtIndex:[self indexOfSelectedSoundForScope:LWLiveAnnouncementScopeOther]];

    // A sound nothing will play is a choice with nothing behind it.
    self.followedSoundPopup.enabled = (followedAnnouncement == LWLiveAnnouncementWithSound);
    self.otherSoundPopup.enabled = (otherAnnouncement == LWLiveAnnouncementWithSound);
}

- (NSInteger)indexOfSelectedSoundForScope:(LWLiveAnnouncementScope)scope {
    return [LWNotificationSound.availableSounds indexOfObject:[LWNotificationSound selectedSoundForScope:scope]];
}

// MARK: - Actions

- (IBAction)volumePopupAction:(NSPopUpButton *)sender {
    NSUserDefaults.standardUserDefaults.volumeLevelPersistenceBehaviour = sender.indexOfSelectedItem;

    [self updateUI];
}

- (IBAction)rememberAirPlayVolumeAction:(NSButton *)sender {
    let enabled = sender.state == NSControlStateValueOn;
    NSUserDefaults.standardUserDefaults.remembersAirPlaySpeakerVolume = enabled;
    [LWPlayer.sharedInstance setRemembersAirPlaySpeakerVolume:enabled];
}

// Choosing one stores it straight away. There is no other moment at which this pane is finished with.
- (IBAction)followedAnnouncementAction:(NSPopUpButton *)sender {
    NSUserDefaults.standardUserDefaults.followedLiveAnnouncement = sender.indexOfSelectedItem + LWLiveAnnouncementSilent;

    [self updateUI];
}

- (IBAction)otherAnnouncementAction:(NSPopUpButton *)sender {
    NSUserDefaults.standardUserDefaults.otherLiveAnnouncement = sender.indexOfSelectedItem;

    [self updateUI];
}

- (IBAction)followedSoundAction:(NSPopUpButton *)sender {
    [LWNotificationSound setSelectedSound:LWNotificationSound.availableSounds[sender.indexOfSelectedItem]
                                 forScope:LWLiveAnnouncementScopeFollowed];
}

- (IBAction)otherSoundAction:(NSPopUpButton *)sender {
    [LWNotificationSound setSelectedSound:LWNotificationSound.availableSounds[sender.indexOfSelectedItem]
                                 forScope:LWLiveAnnouncementScopeOther];
}

- (IBAction)previewFollowedSoundAction:(NSButton *)sender {
    [LWNotificationSound.availableSounds[self.followedSoundPopup.indexOfSelectedItem] play];
}

- (IBAction)previewOtherSoundAction:(NSButton *)sender {
    [LWNotificationSound.availableSounds[self.otherSoundPopup.indexOfSelectedItem] play];
}

// MARK: - Helper

- (NSString *)descriptionForVolumeLevelPersistenceBehaviour:(LWPlayerVolumeLevelPersistenceBehaviour)behaviour {
    switch (behaviour) {
        case LWPlayerVolumeLevelPersistenceBehaviourGlobal:
            return NSLocalizedString(@"The current volume level will be saved globally for all channels.", @"Prefs: Volume Level Description");

        case LWPlayerVolumeLevelPersistenceBehaviourPerChannel:
            return NSLocalizedString(@"The current volume level of a streaming channel will be saved separately for this channel only.\n\nSwitching to another streaming channel adjusts the volume level automatically.", @"Prefs: Volume Level Description");
    }
}

// MARK: - LWPreferencesWindowControllerProtocol

- (NSString *)preferenceIdentifier  { return self.preferencesIdentifier; }
- (NSString *)preferenceTitle       { return NSLocalizedString(@"Audio", @"Preferences ViewController Title"); }

- (NSImage *)preferenceIcon {
    return [NSImage hierarchicalSymbolNamed:@"speaker.wave.2"
                                  pointSize:kLWToolbarSymbolPointSize
                                description:NSLocalizedString(@"Audio settings", @"Preferences toolbar symbol")];
}

@end
