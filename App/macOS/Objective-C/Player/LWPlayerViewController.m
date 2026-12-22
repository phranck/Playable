//
//  Created by Frank Gregor on 15/03/2017.
//  Copyright © 2017 LAYERED. All rights reserved.
//

#import "LWPlayerViewController.h"
#import "LWSpectrumView.h"
#import "LWPlayerView.h"
#import "LWPlayerView_Private.h"
#import "LWPlayer.h"
#import "LWPlayerPlayPauseButton.h"
#import "LWPlayerStopButton.h"
#import "LWPlayerVolumeControl.h"
#import "LWPlayerAirPlayControl.h"
#import "LWAirPlayReceiver.h"
#import "LWAirPlayOutput.h"
#import "LWChannel.h"

#import "NSAppearance+Podlive.h"
#import "NSSlider+Podlive.h"
#import "NSString+Tools.h"
#import "NSUserDefaults+Podlive.h"


@interface LWPlayerViewController () <LWPlayerDelegate>
@property (nullable, nonatomic, strong) id spectrumWatcherToken;
@property (nonatomic, readonly) LWPlayerView *contentView;
@property (nonatomic, strong) LWPlayer *player;
@property (nonatomic, strong) NSArray *notificationObservers;
@end

@implementation LWPlayerViewController

- (void)loadView {
    self.view = LWPlayerView.new;
}

- (void)dealloc {
    // One watcher fewer, and with nobody watching at all nothing is measured.
    if (self.spectrumWatcherToken) {
        [self.player removeSpectrumWatcher:self.spectrumWatcherToken];
        self.spectrumWatcherToken = nil;
    }

    let nc = NSNotificationCenter.defaultCenter;
    [nc removeObserver:self];

    // Block observers are keyed by their token rather than by the observing object, so the call
    // above leaves them registered.
    for (id observer in self.notificationObservers) {
        [nc removeObserver:observer];
    }
}

- (void)viewDidLoad {
    self.player = LWPlayer.sharedInstance;

    [self setupUI];
    [self setupNotifications];
    [self takeUpWhateverIsPlaying];

    [super viewDidLoad];
}

- (void)viewWillAppear {
    [super viewWillAppear];

}

- (void)setupUI {
    let defaults = NSUserDefaults.standardUserDefaults;
    self.player.delegate = self;
    [self installSpectrumHandler];

    @weakify(self);

    self.contentView.exterminateButton.state = self.player.exterminateEnabled;
    self.contentView.exterminateButton.actionHandler = ^(__kindof LWBaseButton *actionButton) {
        @strongify(self);
        self.player.exterminateEnabled = !self.player.exterminateEnabled;
        actionButton.state = self.player.exterminateEnabled;
        NSAccessibilityPostNotification(actionButton, NSAccessibilityValueChangedNotification);
    };

    self.contentView.playPauseButton.actionHandler = ^(__kindof LWBaseButton *actionButton) {
        @strongify(self);
        [self.player togglePlayback];
    };


    self.contentView.stopButton.actionHandler = ^(__kindof LWBaseButton *actionButton) {
        @strongify(self);
        [self.player stop];
    };


    // A player already playing keeps the level it is at, because a bar built whilst a podcast is running
    // is a window being opened rather than a podcast being started. Only a player with nothing on takes
    // the stored level.
    if (!self.player.currentChannel) {
        self.player.localVolume = defaults.playerVolume;
    }

    // A speaker chosen before this bar existed is already in force, so the button takes its state from
    // the player rather than starting at the Mac and waiting to be told.
    self.contentView.airPlayControl.chosenReceivers = self.player.airPlayReceivers;
    self.contentView.airPlayControl.speakerVolumes = self.player.airPlaySpeakerVolumes;
    self.contentView.airPlayControl.groupVolume = self.player.airPlayGroupVolume;
    self.contentView.airPlayControl.receiversChangeHandler = ^(NSArray<LWAirPlayReceiver *> *receivers) {
        @strongify(self);
        [self.player setAirPlayReceivers:receivers completionHandler:^(NSError *error) {
            @strongify(self);
            self.contentView.airPlayControl.chosenReceivers = self.player.airPlayReceivers;
            if (!error) return;

            LWLogError(@"the AirPlay group would not take the audio: %@",
                       error.userInfo[NSDebugDescriptionErrorKey]);

            [self showAirPlayError:error requestedReceivers:receivers];
        }];
    };
    self.contentView.airPlayControl.volumeChangeHandler = ^(NSString *identifier, float volume, void (^completion)(NSError *)) {
        @strongify(self);
        [self.player setAirPlayVolume:volume forReceiverIdentifier:identifier completionHandler:^(NSError *error) {
            if (error) {
                LWLogError(@"the AirPlay volume could not be changed: %@", error.localizedDescription);
            }
            completion(error);
        }];
    };

    self.contentView.volumeControl.volume = self.player.volume;
    self.contentView.volumeControl.volumeChangeHandler = ^(float volume) {
        @strongify(self);
        self.player.volume = volume;

        if (self.player.airPlayReceivers.count > 0) return;

        switch (defaults.volumeLevelPersistenceBehaviour) {
            case LWPlayerVolumeLevelPersistenceBehaviourGlobal:
                defaults.playerVolume = volume;
                break;
            case LWPlayerVolumeLevelPersistenceBehaviourPerChannel:
                [defaults setPlayerVolume:volume forChannelId:self.contentView.channel.channelId];
                break;
        }
    };
}

