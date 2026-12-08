#import <UIKit/UIKit.h>
#import "P18SystemIconAssets.h"

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, P18NativeIconFormat) {
    P18NativeIconFormatTable,
    P18NativeIconFormatHomeScreen,
};

@interface P18ApplicationIconAssets : NSObject
+ (BOOL)hasAlternateIconForBundleIdentifier:(NSString *)identifier;
+ (nullable UIImage *)unmaskedHomeScreenArtworkForBundleIdentifier:(NSString *)identifier;
+ (nullable UIImage *)unmaskedIconForBundleIdentifier:(NSString *)identifier
                                               format:(P18NativeIconFormat)format
                                       referenceImage:(UIImage *)reference;
+ (nullable UIImage *)unmaskedIconForGraphicType:(NSString *)type
                                          format:(P18NativeIconFormat)format
                                  referenceImage:(UIImage *)reference;
// Returns only an explicitly matching rendition, never CoreUI's light fallback.
// Catalog lookup and image decoding may perform I/O; call off the main thread.
+ (nullable UIImage *)imageForBundleIdentifier:(NSString *)identifier
                                    appearance:(P18SystemIconAssetAppearance)appearance
                                referenceImage:(UIImage *)reference
                                        traits:(UITraitCollection *)traits;
@end

NS_ASSUME_NONNULL_END
