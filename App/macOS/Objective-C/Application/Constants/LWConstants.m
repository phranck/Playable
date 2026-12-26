//
//  Created by Frank Gregor on 21/02/2017.
//  Copyright © 2017 LAYERED. All rights reserved.
//

#import "LWConstants.h"

NSString *const LWDidChangeApplicationPresenceNotification = @"LWDidChangeApplicationPresenceNotification";
NSString *const LWDidChangeDesaturationSettingNotification = @"LWDidChangeDesaturationSettingNotification";
NSString *const LWDidChangePlayerTintSettingNotification = @"LWDidChangePlayerTintSettingNotification";

NSString *const LWLocalNetworkSettingsAddress =
    @"x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_LocalNetwork";

NSString *const kLWListenersSymbolName = @"headphones.circle.fill";

CATransform3D LWScaleAboutCentre(NSSize size, CGFloat scale) {
    CATransform3D transform = CATransform3DMakeTranslation(size.width / 2, size.height / 2, 0.0);
    transform = CATransform3DScale(transform, scale, scale, 1.0);

    return CATransform3DTranslate(transform, -size.width / 2, -size.height / 2, 0.0);
}

// Player
NSString *const LWPlayerDidStartPlayingNotification       = @"LWPlayerDidStartPlayingNotification";
NSString *const LWPlayerDidChangedChannelNotification     = @"LWPlayerDidChangedChannelNotification";
NSString *const LWPlayerDidPausePlayingNotification       = @"LWPlayerDidPausePlayingNotification";
NSString *const LWPlayerDidStopPlayingNotification        = @"LWPlayerDidStopPlayingNotification";
NSString *const LWPlayerDidResumePlayingNotification      = @"LWPlayerDidResumePlayingNotification";
NSString *const LWPlayerErrorPlayingNotification          = @"LWPlayerErrorPlayingNotification";
NSString *const LWPlayerDidChangeAirPlayDestinationNotification = @"LWPlayerDidChangeAirPlayDestinationNotification";

// userInfo Dictionary Keys
NSString *const kUserInfoPlayingChannelKey                 = @"playingChannel";
NSString *const kUserInfoReplacedChannelKey                = @"replacedChannel";
