#import "P18HomeScreenTint.h"
#import "P18ColorUtility.h"
#import <math.h>

@implementation P18HomeScreenTint

+ (instancetype)defaultTint {
    return [[self alloc] initWithColor:UIColor.orangeColor];
}

- (instancetype)initWithHue:(CGFloat)hue
                 saturation:(CGFloat)saturation
                  luminance:(CGFloat)luminance {
    if ((self = [super init])) {
        _hue = isfinite(hue) ? hue - floor(hue) : 0.0;
        _hueVariation = P18HueVariationForHue(_hue);
        _saturationOverride = @(isfinite(saturation) ? MIN(1.0, MAX(0.0, saturation)) : 1.0);
        _luminance = isfinite(luminance) ? MIN(1.0, MAX(0.0, luminance)) : 0.375;
    }
    return self;
}

- (instancetype)initWithHueVariation:(CGFloat)hueVariation
                  saturationOverride:(NSNumber *)saturationOverride
                           luminance:(CGFloat)luminance {
    CGFloat variation = isfinite(hueVariation) ? MIN(1.0, MAX(-1.0, hueVariation)) : 0.0;
    UIColor *baseColor = P18TintBaseVariationColor(variation);
    return [self initWithHue:P18HueForColor(baseColor, UITraitCollection.currentTraitCollection)
                  saturation:saturationOverride ? saturationOverride.doubleValue : 1.0
                   luminance:luminance];
}

- (instancetype)initWithColor:(UIColor *)color {
    color = color ?: UIColor.orangeColor;
    UITraitCollection *traits = UITraitCollection.currentTraitCollection;
    return [self initWithHue:P18HueForColor(color, traits)
                  saturation:P18SaturationForColor(color, traits)
                   luminance:P18LuminanceForColor(color, traits)];
}

- (instancetype)initWithSampledColor:(UIColor *)color {
    UITraitCollection *traits = UITraitCollection.currentTraitCollection;
    return [self initWithHue:P18HueForColor(color, traits)
                  saturation:P18SaturationForColor(color, traits)
                   luminance:P18SampledTintLuminanceForColor(color, traits)];
}

- (UIColor *)baseVariationColor {
    UIColor *base = P18TintBaseVariationColor(self.hueVariation);
    UITraitCollection *traits = UITraitCollection.currentTraitCollection;
    return P18TintColorForHSL(P18HueForColor(base, traits), self.saturationOverride.doubleValue,
                              P18LuminanceForColor(base, traits));
}

- (UIColor *)color {
    return P18TintColorForHSL(self.hue, self.saturationOverride.doubleValue, self.luminance);
}

- (P18HomeScreenTint *)copyWithHueVariation:(CGFloat)hueVariation {
    return [[P18HomeScreenTint alloc] initWithHueVariation:hueVariation
                                        saturationOverride:self.saturationOverride
                                                 luminance:self.luminance];
}

- (P18HomeScreenTint *)copyWithSaturationOverride:(NSNumber *)saturationOverride {
    CGFloat saturation = saturationOverride
                             ? saturationOverride.doubleValue
                             : P18SaturationForColor(P18TintBaseVariationColor(self.hueVariation),
                                                     UITraitCollection.currentTraitCollection);
    return [[P18HomeScreenTint alloc] initWithHue:self.hue
                                       saturation:saturation
                                        luminance:self.luminance];
}

- (P18HomeScreenTint *)copyWithLuminance:(CGFloat)luminance {
    return [[P18HomeScreenTint alloc] initWithHue:self.hue
                                       saturation:self.saturationOverride.doubleValue
                                        luminance:luminance];
}

- (id)copyWithZone:(NSZone *)zone {
    (void)zone;
    return self;
}

@end
