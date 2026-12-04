#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>

NS_ASSUME_NONNULL_BEGIN

/// Returns a retained sRGB foreground image, or NULL when native segmentation
/// declines the source. Dark output contains colored premultiplied foreground;
/// Tinted output contains white foreground with the generated coverage in alpha.
FOUNDATION_EXPORT CGImageRef _Nullable P18CreateSegmentedIconImage(CGImageRef source,
                                                                   BOOL dark) CF_RETURNS_RETAINED;

NS_ASSUME_NONNULL_END
