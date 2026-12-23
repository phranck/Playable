#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/// The part of `UIApplication` that knows and changes the icon. Tests supply their own.
@protocol LWAppIconHost <NSObject>
/// Name of the shown alternate icon, or `nil` for the primary icon.
@property (nonatomic, readonly, nullable) NSString *alternateIconName;
/**
 Asks iOS to show another icon. iOS confirms the change to the listener itself.
 @param name Name of a compiled alternate icon, or `nil` for the primary icon.
 @param completion Receives the reason if iOS refuses. It may arrive on any queue.
 */
- (void)setAlternateIconName:(nullable NSString *)name completionHandler:(nullable void (^)(NSError *_Nullable error))completion;
@end

/// UIKit already implements both members.
@interface UIApplication (LWAppIcon) <LWAppIconHost>
@end

/**
 One of the icons that the listener can choose for Playable.

 iOS remembers the choice. Playable stores no copy and always asks `alternateIconName`.
 */
@interface LWAppIcon : NSObject
/// All icons in display order. The primary icon comes first.
@property (class, nonatomic, readonly) NSArray<LWAppIcon *> *all;
/// The icon that iOS shows right now.
@property (class, nonatomic, readonly) LWAppIcon *current;
/// Name in the app bundle for `setAlternateIconName:completionHandler:`, `nil` for the primary icon.
@property (nonatomic, copy, readonly, nullable) NSString *alternateName;
/// Name in the current app language.
@property (nonatomic, copy, readonly) NSString *title;
/// Picture with rounded corners that adapts to light and dark surroundings.
@property (nonatomic, readonly, nullable) UIImage *image;
/**
 Finds the icon for a name reported by iOS.
 @param name An alternate icon name or `nil`.
 @return The matching icon, or the primary icon for `nil` and for a name this version does not contain.
 */
+ (LWAppIcon *)iconNamed:(nullable NSString *)name;
/**
 Loads the picture for a drawing that does not adapt by itself.
 @param traits Supplies the light or dark appearance.
 @return A picture with rounded corners, or `nil` if it is missing from the bundle.
 */
- (nullable UIImage *)imageForTraits:(nullable UITraitCollection *)traits;
@end

NS_ASSUME_NONNULL_END
