#import <UIKit/UIKit.h>

@interface IFColor : NSObject
+ (CGColorSpaceRef)deviceRGBColorSpace;
- (instancetype)initWithRed:(CGFloat)red
                      green:(CGFloat)green
                       blue:(CGFloat)blue
                      alpha:(CGFloat)alpha;
@property (nonatomic, readonly) CGColorRef cgColor;
@end

@interface IFImage : NSObject
@property (nonatomic, readonly) CGImageRef cgImage;
@end

@interface IFGraphicsContext : NSObject
+ (instancetype)bitmapContextWithSize:(CGSize)size scale:(CGFloat)scale preset:(NSUInteger)preset;
- (void)clear;
@property (nonatomic, readonly) CGContextRef cgContext;
@property (nonatomic, readonly) IFImage *image;
@end
