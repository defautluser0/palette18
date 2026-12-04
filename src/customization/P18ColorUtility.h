#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/// Native version-1 lower slider bound, including its legacy luminance conversion.
FOUNDATION_EXPORT CGFloat P18TintSliderMinimumLuminance(UIColor *baseVariationColor,
                                                        CGFloat styleLuminance,
                                                        UITraitCollection *traitCollection);
FOUNDATION_EXPORT CGFloat P18TintSliderMaximumLuminance(void);
FOUNDATION_EXPORT NSArray<UIColor *> *P18HueSliderColors(UITraitCollection *traitCollection);
FOUNDATION_EXPORT UIColor *P18TintBaseVariationColor(CGFloat hueVariation);
FOUNDATION_EXPORT CGFloat P18HueForColor(UIColor *color, UITraitCollection *traitCollection);
FOUNDATION_EXPORT CGFloat P18HueVariationForHue(CGFloat hue);
FOUNDATION_EXPORT UIColor *P18TintColorForHSL(CGFloat hue, CGFloat saturation, CGFloat luminance);
FOUNDATION_EXPORT CGFloat P18LuminanceForColor(UIColor *color, UITraitCollection *traitCollection);
FOUNDATION_EXPORT CGFloat P18SampledTintLuminanceForColor(UIColor *color,
                                                          UITraitCollection *traitCollection);
FOUNDATION_EXPORT CGFloat P18SaturationForColor(UIColor *color, UITraitCollection *traitCollection);

NS_ASSUME_NONNULL_END
