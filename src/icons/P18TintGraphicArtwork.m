#import "P18TintGraphicArtwork.h"

#import <CoreGraphics/CoreGraphics.h>
#import <math.h>

UIImage *P18TintGraphicArtwork(UIImage *black, UIImage *white, UIColor *color, CGFloat scale) {
    if (!black.CGImage || !white.CGImage)
        return nil;
    size_t width = CGImageGetWidth(black.CGImage), height = CGImageGetHeight(black.CGImage);
    if (!width || !height || width > 1024 || height > 1024 ||
        CGImageGetWidth(white.CGImage) != width || CGImageGetHeight(white.CGImage) != height)
        return nil;

    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    if (!space)
        return nil;
    CGColorRef matched = CGColorCreateCopyByMatchingToColorSpace(
        space, kCGRenderingIntentRelativeColorimetric, color.CGColor, NULL);
    if (!matched) {
        CGColorSpaceRelease(space);
        return nil;
    }
    const CGFloat *components = CGColorGetComponents(matched);
    CGFloat tint[] = {components[0], components[1], components[2]};
    CGColorRelease(matched);
    size_t row = width * 4;
    CGBitmapInfo info = kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big;
    CGContextRef lower = CGBitmapContextCreate(NULL, width, height, 8, row, space, info);
    CGContextRef upper = CGBitmapContextCreate(NULL, width, height, 8, row, space, info);
    CGColorSpaceRelease(space);
    if (!lower || !upper) {
        if (lower)
            CGContextRelease(lower);
        if (upper)
            CGContextRelease(upper);
        return nil;
    }

    CGRect bounds = CGRectMake(0, 0, width, height);
    CGContextDrawImage(lower, bounds, black.CGImage);
    CGContextDrawImage(upper, bounds, white.CGImage);
    uint8_t *base = CGBitmapContextGetData(lower);
    const uint8_t *limit = CGBitmapContextGetData(upper);
    // The native graphic palette interpolates the premultiplied sRGB endpoints.
    for (size_t pixel = 0; pixel < height * row; pixel += 4) {
        for (size_t channel = 0; channel < 3; channel++) {
            size_t index = pixel + channel;
            CGFloat fraction = MAX(0.0, MIN(1.0, tint[channel]));
            base[index] = (uint8_t)lround(base[index] + (limit[index] - base[index]) * fraction);
        }
    }
    CGImageRef result = CGBitmapContextCreateImage(lower);
    CGContextRelease(lower);
    CGContextRelease(upper);
    if (!result)
        return nil;
    UIImage *image = [UIImage imageWithCGImage:result scale:scale orientation:UIImageOrientationUp];
    CGImageRelease(result);
    return image;
}
