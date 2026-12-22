#import <UIKit/UIKit.h>
#import "LWAudioSettingsPreferences.h"

NS_ASSUME_NONNULL_BEGIN

/// Push destination for local volume storage and both notification audiences.
@interface LWAudioSettingsViewController : UIViewController
/**
 Creates the audio page and shares its preferences with the selection pages.
 @param defaults Local playback domain supplied by the presenting settings flow.
 @param preview Dedicated preview output or `nil` to omit preview actions.
 @returns A controller for an existing navigation stack. Opening it never starts audio.
 */
- (instancetype)initWithDefaults:(NSUserDefaults *)defaults preview:(nullable id<LWAudioSettingsPreview>)preview;
/// The programmatic page requires the installation's defaults.
- (instancetype)init NS_UNAVAILABLE;
/// Nib loading cannot supply the shared preferences.
- (instancetype)initWithNibName:(nullable NSString *)name bundle:(nullable NSBundle *)bundle NS_UNAVAILABLE;
/// Storyboards cannot supply the shared preferences.
- (nullable instancetype)initWithCoder:(NSCoder *)coder NS_UNAVAILABLE;
@end

NS_ASSUME_NONNULL_END
