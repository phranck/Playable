#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/// The part of `UIApplication` that knows and changes the icon. Tests supply their own.
@protocol LWAppIconHost <NSObject>
/// Name of the shown alternate icon, or `nil` for the primary icon.
@property (nonatomic, copy, readonly, nullable) NSString *alternateIconName;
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

/// How the Home Screen draws every icon on this iPhone.
typedef struct {
    /// First iOS version with this look: 18, 26 or 27.
    NSInteger design;
    /// Width and height in points.
    CGFloat side;
    /// Radius of the continuous corners in points.
    CGFloat cornerRadius;
} LWAppIconLook;

/**
 Finds the look of the icons on the Home Screen.
 @param version Major version of iOS. Versions after the newest known look use that one.
 @param screen Size of the upright screen in points.
 @param scale Pixels per point.
 @return A look for which every icon has a picture.
 */
FOUNDATION_EXPORT LWAppIconLook LWAppIconLookMake(NSInteger version, CGSize screen, CGFloat scale);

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
/// The look of the icons on this iPhone.
@property (class, nonatomic, readonly) LWAppIconLook currentLook;
/**
 Light picture with the corners of this iOS version, 80 points wide, for places that show the icon larger.

 The Home Screen can show icons light, dark or tinted regardless of the iPhone's appearance, and an app cannot read
 this setting. All pictures therefore show the light icon.
 */
@property (nonatomic, readonly, nullable) UIImage *image;
/**
 Finds the icon for a name reported by iOS.
 @param name An alternate icon name or `nil`.
 @return The matching icon, or the primary icon for `nil` and for a name this version does not contain.
 */
+ (LWAppIcon *)iconNamed:(nullable NSString *)name;
/**
 Loads the light picture at the size of the Home Screen.
 @param look The look to show, usually `currentLook`.
 @return A picture with rounded corners, or `nil` if it is missing from the bundle.
 */
- (nullable UIImage *)imageForLook:(LWAppIconLook)look;
@end

NS_ASSUME_NONNULL_END
