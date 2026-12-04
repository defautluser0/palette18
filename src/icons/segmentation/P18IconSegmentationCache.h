#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

// The key covers the normalized source pixels consumed by the segmenter.
FOUNDATION_EXPORT NSString *_Nullable P18IconSegmentationCacheKey(NSData *pixels, NSUInteger side,
                                                                  BOOL dark);

// Empty data records a deterministic segmentation rejection.
FOUNDATION_EXPORT NSData *_Nullable P18CachedIconSegmentation(NSString *key, NSUInteger byteCount);
FOUNDATION_EXPORT void P18CacheIconSegmentation(NSString *key, NSData *result);

NS_ASSUME_NONNULL_END
