#import "P18LiveIconAppearance.h"

#import "P18IconAppearance.h"
#import "P18IconAppearanceInternal.h"
#import "../../icons/P18IconRenderer.h"
#import "../../icons/P18SystemIconAssets.h"
#import "../../private/LiveIcons.h"

#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import <math.h>
#import <string.h>

static char P18ClockArtworkCacheKey;
static char P18ClockRefreshTokenKey;
static NSString *const P18ClockSizeTransitionFadeKey = @"P18ClockIconSizeTransitionOpacity";
enum { P18ClockMetricsBufferSize = 512 };

static __thread P18ClockAppearanceContext P18CurrentClockAppearanceContext;
@interface P18ClockArtworkCache : NSObject
@property (nonatomic, strong) UIImage *sourceImage;
@property (nonatomic, strong) NSData *numberCoverage;
@property (nonatomic, strong) NSData *sourceAlpha;
@property (nonatomic) size_t pixelWidth;
@property (nonatomic) size_t pixelHeight;
@property (nonatomic) CGFloat dialRadius;
@property (nonatomic, strong) UIImage *darkBackground;
@property (nonatomic, strong) UIImage *darkImage;
@property (nonatomic, strong) UIImage *tintedImage;
@property (nonatomic, strong) UIColor *tintedImageColor;
@property (nonatomic) NSUInteger sourceGeneration;
@property (nonatomic) NSUInteger tintRequestGeneration;
@property (nonatomic) BOOL darkRenderPending;
@property (nonatomic) BOOL animatedRefresh;
@property (nonatomic, strong) UIColor *pendingTintColor;
@property (nonatomic, strong) NSCache<UIColor *, UIImage *> *preparedTints;
@end

@implementation P18ClockArtworkCache
@end

static BOOL P18ImageMatches(UIImage *left, UIImage *right) {
    if (left == right) {
        return YES;
    }
    return left.CGImage && left.CGImage == right.CGImage &&
           CGSizeEqualToSize(left.size, right.size) && left.scale == right.scale &&
           left.imageOrientation == right.imageOrientation;
}

