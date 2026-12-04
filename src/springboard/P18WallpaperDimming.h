#import <UIKit/UIKit.h>

@class PBUIPosterHomeViewController;

NS_ASSUME_NONNULL_BEGIN

/// Returns nil until SpringBoard has enough information to identify the wallpaper.
FOUNDATION_EXPORT NSString *_Nullable P18CurrentWallpaperIdentifier(void);
FOUNDATION_EXPORT void P18RegisterHomePoster(PBUIPosterHomeViewController *controller);
FOUNDATION_EXPORT void P18ApplyHomePosterDimming(PBUIPosterHomeViewController *controller,
                                                 BOOL dimmed, BOOL animated);
FOUNDATION_EXPORT void P18ApplyWallpaperDimming(BOOL dimmed, UIWindowScene *_Nullable scene,
                                                BOOL animated);
FOUNDATION_EXPORT UIColor *_Nullable P18SuggestedWallpaperTintColor(UIWindowScene *_Nullable scene);

NS_ASSUME_NONNULL_END
