#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, P18HomeScreenStyle) {
    P18HomeScreenStyleAutomatic = 0,
    P18HomeScreenStyleDark = 1,
    P18HomeScreenStyleLight = 2,
    P18HomeScreenStyleTinted = 3,
};

@class P18HomeScreenTint;

/// Immutable user-selected Home Screen options. Style resolution belongs to the controller.
@interface P18HomeScreenConfiguration : NSObject
@property (nonatomic, readonly, getter=isWallpaperDimmed) BOOL wallpaperDimmed;
@property (nonatomic, readonly) BOOL usesLargeIcons;
@property (nonatomic, readonly) P18HomeScreenStyle style;
@property (nonatomic, strong, readonly) P18HomeScreenTint *tint;
/// Convenience for callers that only need the currently rendered tint color.
@property (nonatomic, copy, readonly) UIColor *tintColor;

- (instancetype)initWithWallpaperDimmed:(BOOL)dimmed
                         usesLargeIcons:(BOOL)largeIcons
                                  style:(P18HomeScreenStyle)style
                                   tint:(P18HomeScreenTint *)tint NS_DESIGNATED_INITIALIZER;

- (instancetype)initWithWallpaperDimmed:(BOOL)dimmed
                         usesLargeIcons:(BOOL)largeIcons
                                  style:(P18HomeScreenStyle)style
                              tintColor:(UIColor *)tintColor;

/// Compatibility initializer; starts in Automatic style with a neutral white tint.
- (instancetype)initWithWallpaperDimmed:(BOOL)dimmed usesLargeIcons:(BOOL)largeIcons;
- (instancetype)init NS_UNAVAILABLE;
@end

NS_ASSUME_NONNULL_END
