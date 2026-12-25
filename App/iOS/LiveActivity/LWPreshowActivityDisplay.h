#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/// Position on the preshow card.
typedef NS_ENUM(NSInteger, LWPreshowStep) {
    LWPreshowStepPreshow,
    LWPreshowStepLive,
    LWPreshowStepPostshow
};

/// One translated snapshot of a favorite. Two snapshots with the same values are equal and need no update.
@interface LWPreshowContent : NSObject
/// Registration under which the card was started.
@property (nonatomic, copy) NSString *podcast;
/// Name of the podcast.
@property (nonatomic, copy) NSString *title;
/// Creator, shown while `since` is unknown.
@property (nonatomic, copy, nullable) NSString *detail;
/// Names of the three steps in the order of `LWPreshowStep`.
@property (nonatomic, copy) NSArray<NSString *> *steps;
/// Current step.
@property (nonatomic) LWPreshowStep step;
/// Fill of the current step.
@property (nonatomic, strong, nullable) UIColor *stepColor;
/// Start of the current step, `nil` unless the app saw it happen.
@property (nonatomic, strong, nullable) NSDate *since;
/// Sentence with `%@` in place of the time since `since`.
@property (nonatomic, copy) NSString *sinceFormat;
/// Language and region of the texts.
@property (nonatomic, copy) NSString *locale;
/// Step together with the time of its last confirmation.
@property (nonatomic, copy) NSString *lastKnown;
/// File name of the cover in the shared folder.
@property (nonatomic, copy, nullable) NSString *cover;
/// Name of the button.
@property (nonatomic, copy) NSString *listenTitle;
/// From then on the card shows `lastKnown` and no current step.
@property (nonatomic, strong) NSDate *staleDate;
@end

/**
 Receives a tap on Listen Live.
 @param podcast Registration of the card.
 @param completion Call once, as soon as the listener can see or hear the result. The system may suspend the app then.
 */
typedef void (^LWPreshowListenHandler)(NSString *podcast, dispatch_block_t completion);

/// Shows at most one preshow card. Tests record the calls instead of reaching the system.
NS_SWIFT_UI_ACTOR
@protocol LWPreshowActivityDisplay <NSObject>
/// Registration of the visible card, which an earlier launch may have started. `nil` without a card.
@property (nonatomic, copy, readonly, nullable) NSString *podcast;
/// Called on the main thread for every tap.
@property (nonatomic, copy, nullable) LWPreshowListenHandler listenHandler;
/// Called on the main thread after the listener swiped the card away or the system ended it.
@property (nonatomic, copy, nullable) void (^dismissHandler)(NSString *podcast);
/**
 Starts the card or updates the visible one. A snapshot of another podcast replaces the card.
 @param content Complete snapshot. Without a cover, a visible card of the same podcast keeps the one it has.
 @returns `NO` if the system allows no card right now, for example because the app is in the background.
 */
- (BOOL)showContent:(LWPreshowContent *)content;
/**
 Shows the result of a tap on the visible card, whatever else it shows.
 @param notice Translated text.
 @param waiting `YES` hides the button. The notice then expires by itself, in case the app is terminated.
 */
- (void)showNotice:(NSString *)notice waiting:(BOOL)waiting;
/**
 Ends the card. It stays on the lock screen for a moment without a button.
 @param notice Translated reason.
 */
- (void)endWithNotice:(NSString *)notice;
/// Removes the card at once. Safe to repeat.
- (void)hide;
@end

NS_ASSUME_NONNULL_END
