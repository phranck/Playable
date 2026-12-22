#import <UIKit/UIKit.h>
#import "LWAudioSettingsPreferences.h"

NS_ASSUME_NONNULL_BEGIN

/// The two lists share a checkmark and save the choice immediately.
typedef NS_ENUM(NSInteger, LWAudioSelection) {
    /// A scope has two or three supported announcement modes.
    LWAudioSelectionMode,
    /// The tone list also offers an independent preview action when available.
    LWAudioSelectionSound
};

/// One pushed list for one audience. Only the back button leaves the page.
@interface LWSoundSelectionViewController : UIViewController
/**
 Shares the audio page's storage and preview lifetime.
 @param preferences The presenting page's settings.
 @param scope Audience whose stored value is checked.
 @param selection Which list to show. Sound selection requires an audible mode.
 @returns A list that saves each tap and keeps the selected item visible.
 */
- (instancetype)initWithPreferences:(LWAudioSettingsPreferences *)preferences scope:(LWAudioScope)scope selection:(LWAudioSelection)selection;
/// Every list needs an audience and a store.
- (instancetype)init NS_UNAVAILABLE;
/// The dependencies come from the audio page.
- (instancetype)initWithNibName:(nullable NSString *)name bundle:(nullable NSBundle *)bundle NS_UNAVAILABLE;
/// The list uses programmatic controls.
- (nullable instancetype)initWithCoder:(NSCoder *)coder NS_UNAVAILABLE;
@end

/**
 Looks up copy in the audio class bundle, including in the offline test target.
 @param key English source text in `AudioSettings.xcstrings`.
 @returns Localized text with the English key as fallback.
 */
FOUNDATION_EXPORT NSString *LWAudioText(NSString *key);
/**
 Keeps each mode name identical on the audio and selection pages.
 @param mode Supported announcement choice.
 @returns The localized notification description.
 */
FOUNDATION_EXPORT NSString *LWAudioModeTitle(LWAudioAnnouncement mode);
/**
 Installs a vertically scrolling page with the same safe area insets for all lists.
 @param view Root view of the destination.
 @param top Space below the navigation bar in points.
 @returns The vertical stack for the page's groups.
 */
FOUNDATION_EXPORT UIStackView *LWAudioPage(UIView *view, CGFloat top);
/**
 Groups controls on an adaptive background with inset separators.
 @param rows Ordered actions, each optionally accompanied by a preview.
 @returns A group which grows with the rows' text.
 */
FOUNDATION_EXPORT UIStackView *LWAudioGroup(NSArray<UIView *> *rows);
/**
 Provides a hierarchical symbol for both appearances.
 @param name SF Symbol identifier.
 @param color Semantic foreground color.
 @param style Dynamic Type style matching the adjacent text.
 @returns A symbol ready for an image view or button.
 */
FOUNDATION_EXPORT UIImage *LWAudioSymbol(NSString *name, UIColor *color, UIFontTextStyle style);
/**
 Makes the entire row except the optional preview a single accessible button.
 @param content Noninteractive labels and symbols, in reading order.
 @param height Minimum row height in points. Multiline text can increase it.
 @param action Performs navigation or saves the choice.
 @returns A control whose caller supplies the spoken label and value.
 */
FOUNDATION_EXPORT UIButton *LWAudioButton(NSArray<UIView *> *content, CGFloat height, UIAction *action);
/**
 Adds a separate preview beside a selection or navigation action when an output exists.
 @param button Selection control which can be disabled independently.
 @param preferences Owner of the injected preview output.
 @param sound Tone to audition without selecting it.
 @param compact Use the smaller symbol in the tone list.
 @returns A row with separate accessibility targets, or the original button without an output.
 */
FOUNDATION_EXPORT UIView *LWAudioPreviewRow(UIButton *button, LWAudioSettingsPreferences *preferences, LWAudioSettingsSound *sound, BOOL compact);

NS_ASSUME_NONNULL_END
