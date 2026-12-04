#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Remembers a resolved wallpaper. During startup, reads the last confirmed profile key.
FOUNDATION_EXPORT NSString *_Nullable P18WallpaperProfileIdentifier(
    NSUserDefaults *defaults, NSString *_Nullable nativeIdentifier);

NS_ASSUME_NONNULL_END
