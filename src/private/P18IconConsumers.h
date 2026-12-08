#import <UIKit/UIKit.h>

@interface PSSpecifier : NSObject
@property (nonatomic, readonly) NSString *identifier;
@property (nonatomic, readonly) id target;
@property (nonatomic, readonly) Class detailControllerClass;
- (void)setProperty:(id)value forKey:(NSString *)key;
- (id)propertyForKey:(NSString *)key;
@end

@interface PSTableCell : UITableViewCell
@property (nonatomic, readonly) PSSpecifier *specifier;
@property (nonatomic, readonly) UIImageView *iconImageView;
- (UIImage *)blankIcon;
- (NSString *)getLazyIconID;
- (UIImage *)getLazyIcon;
- (void)setIcon:(UIImage *)icon;
- (void)refreshCellContentsWithSpecifier:(PSSpecifier *)specifier;
@end

@interface PSMultilineTableCell : PSTableCell
@end

@interface STStorageTableCell : PSTableCell
- (UIImage *)icon;
@end

@interface STStorageAppCell : STStorageTableCell
@end

@interface UIActivity (P18NativeShareIconProvider)
+ (UIImage *)_activityImageForApplicationBundleIdentifier:(NSString *)bundleIdentifier;
+ (UIImage *)_activitySettingsImageForApplicationBundleIdentifier:(NSString *)bundleIdentifier;
@end

@interface UIActivityContentViewController : UIViewController
- (void)reloadContent;
@end

@interface UIAirDropActivity : UIActivity
- (UIImage *)_activityImage;
- (UIImage *)_activitySettingsImage;
@end

@interface UIApplicationExtensionActivity : UIActivity
@property (nonatomic, readonly) NSString *containingAppBundleIdentifier;
- (UIImage *)_activityImage;
- (UIImage *)_activitySettingsImage;
@end

@interface UIShareGroupActivityCell : UICollectionViewCell
- (UIImageView *)activityImageView;
- (void)setImage:(UIImage *)image;
@end

@interface _UIActivityUserDefaultsActivityCell : UITableViewCell
@property (nonatomic, readonly) UIImageView *activityImageView;
@end

@interface SFUIActivityImageProvider : NSObject
- (void)_handleIconImage:(id)image
        bundleIdentifier:(NSString *)bundleIdentifier
        activityCategory:(NSInteger)category
     contentSizeCategory:(id)contentSizeCategory
             placeholder:(BOOL)placeholder;
@end
