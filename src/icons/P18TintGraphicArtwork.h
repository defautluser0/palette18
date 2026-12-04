#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/// Interpolates matching black and white sRGB graphic-icon endpoints using
/// the RGB components of the selected tint while preserving their alpha.
FOUNDATION_EXPORT UIImage *_Nullable P18TintGraphicArtwork(UIImage *black, UIImage *white,
                                                           UIColor *color, CGFloat scale);

NS_ASSUME_NONNULL_END
