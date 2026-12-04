#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/// Persistent state for the tinted appearance, including hue when the rendered color is white.
@interface P18HomeScreenTint : NSObject <NSCopying>
@property (nonatomic, readonly) CGFloat hue;
@property (nonatomic, readonly) CGFloat hueVariation;
@property (nonatomic, copy, readonly, nullable) NSNumber *saturationOverride;
@property (nonatomic, readonly) CGFloat luminance;
@property (nonatomic, copy, readonly) UIColor *baseVariationColor;
@property (nonatomic, copy, readonly) UIColor *color;

+ (instancetype)defaultTint;
- (instancetype)initWithHueVariation:(CGFloat)hueVariation
                  saturationOverride:(nullable NSNumber *)saturationOverride
                           luminance:(CGFloat)luminance;
- (instancetype)initWithHue:(CGFloat)hue
                 saturation:(CGFloat)saturation
                  luminance:(CGFloat)luminance NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithColor:(UIColor *)color;
- (instancetype)initWithSampledColor:(UIColor *)color;
- (instancetype)init NS_UNAVAILABLE;

- (P18HomeScreenTint *)copyWithHueVariation:(CGFloat)hueVariation;
- (P18HomeScreenTint *)copyWithSaturationOverride:(nullable NSNumber *)saturationOverride;
- (P18HomeScreenTint *)copyWithLuminance:(CGFloat)luminance;
@end

NS_ASSUME_NONNULL_END
