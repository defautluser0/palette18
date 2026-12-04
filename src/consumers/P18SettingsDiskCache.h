#import <UIKit/UIKit.h>

#import "../customization/P18PublishedAppearance.h"

NS_ASSUME_NONNULL_BEGIN

@interface P18SettingsCachedIcon : NSObject
@property (nonatomic, strong, readonly) UIImage *image;
@end

/// Persistent, provisional renditions for Settings app-icon rows.
@interface P18SettingsDiskCache : NSObject

+ (instancetype)sharedCache;

- (nullable P18SettingsCachedIcon *)entryForIdentifier:(NSString *)identifier
                                            appearance:(P18PublishedAppearance *)appearance
                                        referenceImage:(UIImage *)referenceImage
                                                traits:(UITraitCollection *)traits;

- (void)storeImage:(UIImage *)image
       sourceImage:(UIImage *)sourceImage
        identifier:(NSString *)identifier
        appearance:(P18PublishedAppearance *)appearance
            traits:(UITraitCollection *)traits;

/// Validates the in-memory source digest off the main thread. Completion is on main.
- (void)validateEntry:(P18SettingsCachedIcon *)entry
               source:(UIImage *)source
           completion:(void (^)(BOOL matches))completion;

@end

NS_ASSUME_NONNULL_END
