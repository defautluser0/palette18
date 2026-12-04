#import "P18HomeScreenConfiguration.h"
#import "P18HomeScreenTint.h"

@implementation P18HomeScreenConfiguration

- (instancetype)initWithWallpaperDimmed:(BOOL)dimmed usesLargeIcons:(BOOL)largeIcons {
    return [self initWithWallpaperDimmed:dimmed
                          usesLargeIcons:largeIcons
                                   style:P18HomeScreenStyleAutomatic
                                    tint:P18HomeScreenTint.defaultTint];
}

- (instancetype)initWithWallpaperDimmed:(BOOL)dimmed
                         usesLargeIcons:(BOOL)largeIcons
                                  style:(P18HomeScreenStyle)style
                              tintColor:(UIColor *)tintColor {
    P18HomeScreenTint *tint = tintColor ? [[P18HomeScreenTint alloc] initWithColor:tintColor]
                                        : P18HomeScreenTint.defaultTint;
    return [self initWithWallpaperDimmed:dimmed usesLargeIcons:largeIcons style:style tint:tint];
}

- (instancetype)initWithWallpaperDimmed:(BOOL)dimmed
                         usesLargeIcons:(BOOL)largeIcons
                                  style:(P18HomeScreenStyle)style
                                   tint:(P18HomeScreenTint *)tint {
    if ((self = [super init])) {
        _wallpaperDimmed = dimmed;
        _usesLargeIcons = largeIcons;
        _style = style >= P18HomeScreenStyleAutomatic && style <= P18HomeScreenStyleTinted
                     ? style
                     : P18HomeScreenStyleAutomatic;
        _tint = tint ?: P18HomeScreenTint.defaultTint;
    }
    return self;
}

- (UIColor *)tintColor {
    return self.tint.color;
}

@end