static NSData *P18ClockRGBABytes(UIImage *image, size_t targetWidth, size_t targetHeight,
                                 size_t *widthOut, size_t *heightOut) {
    CGImageRef imageRef = image.CGImage;
    if (!imageRef) {
        return nil;
    }
    size_t width = targetWidth ?: CGImageGetWidth(imageRef);
    size_t height = targetHeight ?: CGImageGetHeight(imageRef);
    if (!width || !height || width > 4096 || height > 4096 ||
        width > (16U * 1024U * 1024U) / height) {
        return nil;
    }

    size_t bytesPerRow = width * 4;
    NSMutableData *pixels = [NSMutableData dataWithLength:bytesPerRow * height];
    CGColorSpaceRef colorSpace = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    if (!colorSpace) {
        return nil;
    }
    CGContextRef context =
        CGBitmapContextCreate(pixels.mutableBytes, width, height, 8, bytesPerRow, colorSpace,
                              kCGBitmapByteOrder32Big | kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(colorSpace);
    if (!context) {
        return nil;
    }
    CGContextSetInterpolationQuality(context, kCGInterpolationHigh);
    CGContextDrawImage(context, CGRectMake(0, 0, width, height), imageRef);
    CGContextRelease(context);
    if (widthOut)
        *widthOut = width;
    if (heightOut)
        *heightOut = height;
    return pixels;
}

static BOOL P18ClockPrepareCoverage(UIImage *source, UIImage *nativeNumbers,
                                    NSData **numberCoverageOut, NSData **sourceAlphaOut,
                                    size_t *widthOut, size_t *heightOut, CGFloat *dialRadiusOut) {
    size_t width = 0, height = 0;
    NSData *rgba = P18ClockRGBABytes(source, 0, 0, &width, &height);
    if (!rgba || width < 4 || height < 4) {
        return NO;
    }

    const uint8_t *pixels = rgba.bytes;
    const size_t bytesPerRow = width * 4;
    size_t centerX = width / 2;
    size_t centerY = height / 2;
    CGFloat background = 0.0;
    background += pixels[centerX * 4];
    background += pixels[(height - 1) * bytesPerRow + centerX * 4];
    background += pixels[centerY * bytesPerRow];
    background += pixels[centerY * bytesPerRow + (width - 1) * 4];
    background *= 0.25;
    CGFloat face = 0.0;
    NSUInteger faceSamples = 0;
    for (NSInteger y = -2; y <= 2; y++) {
        for (NSInteger x = -2; x <= 2; x++) {
            size_t sampleX = (size_t)((NSInteger)centerX + x);
            size_t sampleY = (size_t)((NSInteger)centerY + y);
            face += pixels[sampleY * bytesPerRow + sampleX * 4];
            faceSamples++;
        }
    }
    face /= faceSamples;
    if (face - background < 64.0) {
        return NO;
    }

    size_t firstFaceRow = SIZE_MAX;
    CGFloat firstFaceCoverage = 0.0;
    for (size_t y = 0; y < centerY; y++) {
        CGFloat gray = pixels[y * bytesPerRow + centerX * 4];
        if (gray > background + 24.0) {
            firstFaceRow = y;
            firstFaceCoverage = MIN(1.0, MAX(0.0, (gray - background) / (face - background)));
            break;
        }
    }
    if (firstFaceRow == SIZE_MAX || firstFaceCoverage <= 0.0) {
        return NO;
    }

    CGFloat radius = (CGFloat)centerY - ((CGFloat)firstFaceRow + 1.0 - firstFaceCoverage);
    if (!isfinite(radius) || radius <= 0.0) {
        return NO;
    }

    NSMutableData *coverage = [NSMutableData dataWithLength:width * height];
    NSMutableData *alpha = [NSMutableData dataWithLength:width * height];
    uint8_t *coverageBytes = coverage.mutableBytes;
    uint8_t *alphaBytes = alpha.mutableBytes;
    const CGFloat contrast = face - background;
    for (size_t y = 0; y < height; y++) {
        CGFloat dy = ((CGFloat)y + 0.5) - (CGFloat)centerY;
        for (size_t x = 0; x < width; x++) {
            CGFloat dx = ((CGFloat)x + 0.5) - (CGFloat)centerX;
            CGFloat dialCoverage = MIN(1.0, MAX(0.0, radius + 0.5 - hypot(dx, dy)));
            size_t index = y * width + x;
            CGFloat gray = pixels[y * bytesPerRow + x * 4];
            CGFloat expectedFace = background + dialCoverage * contrast;
            CGFloat numberCoverage =
                dialCoverage > 0.001
                    ? 1.0 - MIN(1.0, MAX(0.0, (gray - background) / (expectedFace - background)))
                    : 0.0;
            coverageBytes[index] = (uint8_t)lrint(numberCoverage * 255.0);
            alphaBytes[index] = pixels[y * bytesPerRow + x * 4 + 3];
        }
    }
    if (nativeNumbers) {
        NSData *numberPixels = P18ClockRGBABytes(nativeNumbers, width, height, NULL, NULL);
        if (numberPixels) {
            const uint8_t *numberRGBA = numberPixels.bytes;
            for (size_t index = 0; index < width * height; index++) {
                coverageBytes[index] = numberRGBA[index * 4 + 3];
            }
        }
    }

    *numberCoverageOut = coverage;
    *sourceAlphaOut = alpha;
    *widthOut = width;
    *heightOut = height;
    *dialRadiusOut = radius;
    return YES;
}

static UIColor *P18ClockMultipliedColor(UIColor *color, UIColor *blend) {
    SEL selector = NSSelectorFromString(@"_colorBlendedWithColor:compositingFilter:");
    if (![color respondsToSelector:selector]) {
        return color;
    }
    IMP implementation = [color methodForSelector:selector];
    UIColor *(*blendColor)(id, SEL, UIColor *, NSString *) =
        (UIColor * (*)(id, SEL, UIColor *, NSString *)) implementation;
    return blendColor(color, selector, blend, @"multiply") ?: color;
}

static BOOL P18ClockColorComponents(UIColor *color, CGFloat components[4]) {
    CGColorSpaceRef sRGB = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    if (!sRGB)
        return NO;
    CGColorRef converted = CGColorCreateCopyByMatchingToColorSpace(
        sRGB, kCGRenderingIntentRelativeColorimetric, color.CGColor, NULL);
    CGColorSpaceRelease(sRGB);
    if (!converted)
        return NO;
    BOOL valid = CGColorGetNumberOfComponents(converted) == 4;
    if (valid) {
        const CGFloat *values = CGColorGetComponents(converted);
        memcpy(components, values, sizeof(CGFloat) * 4);
        for (NSUInteger index = 0; index < 4; index++) {
            if (!isfinite(components[index]))
                valid = NO;
        }
    }
    CGColorRelease(converted);
    return valid;
}

static UIImage *P18ClockComposeImage(UIImage *darkBackground, NSData *numberCoverage,
                                     NSData *sourceAlpha, size_t width, size_t height,
                                     CGFloat dialRadius, P18IconImageStyle style,
                                     UIColor *tintColor) {
    size_t backgroundWidth = 0, backgroundHeight = 0;
    NSData *background =
        P18ClockRGBABytes(darkBackground, 0, 0, &backgroundWidth, &backgroundHeight);
    if (!background || backgroundWidth != width || backgroundHeight != height ||
        numberCoverage.length != width * height || sourceAlpha.length != width * height) {
        return nil;
    }

    UIColor *dialColor = [UIColor colorWithRed:245.0 / 255.0
                                         green:245.0 / 255.0
                                          blue:248.0 / 255.0
                                         alpha:0.18];
    UIColor *numberColor = UIColor.whiteColor;
    if (style == P18IconImageStyleTinted) {
        UIColor *whiteHint = [UIColor colorWithWhite:1.0 alpha:0.15];
        UIColor *tintedDial = P18ClockMultipliedColor(tintColor, dialColor);
        UIColor *tintedNumbers = P18ClockMultipliedColor(tintColor, whiteHint);
        dialColor = [tintedDial colorWithAlphaComponent:0.18];
        numberColor = [tintedNumbers colorWithAlphaComponent:0.85];
    }

    CGFloat dial[4], numbers[4];
    if (!P18ClockColorComponents(dialColor, dial) ||
        !P18ClockColorComponents(numberColor, numbers)) {
        return nil;
    }

    NSMutableData *output = [NSMutableData dataWithLength:width * height * 4];
    const uint8_t *backgroundPixels = background.bytes;
    const uint8_t *numberPixels = numberCoverage.bytes;
    const uint8_t *alphaPixels = sourceAlpha.bytes;
    uint8_t *outputPixels = output.mutableBytes;
    const size_t rowBytes = width * 4;
    CGFloat centerX = (CGFloat)width / 2.0;
    CGFloat centerY = (CGFloat)height / 2.0;

    for (size_t y = 0; y < height; y++) {
        CGFloat dy = ((CGFloat)y + 0.5) - centerY;
        for (size_t x = 0; x < width; x++) {
            CGFloat dx = ((CGFloat)x + 0.5) - centerX;
            CGFloat dialCoverage = MIN(1.0, MAX(0.0, dialRadius + 0.5 - hypot(dx, dy)));
            CGFloat faceAlpha = dial[3] * dialCoverage;
            CGFloat numberAlpha = numbers[3] * ((CGFloat)numberPixels[y * width + x] / 255.0);
            const uint8_t *base = backgroundPixels + y * rowBytes + x * 4;
            CGFloat result[3];
            for (NSUInteger channel = 0; channel < 3; channel++) {
                CGFloat baseValue = (CGFloat)base[channel] / 255.0;
                CGFloat faceValue = dial[channel] * faceAlpha + baseValue * (1.0 - faceAlpha);
                result[channel] = numbers[channel] * numberAlpha + faceValue * (1.0 - numberAlpha);
            }
            CGFloat alpha = (CGFloat)alphaPixels[y * width + x] / 255.0;
            uint8_t *pixel = outputPixels + y * rowBytes + x * 4;
            pixel[0] = (uint8_t)lrint(MIN(1.0, result[0] * alpha) * 255.0);
            pixel[1] = (uint8_t)lrint(MIN(1.0, result[1] * alpha) * 255.0);
            pixel[2] = (uint8_t)lrint(MIN(1.0, result[2] * alpha) * 255.0);
            pixel[3] = (uint8_t)lrint(alpha * 255.0);
        }
    }

    CGColorSpaceRef colorSpace = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    if (!colorSpace)
        return nil;
    CGDataProviderRef provider = CGDataProviderCreateWithCFData((__bridge CFDataRef)output);
    CGImageRef image = CGImageCreate(width, height, 8, 32, rowBytes, colorSpace,
                                     kCGBitmapByteOrder32Big | kCGImageAlphaPremultipliedLast,
                                     provider, NULL, false, kCGRenderingIntentRelativeColorimetric);
    CGDataProviderRelease(provider);
    CGColorSpaceRelease(colorSpace);
    if (!image)
        return nil;
    UIImage *result = [UIImage imageWithCGImage:image
                                          scale:darkBackground.scale
                                    orientation:UIImageOrientationUp];
    CGImageRelease(image);
    return result;
}

static P18ClockArtworkCache *P18ClockCacheForImageView(SBIconImageView *view) {
    P18ClockArtworkCache *cache = objc_getAssociatedObject(view, &P18ClockArtworkCacheKey);
    if (!cache) {
        cache = [P18ClockArtworkCache new];
        objc_setAssociatedObject(view, &P18ClockArtworkCacheKey, cache,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return cache;
}

P18IconImagePreparation P18LiveClockTintPreparation(SBIconImageView *imageView, UIColor *tint) {
    if (![imageView isKindOfClass:NSClassFromString(@"SBHClockApplicationIconImageView")])
        return nil;
    P18ClockArtworkCache *cache = P18ClockCacheForImageView(imageView);
    NSData *numbers = cache.numberCoverage;
    NSData *alpha = cache.sourceAlpha;
    UIImage *background = cache.darkBackground;
    if (!numbers || !alpha || !background)
        return nil;
    size_t width = cache.pixelWidth;
    size_t height = cache.pixelHeight;
    CGFloat radius = cache.dialRadius;
    if (!cache.preparedTints) {
        cache.preparedTints = [NSCache new];
        cache.preparedTints.countLimit = 2;
    }
    NSCache<UIColor *, UIImage *> *preparedTints = cache.preparedTints;
    return ^{
        UIImage *image = [preparedTints objectForKey:tint];
        if (!image) {
            image = P18ClockComposeImage(background, numbers, alpha, width, height, radius,
                                         P18IconImageStyleTinted, tint);
            if (image)
                [preparedTints setObject:image forKey:tint];
        }
        return image;
    };
}

void P18InvalidateClockArtwork(SBIconImageView *view) {
    objc_setAssociatedObject(view, &P18ClockArtworkCacheKey, nil,
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

void P18InvalidateClockRefreshToken(SBIconImageView *view) {
    NSUInteger token =
        [objc_getAssociatedObject(view, &P18ClockRefreshTokenKey) unsignedIntegerValue] + 1;
    objc_setAssociatedObject(view, &P18ClockRefreshTokenKey, @(token),
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static void P18PrepareClockImage(SBIconImageView *imageView, UIImage *source,
                                 P18ClockArtworkCache *cache, P18IconImageStyle style,
                                 UIColor *tintColor) {
    if (style == P18IconImageStyleDark) {
        if (cache.darkImage || cache.darkRenderPending) {
            return;
        }
        cache.darkRenderPending = YES;
    } else {
        if (cache.tintedImage && [cache.tintedImageColor isEqual:tintColor]) {
            if (cache.pendingTintColor && ![cache.pendingTintColor isEqual:tintColor]) {
                cache.pendingTintColor = tintColor;
                cache.tintRequestGeneration++;
            }
            return;
        }
        if (cache.pendingTintColor) {
            if (![cache.pendingTintColor isEqual:tintColor]) {
                cache.pendingTintColor = tintColor;
                cache.tintRequestGeneration++;
            }
            return;
        }
        cache.pendingTintColor = tintColor;
        cache.tintRequestGeneration++;
    }

    NSUInteger generation = cache.sourceGeneration;
    NSUInteger tintRequest = cache.tintRequestGeneration;
    __block NSData *numberCoverage = cache.numberCoverage;
    __block NSData *sourceAlpha = cache.sourceAlpha;
    __block size_t pixelWidth = cache.pixelWidth;
    __block size_t pixelHeight = cache.pixelHeight;
    __block CGFloat dialRadius = cache.dialRadius;
    __block UIImage *darkBackground = cache.darkBackground;
    NSString *numberingSystem = nil;
    if ([imageView respondsToSelector:@selector(currentNumberingSystem)]) {
        numberingSystem = [(SBHClockApplicationIconImageView *)imageView currentNumberingSystem];
    }
    if (numberingSystem.length == 0) {
        Class clockClass = NSClassFromString(@"SBHClockApplicationIconImageView");
        if ([clockClass respondsToSelector:@selector(systemNumberingSystem)]) {
            numberingSystem = [(id)clockClass systemNumberingSystem];
        }
    }
    __weak SBHClockApplicationIconImageView *weakView =
        (SBHClockApplicationIconImageView *)imageView;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        P18IconRenderer *renderer = P18IconRenderer.sharedRenderer;
        NSError *error = nil;
        if (!numberCoverage) {
            UIImage *nativeNumbers =
                [P18SystemIconAssets clockNumbersImageForReferenceImage:source
                                                        numberingSystem:numberingSystem];
            P18ClockPrepareCoverage(source, nativeNumbers, &numberCoverage, &sourceAlpha,
                                    &pixelWidth, &pixelHeight, &dialRadius);
        }
        if (!darkBackground) {
            darkBackground = [renderer darkBackgroundForReferenceImage:source error:&error];
        }
        UIImage *rendered =
            numberCoverage && darkBackground
                ? P18ClockComposeImage(darkBackground, numberCoverage, sourceAlpha, pixelWidth,
                                       pixelHeight, dialRadius, style, tintColor)
                : nil;

        dispatch_async(dispatch_get_main_queue(), ^{
            SBHClockApplicationIconImageView *view = weakView;
            if (!view || objc_getAssociatedObject(view, &P18ClockArtworkCacheKey) != cache ||
                cache.sourceGeneration != generation ||
                !P18ImageMatches(cache.sourceImage, source)) {
                return;
            }
            if (numberCoverage && sourceAlpha && darkBackground) {
                cache.numberCoverage = numberCoverage;
                cache.sourceAlpha = sourceAlpha;
                cache.pixelWidth = pixelWidth;
                cache.pixelHeight = pixelHeight;
                cache.dialRadius = dialRadius;
                cache.darkBackground = darkBackground;
            }
            if (style == P18IconImageStyleDark) {
                cache.darkRenderPending = NO;
                cache.darkImage = rendered;
            } else {
                UIColor *latestColor = cache.pendingTintColor;
                cache.pendingTintColor = nil;
                if (cache.tintRequestGeneration != tintRequest) {
                    if (latestColor)
                        P18PrepareClockImage(view, source, cache, style, latestColor);
                    return;
                }
                if (rendered) {
                    cache.tintedImage = rendered;
                    cache.tintedImageColor = tintColor;
                }
            }

            P18IconImageStyle currentStyle = P18IconImageStyleLight;
            UIColor *currentTint = nil;
            if (rendered && P18GetIconAppearanceForImageView(view, &currentStyle, &currentTint) &&
                currentStyle == style &&
                (style != P18IconImageStyleTinted || [currentTint isEqual:tintColor])) {
                P18RefreshLiveIconAppearance(view, cache.animatedRefresh);
            }
        });
    });
}

UIImage *P18RenderClockContentsImage(SBIconImageView *imageView, UIImage *image) {
    if (!image) {
        return nil;
    }
    if (!NSThread.isMainThread) {
        return image;
    }

    P18ClockArtworkCache *cache = P18ClockCacheForImageView(imageView);
    UIImage *source = image;
    if (P18ImageMatches(image, cache.darkImage) || P18ImageMatches(image, cache.tintedImage)) {
        source = cache.sourceImage;
    }
    if (!P18ImageMatches(source, cache.sourceImage)) {
        cache.sourceGeneration++;
        cache.tintRequestGeneration++;
        cache.sourceImage = source;
        cache.numberCoverage = nil;
        cache.sourceAlpha = nil;
        cache.pixelWidth = 0;
        cache.pixelHeight = 0;
        cache.dialRadius = 0.0;
        cache.darkBackground = nil;
        cache.darkImage = nil;
        cache.tintedImage = nil;
        cache.tintedImageColor = nil;
        cache.darkRenderPending = NO;
        cache.pendingTintColor = nil;
        cache.preparedTints = nil;
    }

    P18IconImageStyle style = P18IconImageStyleLight;
    UIColor *tintColor = nil;
    if (!P18GetIconAppearanceForImageView(imageView, &style, &tintColor)) {
        P18AppearanceState *matchingState = nil;
        if (!P18MatchingIconAppearanceForImageView(imageView, &matchingState, NULL)) {
            return source;
        }
        style = matchingState.style;
        tintColor = matchingState.tint;
    }
    if (style == P18IconImageStyleLight) {
        return source;
    }

    if (style == P18IconImageStyleDark) {
        if (cache.darkImage) {
            return cache.darkImage;
        }
        P18PrepareClockImage(imageView, source, cache, style, nil);
        return source;
    }

    if (!tintColor) {
        return source;
    }
    UIImage *preparedTint = [cache.preparedTints objectForKey:tintColor];
    if (preparedTint) {
        cache.tintedImage = preparedTint;
        cache.tintedImageColor = tintColor;
    }
    P18PrepareClockImage(imageView, source, cache, style, tintColor);
    return cache.tintedImage ?: cache.darkImage ?: source;
}

void P18PrewarmLiveClockAppearance(SBIconImageView *imageView, UIColor *tintColor) {
    if (!NSThread.isMainThread ||
        ![imageView isKindOfClass:NSClassFromString(@"SBHClockApplicationIconImageView")])
        return;
    UIImage *image = [(SBHClockApplicationIconImageView *)imageView contentsImage];
    P18ClockArtworkCache *cache = P18ClockCacheForImageView(imageView);
    UIImage *source = cache.sourceImage ?: image;
    if (!source)
        return;
    P18PrepareClockImage(imageView, source, cache, P18IconImageStyleDark, nil);
    P18PrepareClockImage(imageView, source, cache, P18IconImageStyleTinted, tintColor);
}

P18ClockAppearanceContext P18PushClockAppearanceContext(SBIconImageView *view) {
    P18ClockAppearanceContext previous = P18CurrentClockAppearanceContext;
    P18IconImageStyle style = P18IconImageStyleLight;
    UIColor *tintColor = nil;
    P18AppearanceState *matchingState = nil;
    BOOL hasMatchingAppearance = P18MatchingIconAppearanceForImageView(view, &matchingState, NULL);
    P18CurrentClockAppearanceContext.active =
        hasMatchingAppearance || P18GetIconAppearanceForImageView(view, &style, &tintColor);
    if (hasMatchingAppearance) {
        style = matchingState.style;
        tintColor = matchingState.tint;
    }
    P18CurrentClockAppearanceContext.style = style;
    P18CurrentClockAppearanceContext.tintColor = tintColor;
    return previous;
}

void P18PopClockAppearanceContext(P18ClockAppearanceContext previous) {
    P18CurrentClockAppearanceContext = previous;
}

BOOL P18ClockAppearanceContextIsActive(void) {
    return P18CurrentClockAppearanceContext.active;
}

P18IconImageStyle P18CurrentClockAppearanceStyle(void) {
    return P18CurrentClockAppearanceContext.style;
}

UIColor *P18CurrentClockTintColor(void) {
    return P18CurrentClockAppearanceContext.tintColor;
}

static BOOL P18LayerIsInSizeTransition(CALayer *layer) {
    for (NSString *key in layer.animationKeys) {
        if ([key isEqualToString:P18ClockSizeTransitionFadeKey]) {
            return YES;
        }
        CAAnimation *animation = [layer animationForKey:key];
        if (![animation isKindOfClass:CAPropertyAnimation.class]) {
            continue;
        }
        NSString *keyPath = [(CAPropertyAnimation *)animation keyPath];
        if ([keyPath isEqualToString:@"bounds"] || [keyPath isEqualToString:@"position"] ||
            [keyPath hasPrefix:@"bounds."] || [keyPath hasPrefix:@"position."]) {
            return YES;
        }
    }

    CALayer *presentation = layer.presentationLayer;
    if (!presentation) {
        return NO;
    }
    return fabs(presentation.bounds.size.width - layer.bounds.size.width) > 0.5 ||
           fabs(presentation.bounds.size.height - layer.bounds.size.height) > 0.5 ||
           fabs(presentation.position.x - layer.position.x) > 0.5 ||
           fabs(presentation.position.y - layer.position.y) > 0.5;
}

static BOOL P18ClockSizeTransitionIsActive(SBHClockApplicationIconImageView *view) {
    for (UIView *current = view; current; current = current.superview) {
        if (P18LayerIsInSizeTransition(current.layer)) {
            return YES;
        }
        if (current != view && [current isKindOfClass:NSClassFromString(@"SBIconView")]) {
            break;
        }
    }

    for (NSString *ivarName in
         @[@"_seconds", @"_minutes", @"_hours", @"_hourMinuteDot", @"_secondDot"]) {
        Ivar ivar = class_getInstanceVariable([view class], ivarName.UTF8String);
        const char *type = ivar ? ivar_getTypeEncoding(ivar) : NULL;
        if (!type || strcmp(type, "@\"CALayer\"") != 0) {
            return YES;
        }
        CALayer *layer = object_getIvar(view, ivar);
        if (layer && P18LayerIsInSizeTransition(layer)) {
            return YES;
        }
    }
    return NO;
}

static void P18SetImageStyleOnClock(SBHClockApplicationIconImageView *view, BOOL animated) {
    [view updateImageAnimated:animated];

    uint8_t metrics[P18ClockMetricsBufferSize] = {0};
    [view getMetrics:metrics];
    [view applyMetrics:metrics];
    // Applying metrics replaces the hand layers. Native layout positions the
    // replacements around the dial's center after their artwork is rebuilt.
    [view setNeedsLayout];
    [view layoutIfNeeded];
    // Recreated layers start at their default transforms. Recompute the hands
    // from the current clock components before exposing them, so a style change
    // cannot leave the hands at 12 o'clock until the next timer update.
    [view updateUnanimated];
}

static void P18RetryClockRefresh(SBHClockApplicationIconImageView *view, BOOL animated,
                                 NSUInteger token, NSUInteger attempt) {
    NSNumber *currentToken = objc_getAssociatedObject(view, &P18ClockRefreshTokenKey);
    if (currentToken.unsignedIntegerValue != token || view.icon == nil) {
        return;
    }
    if (P18ClockSizeTransitionIsActive(view)) {
        // Rebuilding hand layers during the native size animation makes them
        // jump. Keep waiting until the geometry and hand fades have settled.
        NSTimeInterval delay = attempt < 10 ? 0.08 : 0.16;
        __weak SBHClockApplicationIconImageView *weakView = view;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
                           SBHClockApplicationIconImageView *currentView = weakView;
                           if (currentView) {
                               P18RetryClockRefresh(currentView, animated, token, attempt + 1);
                           }
                       });
        return;
    }
    P18SetImageStyleOnClock(view, animated);
}

void P18RefreshLiveIconAppearance(SBIconImageView *view, BOOL animated) {
    if (!view) {
        return;
    }
    if (!NSThread.isMainThread) {
        __weak SBIconImageView *weakView = view;
        dispatch_async(dispatch_get_main_queue(), ^{
            P18RefreshLiveIconAppearance(weakView, animated);
        });
        return;
    }

    P18IconImageStyle style = P18IconImageStyleLight;
    UIColor *tintColor = nil;
    if (!P18GetIconAppearanceForImageView(view, &style, &tintColor)) {
        return;
    }

    Class clockClass = NSClassFromString(@"SBHClockApplicationIconImageView");
    if (clockClass && [view isKindOfClass:clockClass]) {
        P18ClockCacheForImageView(view).animatedRefresh = animated;
        NSUInteger token =
            [objc_getAssociatedObject(view, &P18ClockRefreshTokenKey) unsignedIntegerValue] + 1;
        objc_setAssociatedObject(view, &P18ClockRefreshTokenKey, @(token),
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        P18RetryClockRefresh((SBHClockApplicationIconImageView *)view, animated, token, 0);
        return;
    }

    // Calendar's date is generated by SBCalendarIconImageProvider. Refresh the
    // live icon through its cache path so the renderer sees the new date glyphs.
    SBIcon *icon = view.icon;
    if ([icon.applicationBundleID isEqualToString:@"com.apple.mobilecal"]) {
        [view updateImageAnimated:animated];
    }
}

BOOL P18SupportsLegacyClockImageAppearanceHooks(void) {
    Class clockClass = NSClassFromString(@"SBHClockApplicationIconImageView");
    if (!clockClass) {
        return NO;
    }
    for (NSString *ivarName in
         @[@"_seconds", @"_minutes", @"_hours", @"_hourMinuteDot", @"_secondDot"]) {
        Ivar ivar = class_getInstanceVariable(clockClass, ivarName.UTF8String);
        const char *type = ivar ? ivar_getTypeEncoding(ivar) : NULL;
        if (!type || strcmp(type, "@\"CALayer\"") != 0) {
            return NO;
        }
    }
    SEL requiredInstanceSelectors[] = {
        @selector(applyMetrics:),        @selector(getMetrics:),
        @selector(contentsImage),        @selector(squareContentsImage),
        @selector(updateImageAnimated:), @selector(updateUnanimated),
    };
    for (NSUInteger index = 0;
         index < sizeof(requiredInstanceSelectors) / sizeof(requiredInstanceSelectors[0]);
         index++) {
        if (!class_getInstanceMethod(clockClass, requiredInstanceSelectors[index])) {
            return NO;
        }
    }
    SEL requiredClassSelectors[] = {
        @selector(imageSetForMetrics:),   @selector(makeImageSetForMetrics:),
        @selector(systemNumberingSystem), @selector(hoursMinutesHandColor),
        @selector(secondsHandColor),
    };
    for (NSUInteger index = 0;
         index < sizeof(requiredClassSelectors) / sizeof(requiredClassSelectors[0]); index++) {
        if (!class_getClassMethod(clockClass, requiredClassSelectors[index])) {
            return NO;
        }
    }

    Method applyMetrics = class_getInstanceMethod(clockClass, @selector(applyMetrics:));
    const char *encoding = method_getTypeEncoding(applyMetrics);
    return encoding && strstr(encoding, "SBHClockApplicationIconImageMetrics") != NULL;
}
