//
//  Created by Frank Gregor on 21.09.26.
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWPlayerVolumePopoverController.h"
#import "LWPlayerVolumeSlider.h"
#import "NSImage+Playable.h"

// The same size the speaker in the player row is drawn at, so the popover reads as that control
// opened rather than as a different one.
static const CGFloat kSignpostPointSize = 16.0;

// Measured at that point size: speaker.fill draws a 15 by 16 point image and speaker.wave.3.fill a
// 24 by 18 one, so each field holds the larger of the two dimensions it has to show.
static const CGFloat kSignpostWidth = 24.0;
static const CGFloat kSignpostHeight = 18.0;

static const CGFloat kSliderWidth = 150.0;
static const CGFloat kContentPadding = 14.0;
static const CGFloat kRowSpacing = 10.0;

@interface LWPlayerVolumePopoverController ()
@property (nonatomic, strong) NSImageView *quietSignpost;
@property (nonatomic, strong) NSImageView *loudSignpost;
@property (nonatomic, strong) LWPlayerVolumeSlider *slider;
@property (nonatomic, strong) NSTextField *levelLabel;
@end

@implementation LWPlayerVolumePopoverController

- (void)loadView {
    self.view = NSView.new;
    self.view.translatesAutoresizingMaskIntoConstraints = NO;

    [self setupSignposts];
    [self setupSlider];
    [self setupLevelLabel];
    [self setupConstraints];
}

- (void)viewWillAppear {
    [super viewWillAppear];

    // The popover is built once and shown many times, and the level may have moved in between,
    // through the menu bar or another window.
    self.slider.floatValue = self.volume;
    [self updateLevelLabel];
}

// MARK: - Custom Accessors

- (void)setVolume:(float)volume {
    [self setVolume:volume animated:NO];
}

- (void)setVolume:(float)volume animated:(BOOL)animated {
    _volume = volume;

    if (!self.isViewLoaded) return;

    if (animated) {
        // The slider's own animator, rather than a timer. The knob is the only thing that moves, and
        // AppKit interpolates a slider for nothing.
        [NSAnimationContext runAnimationGroup:^(NSAnimationContext *context) {
            context.duration = 0.42;
            context.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
            self.slider.animator.floatValue = volume;
        } completionHandler:nil];
    }
    else {
        self.slider.floatValue = volume;
    }

    [self updateLevelLabel];
}

// MARK: - Setup

- (void)setupSignposts {
    // Both are fixed. They mark the ends of the range, and a signpost that moved with the level would
    // be saying what the knob and the icon in the player row already say twice over.
    _quietSignpost = [self signpostWithSymbolNamed:@"speaker.fill"
                                       description:NSLocalizedString(@"Quiet", @"")];
    _loudSignpost = [self signpostWithSymbolNamed:@"speaker.wave.3.fill"
                                      description:NSLocalizedString(@"Loud", @"")];

    [self.view addSubview:_quietSignpost];
    [self.view addSubview:_loudSignpost];
}

- (NSImageView *)signpostWithSymbolNamed:(NSString *)symbolName description:(NSString *)description {
    let view = NSImageView.new;
    view.translatesAutoresizingMaskIntoConstraints = NO;
    view.imageScaling = NSImageScaleNone;
    view.image = [NSImage hierarchicalSymbolNamed:symbolName
                                        pointSize:kSignpostPointSize
                                            color:NSColor.secondaryLabelColor
                                      description:description];
    return view;
}

- (void)setupSlider {
    _slider = LWPlayerVolumeSlider.new;
    _slider.controlSize = NSControlSizeSmall;
    _slider.minValue = 0.0;
    _slider.maxValue = 1.0;

    @weakify(self);
    _slider.actionHandler = ^(LWPlayerVolumeSlider *slider) {
        @strongify(self);
        self->_volume = slider.floatValue;
        [self updateLevelLabel];

        if (self.volumeChangeHandler) {
            self.volumeChangeHandler(slider.floatValue);
        }
    };

    [self.view addSubview:_slider];
}

- (void)setupLevelLabel {
    _levelLabel = [NSTextField labelWithString:@""];
    _levelLabel.translatesAutoresizingMaskIntoConstraints = NO;
    _levelLabel.alignment = NSTextAlignmentCenter;
    _levelLabel.textColor = NSColor.secondaryLabelColor;
    _levelLabel.font = [NSFont monospacedDigitSystemFontOfSize:NSFont.smallSystemFontSize
                                                        weight:NSFontWeightRegular];
    [self.view addSubview:_levelLabel];
}

// Monospaced digits above, so the label keeps its width as the number changes and the popover does
// not breathe whilst the slider is dragged.
- (void)updateLevelLabel {
    self.levelLabel.stringValue = [NSString stringWithFormat:@"%.0f%%", roundf(self.volume * 100.0f)];
}

// MARK: - Auto Layout

- (void)setupConstraints {
    [NSLayoutConstraint activateConstraints:@[
        [self.quietSignpost.leftAnchor constraintEqualToAnchor:self.view.leftAnchor constant:kContentPadding],
        [self.quietSignpost.centerYAnchor constraintEqualToAnchor:self.slider.centerYAnchor],
        [self.quietSignpost.widthAnchor constraintEqualToConstant:kSignpostWidth],
        [self.quietSignpost.heightAnchor constraintEqualToConstant:kSignpostHeight],

        [self.slider.leftAnchor constraintEqualToAnchor:self.quietSignpost.rightAnchor constant:kRowSpacing],
        [self.slider.topAnchor constraintEqualToAnchor:self.view.topAnchor constant:kContentPadding],
        [self.slider.widthAnchor constraintEqualToConstant:kSliderWidth],

        [self.loudSignpost.leftAnchor constraintEqualToAnchor:self.slider.rightAnchor constant:kRowSpacing],
        [self.loudSignpost.rightAnchor constraintEqualToAnchor:self.view.rightAnchor constant:-kContentPadding],
        [self.loudSignpost.centerYAnchor constraintEqualToAnchor:self.slider.centerYAnchor],
        [self.loudSignpost.widthAnchor constraintEqualToConstant:kSignpostWidth],
        [self.loudSignpost.heightAnchor constraintEqualToConstant:kSignpostHeight],

        // Centred under the slider rather than under the whole popover, so it sits under what it
        // describes and not under the signposts as well.
        [self.levelLabel.centerXAnchor constraintEqualToAnchor:self.slider.centerXAnchor],
        [self.levelLabel.topAnchor constraintEqualToAnchor:self.slider.bottomAnchor constant:kRowSpacing],
        [self.levelLabel.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor constant:-kContentPadding],
    ]];
}

@end