/**
 Says why the speakers did not change, in the words the iPhone uses for the same failure.
 @param error What the player reported.
 @param requested The speakers that were asked for. The one that differs from those now playing failed.
 */
- (void)showAirPlayError:(NSError *)error requestedReceivers:(NSArray<LWAirPlayReceiver *> *)requested {
    // Going back to this Mac whilst a speaker is still connecting ends the attempt on purpose.
    if (error.code == LWAirPlayOutputErrorSessionEnded || !self.view.window) return;

    NSString *message = nil;
    for (LWAirPlayReceiver *receiver in requested) {
        if ([self.player.airPlayReceivers containsObject:receiver]) continue;
        message = error.code == LWAirPlayOutputErrorPairingRefused ? receiver.refusalMessage : receiver.connectionFailureMessage;
        break;
    }
    if (!message) {
        for (LWAirPlayReceiver *receiver in self.player.airPlayReceivers) {
            if ([requested containsObject:receiver]) continue;
            message = receiver.removalFailureMessage;
            break;
        }
    }
    if (!message) return;

    let alert = NSAlert.new;
    alert.messageText = NSLocalizedString(@"AirPlay", @"AirPlay error");
    alert.informativeText = message;
    [alert beginSheetModalForWindow:self.view.window completionHandler:nil];
}

// What is playing is asked for rather than waited for. A bar built after a podcast was started from the
// menu bar hears nothing about it, because the notification that puts a podcast on the bar was sent
// before this controller existed.
- (void)takeUpWhateverIsPlaying {
    let channel = self.player.currentChannel;
    if (!channel) {
        return;
    }

    self.contentView.channel = channel;

    let sounding = (self.player.status == LWPlayerStatusPlaying || self.player.status == LWPlayerStatusWaiting);
    self.contentView.playPauseButton.state = (sounding ? NSControlStateValueOn : NSControlStateValueOff);
}

