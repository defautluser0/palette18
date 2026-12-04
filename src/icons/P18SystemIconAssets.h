#import <UIKit/UIKit.h>
#import "P18IconRenderer.h"

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, P18SystemIconAssetAppearance) {
    P18SystemIconAssetAppearanceDark,
    P18SystemIconAssetAppearanceTintable,
};

typedef NS_ENUM(NSInteger, P18DestinationSurface) {
    P18DestinationShareGrid,
    P18DestinationShareTable,
    P18DestinationSettingsTable,
};

FOUNDATION_EXPORT BOOL P18IsSystemGraphicType(NSString *identifier);

/// Looks up extracted iOS 18 PNG renditions in the rootless support directory.
/// Bundle identifiers are validated before they are used as path components.
@interface P18SystemIconAssets : NSObject

+ (nullable UIImage *)imageForBundleIdentifier:(NSString *)bundleIdentifier
                                    appearance:(P18SystemIconAssetAppearance)appearance;

/// Selects an extracted rendition for the requested display gamut and layout
/// direction, falling back to the available base rendition when needed.
+ (nullable UIImage *)imageForBundleIdentifier:(NSString *)bundleIdentifier
                                    appearance:(P18SystemIconAssetAppearance)appearance
                                        traits:(nullable UITraitCollection *)traits;

/// Loads final IconServices artwork for a presentation size. Settings TableUI
/// resources use the cell's 29 pt descriptor, default shape and native border.
+ (nullable UIImage *)presentationIconForIdentifier:(NSString *)identifier
                                            surface:(P18DestinationSurface)surface
                                     referenceImage:(UIImage *)reference
                                              style:(P18IconImageStyle)style
                                          tintColor:(UIColor *)tintColor;

/// A pre-rendered light or dark iOS 18 TableUI rendition at the row's display scale.
+ (nullable UIImage *)settingsIconForType:(NSString *)identifier
                                    style:(P18IconImageStyle)style
                                    scale:(CGFloat)scale;

/// Prefers the exact source raster before falling back to the master artwork.
+ (nullable UIImage *)imageForBundleIdentifier:(NSString *)bundleIdentifier
                                    appearance:(P18SystemIconAssetAppearance)appearance
                                referenceImage:(nullable UIImage *)reference
                                        traits:(nullable UITraitCollection *)traits;

/// Returns the extracted iOS 18 Clock numeral mask selected by the live Clock's
/// ICU numbering-system identifier and the native icon's point size.
+ (nullable UIImage *)clockNumbersImageForReferenceImage:(UIImage *)reference
                                         numberingSystem:(nullable NSString *)numberingSystem;

@end

NS_ASSUME_NONNULL_END
