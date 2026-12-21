//
//  Created by Frank Gregor on 15/03/2017.
//  Copyright © 2017 LAYERED. All rights reserved.
//

@class LWBaseButton;
@class LWPlayerAirPlayControl;
@class LWPlayerPlayPauseButton;
@class LWPlayerStopButton;
@class LWPlayerVolumeControl;

@class LWSpectrumView;

@interface LWPlayerView : NSView

@property (nonatomic, readonly) LWSpectrumView *spectrumView;
@property (nonatomic, readonly) LWBaseButton *exterminateButton;
@property (nonatomic, readonly) LWPlayerPlayPauseButton *playPauseButton;
@property (nonatomic, readonly) LWPlayerStopButton *stopButton;
@property (nonatomic, readonly) LWPlayerVolumeControl *volumeControl;
@property (nonatomic, readonly) LWPlayerAirPlayControl *airPlayControl;
@property (nonatomic, readonly) NSTextField *timeTextField;
@property (nonatomic, readonly) NSTextField *listenerTextField;

/**
 Shows or hides the analyser, and gives the title the room that leaves.

 Asked for here rather than by hiding the view, because how much room the title has follows from it.

 @param visible Whether the analyser is being shown.
 */
- (void)setSpectrumVisible:(BOOL)visible;

@end