- (void)setupNotifications {
    let notificationCenter = NSNotificationCenter.defaultCenter;
    let mainQueue          = NSOperationQueue.mainQueue;

    @weakify(self);
    let notificationHandler = ^(NSNotification *note) {
        @strongify(self);

        let newChannel = (LWChannel *)note.userInfo[kUserInfoPlayingChannelKey];
        let defaults   = NSUserDefaults.standardUserDefaults;

        switch (defaults.volumeLevelPersistenceBehaviour) {
            case LWPlayerVolumeLevelPersistenceBehaviourGlobal: {
                self.contentView.channel = newChannel;
                break;
            }
            case LWPlayerVolumeLevelPersistenceBehaviourPerChannel: {
                let previousChannel = self.contentView.channel;

                self.contentView.channel = newChannel;

                let newPlayerVolume = [defaults playerVolumeForChannelId:newChannel.channelId];
                let previousPlayerVolume = (previousChannel ? [defaults playerVolumeForChannelId:previousChannel.channelId] : kDefaultPlayerVolume);
                if (self.player.airPlayReceivers.count == 0) {
                    self.player.localVolume = previousPlayerVolume;
                    self.contentView.volumeControl.volume = previousPlayerVolume;

                    // The control travels to the new level itself, because the speaker changes in four
                    // steps rather than continuously and an animator cannot interpolate that.
                    [self.contentView.volumeControl setVolume:newPlayerVolume animated:YES];
                }
                self.player.localVolume = newPlayerVolume;
                break;
            }
        }
    };

    let spectrumSettingHandler = ^(NSNotification *note) {
        @strongify(self);
        [self installSpectrumHandler];
    };

    // A speaker that ends the session moves the audio home without anybody having asked, so the button
    // follows the player rather than only the other way round.
    let airPlayDestinationHandler = ^(NSNotification *note) {
        @strongify(self);
        self.contentView.airPlayControl.chosenReceivers = self.player.airPlayReceivers;
    };

    let airPlayVolumeHandler = ^(NSNotification *note) {
        @strongify(self);
        self.contentView.airPlayControl.speakerVolumes = self.player.airPlaySpeakerVolumes;
        self.contentView.airPlayControl.groupVolume = self.player.airPlayGroupVolume;
        self.contentView.volumeControl.volume = self.player.volume;
    };

    self.notificationObservers = @[
        [notificationCenter addObserverForName:LWPlayerDidStartPlayingNotification object:nil queue:mainQueue usingBlock:notificationHandler],
        [notificationCenter addObserverForName:LWPlayerDidChangedChannelNotification object:nil queue:mainQueue usingBlock:notificationHandler],
        [notificationCenter addObserverForName:LWDidChangeSpectrumSettingNotification object:nil queue:mainQueue usingBlock:spectrumSettingHandler],
        [notificationCenter addObserverForName:LWPlayerDidChangeAirPlayDestinationNotification object:nil queue:mainQueue usingBlock:airPlayDestinationHandler],
        [notificationCenter addObserverForName:LWPlayerDidChangeAirPlayVolumeNotification object:nil queue:mainQueue usingBlock:airPlayVolumeHandler],
    ];
}

// MARK: - Custom Accessors

- (LWPlayerView *)contentView {
    return (LWPlayerView *)self.view;
}

// The bars are fed only whilst this controller exists, which is whilst something is playing, and only
// whilst somebody wants to see them. The handler is what switches the analysis on, so a strip nobody has
// asked for costs nothing at all rather than being measured and then hidden.
- (void)installSpectrumHandler {
    if (self.spectrumWatcherToken) {
        [self.player removeSpectrumWatcher:self.spectrumWatcherToken];
        self.spectrumWatcherToken = nil;
    }

    if (!NSUserDefaults.standardUserDefaults.showsSpectrumAnalyzer) {
        [self.contentView setSpectrumVisible:NO];
        self.contentView.spectrumView.bands = @[];
        return;
    }

    [self.contentView setSpectrumVisible:YES];

    @weakify(self);
    self.spectrumWatcherToken = [self.player addSpectrumWatcher:^(NSArray<NSNumber *> *bands) {
        @strongify(self);
        self.contentView.spectrumView.bands = bands;
    }];
}

// MARK: - LWPlayerDelegate

- (void)playerCurrentPlayingTime:(NSTimeInterval)playingTime {
    self.contentView.timeTextField.stringValue = [NSString stringFromTimeInterval:playingTime];
}

// Nothing arrives any more, which for a live stream is the end of it. The player goes away rather than
// sitting there with a clock that has stopped.
- (void)playerDidFailWithError:(nullable NSError *)error {
    LWLogError(@"the stream stopped arriving: %@", error.localizedDescription);

    [self.player stop];
}

@end
