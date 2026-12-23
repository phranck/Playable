#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/// Names one activity section of the complete catalog and scrolls away with it.
@interface LWCatalogSectionHeading : UICollectionReusableView

/// Called by a tap on a heading that can collapse. The controller changes the section.
@property (nonatomic, copy, nullable) dispatch_block_t toggle;

/// The element VoiceOver reads and activates, or `nil` for a heading without a choice.
@property (nonatomic, readonly, nullable) UIButton *button;

/**
 Shows a section that always stays open.
 @param title Localized name of the section.
 @param period Localized time span below the title, or `nil` for a section without one.
 @param count Podcasts in the section.
 */
- (void)showTitle:(NSString *)title period:(nullable NSString *)period count:(NSUInteger)count;

/**
 Shows a section the listener can collapse.
 @param title Localized name of the section.
 @param period Localized time span below the title, or `nil` for a section without one.
 @param count Podcasts in the section, including those a collapsed section hides.
 @param expanded Direction of the arrow and the state VoiceOver announces.
 */
- (void)showTitle:(NSString *)title period:(nullable NSString *)period count:(NSUInteger)count expanded:(BOOL)expanded;

/// Dissolves into place while the covers below travel to another layout.
- (void)animateArrival;

/// Ends the dissolve when the layout changes again.
- (void)finishLayoutTransition;

/**
 Measures the same text a heading shows, which can wrap at large sizes.
 @param title Localized name of the section.
 @param period Localized time span below the title, or `nil`.
 @param count Podcasts in the section.
 @param collapsible Whether an arrow shares the line.
 @param width Width of the collection.
 @param traits Current content size category and legibility settings.
 @returns At least the height of a comfortable touch target.
 */
+ (CGFloat)heightForTitle:(NSString *)title period:(nullable NSString *)period count:(NSUInteger)count
              collapsible:(BOOL)collapsible width:(CGFloat)width traits:(UITraitCollection *)traits;

@end
NS_ASSUME_NONNULL_END
