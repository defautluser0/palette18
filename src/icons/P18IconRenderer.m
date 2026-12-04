#import "P18IconRenderer.h"
#import "../private/IconFoundation.h"
#import "../private/QuartzCore.h"

#import "segmentation/P18ColorConversionBridge.h"
#import "segmentation/P18DimmingConversionBridge.h"
#import "segmentation/P18IconSegmentationBridge.h"

#import <CoreImage/CoreImage.h>
#import <CoreGraphics/CoreGraphics.h>
#import <Metal/Metal.h>
#import <limits.h>
#import <math.h>
#import <stdlib.h>

static NSString *const P18IconRendererErrorDomain = @"moe.sayaome.palette18.icon-renderer";
static const NSUInteger P18GrayscaleRepresentativeSampleCount = 2000;
static const CGFloat P18GradientStart = 0.0784;
static const CGFloat P18GradientEnd = 0.1922;
static const CGFloat P18GradientControlPoints[4] = {0.22102037, 0.00510204, 0.80448967, 1.0};

static NSError *P18RendererError(NSInteger code, NSString *description) {
    return [NSError errorWithDomain:P18IconRendererErrorDomain
                               code:code
                           userInfo:@{NSLocalizedDescriptionKey: description}];
}

static BOOL P18FiniteSize(CGSize size) {
    return isfinite(size.width) && isfinite(size.height) && size.width > 0.0 && size.height > 0.0;
}

static CGColorSpaceRef P18SRGBColorSpace(void) {
    static CGColorSpaceRef colorSpace;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        colorSpace = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    });
    return colorSpace;
}

static CGColorSpaceRef P18LinearSRGBColorSpace(void) {
    static CGColorSpaceRef colorSpace;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        colorSpace = CGColorSpaceCreateWithName(kCGColorSpaceExtendedLinearSRGB);
    });
    return colorSpace;
}

static CGColorSpaceRef P18SourceColorSpaceForImage(UIImage *image) {
    if (image.CIImage.colorSpace) {
        return image.CIImage.colorSpace;
    }
    if (image.CGImage) {
        CGColorSpaceRef sourceColorSpace = CGImageGetColorSpace(image.CGImage);
        if (sourceColorSpace) {
            return sourceColorSpace;
        }
    }
    return P18SRGBColorSpace();
}

static CGColorSpaceRef P18OutputColorSpaceForImage(UIImage *image) {
    CGColorSpaceRef sourceColorSpace = P18SourceColorSpaceForImage(image);
    return CGColorSpaceGetModel(sourceColorSpace) == kCGColorSpaceModelRGB ? sourceColorSpace
                                                                           : P18SRGBColorSpace();
}

static CIContext *P18SharedCIContext(void) {
    static CIContext *context;
    static NSLock *lock;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        lock = [NSLock new];
    });
    [lock lock];
    if (!context) {
        NSDictionary *options = @{
            // The native grayscale chain explicitly encodes to sRGB, applies
            // its matrix in that encoding, then decodes back to linear. CI's
            // working space must therefore be linear sRGB.
            kCIContextWorkingColorSpace: (__bridge id)P18LinearSRGBColorSpace(),
            kCIContextOutputColorSpace: (__bridge id)P18SRGBColorSpace(),
        };
        id<MTLDevice> device = MTLCreateSystemDefaultDevice();
        if (device)
            context = [CIContext contextWithMTLDevice:device options:options];
    }
    CIContext *result = context;
    [lock unlock];
    return result;
}

@interface P18PreparedIconArtwork ()
@property (nonatomic, strong) UIImage *sourceImage;
@property (nonatomic, strong) CIImage *coreImage;
@property (nonatomic) CIFormat outputFormat;
@property (nonatomic, readwrite) P18IconArtworkKind kind;
@property (nonatomic, readwrite) CGSize pointSize;
@property (nonatomic, readwrite) CGFloat scale;
@property (nonatomic) BOOL dimmingPrepared;
@property (nonatomic) BOOL dimmingChanged;
@end

@implementation P18PreparedIconArtwork
@end

@interface P18IconRenderResult ()
@property (nonatomic, strong, readwrite) UIImage *image;
@property (nonatomic, readwrite) P18IconRenderFidelity fidelity;
@end

@implementation P18IconRenderResult
@end

@interface P18IconRenderer ()
@property (nonatomic, strong) NSCache<NSString *, CIImage *> *backgroundCache;
- (nullable CIImage *)imageByApplyingIntelligentDimmingToArtwork:(P18PreparedIconArtwork *)artwork
                                                           error:(NSError **)error;
@end

@implementation P18IconRenderer

+ (instancetype)sharedRenderer {
    static P18IconRenderer *renderer;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        renderer = [self new];
    });
    return renderer;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _backgroundCache = [NSCache new];
        _backgroundCache.countLimit = 12;
        _backgroundCache.totalCostLimit = 4 * 1024 * 1024;
    }
    return self;
}

- (nullable P18PreparedIconArtwork *)prepareImage:(UIImage *)image
                                             kind:(P18IconArtworkKind)kind
                                            error:(NSError **)error {
    if (![image isKindOfClass:UIImage.class] || !P18FiniteSize(image.size) ||
        !isfinite(image.scale) || image.scale <= 0.0) {
        if (error) {
            *error =
                P18RendererError(1, @"Image dimensions and scale must be finite and positive.");
        }
        return nil;
    }
    if (kind < P18IconArtworkKindOriginal || kind > P18IconArtworkKindSegmentedDarkForeground) {
        if (error) {
            *error = P18RendererError(2, @"Unknown icon artwork semantics.");
        }
        return nil;
    }

    CIImage *input = image.CIImage;
    if (input && !input.colorSpace && image.CGImage) {
        input = nil;
    }
    if (!input && image.CGImage) {
        CGColorSpaceRef sourceColorSpace = P18SourceColorSpaceForImage(image);
        input = [CIImage imageWithCGImage:image.CGImage
                                  options:@{kCIImageColorSpace: (__bridge id)sourceColorSpace}];
    }
    if (!input || CGRectIsInfinite(input.extent) || CGRectIsNull(input.extent) ||
        !P18FiniteSize(input.extent.size)) {
        if (error) {
            *error = P18RendererError(3, @"The image has no finite Core Image representation.");
        }
        return nil;
    }
    if (!input.colorSpace && !image.CGImage) {
        if (error) {
            *error = P18RendererError(
                25, @"Core Image inputs must carry a color space or provide an sRGB CGImage.");
        }
        return nil;
    }
    const CGFloat expectedWidth = image.size.width * image.scale;
    const CGFloat expectedHeight = image.size.height * image.scale;
    if (!isfinite(expectedWidth) || !isfinite(expectedHeight) ||
        fabs(input.extent.size.width - expectedWidth) > 0.001 ||
        fabs(input.extent.size.height - expectedHeight) > 0.001) {
        if (error) {
            *error = P18RendererError(
                24, @"Core Image pixel geometry must match the UIImage point size and scale.");
        }
        return nil;
    }

    P18PreparedIconArtwork *prepared = [P18PreparedIconArtwork new];
    prepared.sourceImage = image;
    prepared.coreImage = input;
    prepared.outputFormat = image.CGImage && CGImageGetBitsPerComponent(image.CGImage) > 8
                                ? kCIFormatRGBAh
                                : kCIFormatRGBA8;
    prepared.kind = kind;
    prepared.pointSize = image.size;
    prepared.scale = image.scale;
    return prepared;
}

- (nullable P18PreparedIconArtwork *)prepareImage:(UIImage *)image
                                             kind:(P18IconArtworkKind)kind
                                         forStyle:(P18IconImageStyle)style
                                            error:(NSError **)error {
    return [self prepareImage:image kind:kind forStyle:style dimDedicatedDarkAssets:NO error:error];
}

- (nullable P18PreparedIconArtwork *)prepareImage:(UIImage *)image
                                             kind:(P18IconArtworkKind)kind
                                         forStyle:(P18IconImageStyle)style
                           dimDedicatedDarkAssets:(BOOL)dimDedicatedDarkAssets
                                            error:(NSError **)error {
    if (style < P18IconImageStyleLight || style > P18IconImageStyleTinted) {
        if (error) {
            *error = P18RendererError(13, @"Unknown icon image style.");
        }
        return nil;
    }
    if (style != P18IconImageStyleLight && !P18SharedCIContext()) {
        if (error)
            *error = P18RendererError(25, @"The Metal rendering device is not available.");
        return nil;
    }

    P18PreparedIconArtwork *prepared = [self prepareImage:image kind:kind error:error];
    if (!prepared) {
        return nil;
    }
    if (kind == P18IconArtworkKindOriginal && style != P18IconImageStyleLight && image.CGImage) {
        CGImageRef segmented =
            P18CreateSegmentedIconImage(image.CGImage, style == P18IconImageStyleDark);
        if (segmented) {
            UIImage *foreground = [UIImage imageWithCGImage:segmented
                                                      scale:image.scale
                                                orientation:UIImageOrientationUp];
            CGImageRelease(segmented);
            kind = style == P18IconImageStyleDark ? P18IconArtworkKindSegmentedDarkForeground
                                                  : P18IconArtworkKindForegroundAlphaMask;
            prepared = [self prepareImage:foreground kind:kind error:error];
            if (!prepared)
                return nil;
        }
    }
    if (style == P18IconImageStyleDark && kind == P18IconArtworkKindNativeDarkComplete &&
        dimDedicatedDarkAssets) {
        CIImage *dimmedImage = [self imageByApplyingIntelligentDimmingToArtwork:prepared
                                                                          error:error];
        if (!dimmedImage) {
            return nil;
        }
        prepared.dimmingChanged = dimmedImage != prepared.coreImage;
        prepared.coreImage = dimmedImage;
        prepared.dimmingPrepared = YES;
        return prepared;
    }
    if (style == P18IconImageStyleDark && (kind == P18IconArtworkKindOriginal ||
                                           kind == P18IconArtworkKindNativeDarkForegroundAlpha ||
                                           kind == P18IconArtworkKindSegmentedDarkForeground)) {
        CIImage *dimmedImage = [self imageByApplyingIntelligentDimmingToArtwork:prepared
                                                                          error:error];
        if (!dimmedImage) {
            return nil;
        }
        prepared.dimmingChanged = dimmedImage != prepared.coreImage;
        prepared.coreImage = dimmedImage;
        prepared.dimmingPrepared = YES;
        if (kind == P18IconArtworkKindOriginal) {
            prepared.kind = P18IconArtworkKindIntelligentDimmedOriginal;
        }
        return prepared;
    }
    if (style != P18IconImageStyleTinted || kind != P18IconArtworkKindOriginal) {
        return prepared;
    }

    const NSUInteger width = (NSUInteger)llround(prepared.coreImage.extent.size.width);
    const NSUInteger height = (NSUInteger)llround(prepared.coreImage.extent.size.height);
    if (width == 0 || height == 0 || width > 4096 || height > 4096 ||
        width > NSUIntegerMax / height || width * height > UINT32_MAX) {
        if (error) {
            *error =
                P18RendererError(16, @"Source dimensions exceed the grayscale preparation limit.");
        }
        return nil;
    }

    const NSUInteger bytesPerRow = width * 4;
    const NSUInteger byteCount = bytesPerRow * height;
    NSMutableData *pixels = [NSMutableData dataWithLength:byteCount];
    [P18SharedCIContext() render:prepared.coreImage
                        toBitmap:pixels.mutableBytes
                        rowBytes:bytesPerRow
                          bounds:prepared.coreImage.extent
                          format:kCIFormatRGBA8
                      colorSpace:P18SRGBColorSpace()];

    NSMutableData *sampleData =
        [NSMutableData dataWithLength:P18GrayscaleRepresentativeSampleCount * 3 * sizeof(float)];
    float *samples = sampleData.mutableBytes;
    const uint8_t *bytes = pixels.bytes;
    const uint32_t pixelCount = (uint32_t)(width * height);
    uint32_t randomSeed = 10;
    for (NSUInteger index = 0; index < P18GrayscaleRepresentativeSampleCount; index++) {
        const float random = (float)rand_r(&randomSeed);
        const float scaledIndex = (random * (float)pixelCount) * 0x1.0p-31F;
        const uint32_t pixelIndex = MIN((uint32_t)scaledIndex, pixelCount - 1);
        const uint8_t *pixel = bytes + (NSUInteger)pixelIndex * 4;
        samples[index * 3] = (float)pixel[0] / 255.0F;
        samples[index * 3 + 1] = (float)pixel[1] / 255.0F;
        samples[index * 3 + 2] = (float)pixel[2] / 255.0F;
    }

    float weights[3] = {};
    if (!P18ChooseBiasedGrayscaleWeights(samples, P18GrayscaleRepresentativeSampleCount, NULL, NULL,
                                         weights)) {
        if (error) {
            *error = P18RendererError(17, @"Could not choose adaptive grayscale weights.");
        }
        return nil;
    }

    CIFilter *linearToSRGB = [CIFilter filterWithName:@"CILinearToSRGBToneCurve"];
    [linearToSRGB setValue:prepared.coreImage forKey:kCIInputImageKey];
    CIFilter *matrix = [CIFilter filterWithName:@"CIColorMatrix"];
    [matrix setValue:linearToSRGB.outputImage forKey:kCIInputImageKey];
    CIVector *grayVector = [CIVector vectorWithX:weights[0] Y:weights[1] Z:weights[2] W:0.0];
    [matrix setValue:grayVector forKey:@"inputRVector"];
    [matrix setValue:grayVector forKey:@"inputGVector"];
    [matrix setValue:grayVector forKey:@"inputBVector"];
    [matrix setValue:[CIVector vectorWithX:0.0 Y:0.0 Z:0.0 W:1.0] forKey:@"inputAVector"];
    CIFilter *sRGBToLinear = [CIFilter filterWithName:@"CISRGBToneCurveToLinear"];
    [sRGBToLinear setValue:matrix.outputImage forKey:kCIInputImageKey];
    if (!linearToSRGB.outputImage || !matrix.outputImage || !sRGBToLinear.outputImage) {
        if (error) {
            *error =
                P18RendererError(18, @"Core Image could not prepare adaptive grayscale artwork.");
        }
        return nil;
    }

    prepared.coreImage = [sRGBToLinear.outputImage imageByCroppingToRect:prepared.coreImage.extent];
    prepared.kind = P18IconArtworkKindAdaptiveGrayscaleMask;
    return prepared;
}

- (nullable CIImage *)imageByApplyingIntelligentDimmingToArtwork:(P18PreparedIconArtwork *)artwork
                                                           error:(NSError **)error {
    CGImageRef sourceImage = artwork.sourceImage.CGImage;
    if (!sourceImage) {
        // ISDimmingConversion is CGImage based. Without a CGImage there is no
        // equivalent native sample buffer to process, so retain the input.
        return artwork.coreImage;
    }

    const size_t width = CGImageGetWidth(sourceImage);
    const size_t height = CGImageGetHeight(sourceImage);
    const size_t bitsPerComponent = CGImageGetBitsPerComponent(sourceImage);
    const size_t bitsPerPixel = CGImageGetBitsPerPixel(sourceImage);
    const size_t sourceBytesPerRow = CGImageGetBytesPerRow(sourceImage);
    if (width == 0 || height == 0 || width > 4096 || height > 4096 || width > UINT32_MAX / height ||
        bitsPerComponent != 8 || bitsPerPixel != 32) {
        // The native conversion declines unsupported component layouts,
        // including the 16-bit wide-gamut variants; it returns the original.
        return artwork.coreImage;
    }
    const size_t bytesPerRow = width * 4;
    if (sourceBytesPerRow < bytesPerRow || height > SIZE_MAX / sourceBytesPerRow ||
        height > SIZE_MAX / bytesPerRow || bytesPerRow * height > (size_t)LONG_MAX ||
        sourceBytesPerRow * height > (size_t)LONG_MAX) {
        return artwork.coreImage;
    }

    CGBitmapInfo bitmapInfo = CGImageGetBitmapInfo(sourceImage);
    CGImageAlphaInfo alphaInfo = (CGImageAlphaInfo)(bitmapInfo & kCGBitmapAlphaInfoMask);
    const BOOL acceptsPooledFirstAlpha = artwork.kind == P18IconArtworkKindOriginal;
    P18DimmingAlphaMode alphaMode;
    if (alphaInfo == kCGImageAlphaPremultipliedLast) {
        alphaMode = P18DimmingAlphaModePremultiplied;
    } else if (alphaInfo == kCGImageAlphaLast) {
        alphaMode = P18DimmingAlphaModeStraight;
    } else if (alphaInfo == kCGImageAlphaNoneSkipLast) {
        alphaMode = P18DimmingAlphaModeOpaque;
    } else if (acceptsPooledFirstAlpha && alphaInfo == kCGImageAlphaPremultipliedFirst) {
        alphaMode = P18DimmingAlphaModePremultiplied;
    } else if (acceptsPooledFirstAlpha && alphaInfo == kCGImageAlphaFirst) {
        alphaMode = P18DimmingAlphaModeStraight;
    } else if (acceptsPooledFirstAlpha && alphaInfo == kCGImageAlphaNoneSkipFirst) {
        alphaMode = P18DimmingAlphaModeOpaque;
    } else {
        return artwork.coreImage;
    }

    CGBitmapInfo byteOrder = bitmapInfo & kCGBitmapByteOrderMask;
    if (byteOrder != kCGBitmapByteOrder32Little && byteOrder != kCGBitmapByteOrder32Big &&
        byteOrder != kCGBitmapByteOrderDefault) {
        return artwork.coreImage;
    }
    const BOOL littleEndian = byteOrder == kCGBitmapByteOrder32Little;
    const BOOL alphaFirst = alphaInfo == kCGImageAlphaPremultipliedFirst ||
                            alphaInfo == kCGImageAlphaFirst ||
                            alphaInfo == kCGImageAlphaNoneSkipFirst;
    const size_t redOffset = alphaFirst ? (littleEndian ? 2 : 1) : (littleEndian ? 3 : 0);
    const size_t greenOffset = alphaFirst ? (littleEndian ? 1 : 2) : (littleEndian ? 2 : 1);
    const size_t blueOffset = alphaFirst ? (littleEndian ? 0 : 3) : (littleEndian ? 1 : 2);
    const size_t alphaOffset = alphaFirst ? (littleEndian ? 3 : 0) : (littleEndian ? 0 : 3);

    CGDataProviderRef dataProvider = CGImageGetDataProvider(sourceImage);
    CFDataRef sourceData = dataProvider ? CGDataProviderCopyData(dataProvider) : NULL;
    if (!sourceData || CFDataGetLength(sourceData) < (CFIndex)(sourceBytesPerRow * height)) {
        if (sourceData) {
            CFRelease(sourceData);
        }
        return artwork.coreImage;
    }

    const size_t byteCount = bytesPerRow * height;
    NSMutableData *canonicalData = [NSMutableData dataWithLength:byteCount];
    const uint8_t *sourceBytes = CFDataGetBytePtr(sourceData);
    uint8_t *canonicalBytes = canonicalData.mutableBytes;
    for (size_t y = 0; y < height; y++) {
        const uint8_t *sourceRow = sourceBytes + y * sourceBytesPerRow;
        uint8_t *destinationRow = canonicalBytes + y * bytesPerRow;
        for (size_t x = 0; x < width; x++) {
            const uint8_t *sourcePixel = sourceRow + x * 4;
            uint8_t *destinationPixel = destinationRow + x * 4;
            destinationPixel[0] = sourcePixel[redOffset];
            destinationPixel[1] = sourcePixel[greenOffset];
            destinationPixel[2] = sourcePixel[blueOffset];
            destinationPixel[3] =
                alphaMode == P18DimmingAlphaModeOpaque ? 255 : sourcePixel[alphaOffset];
        }
    }
    CFRelease(sourceData);

    P18DimmingParameters parameters = {};
    BOOL computed = P18ComputeDimmingParameters(canonicalData.bytes, width, height, bytesPerRow, 0,
                                                1, 2, 3, alphaMode, &parameters);
    if (!computed || !parameters.isDimmable) {
        return artwork.coreImage;
    }

    NSMutableData *dimmedData = [NSMutableData dataWithLength:byteCount];
    BOOL applied =
        P18ApplyIntelligentDimming(canonicalData.bytes, dimmedData.mutableBytes, byteCount, width,
                                   height, bytesPerRow, 0, 1, 2, 3, alphaMode, &parameters);
    if (!applied) {
        if (error) {
            *error = P18RendererError(22, @"Could not apply intelligent dimming.");
        }
        return nil;
    }

    CGDataProviderRef outputProvider =
        CGDataProviderCreateWithCFData((__bridge CFDataRef)dimmedData);
    if (!outputProvider) {
        if (error) {
            *error = P18RendererError(23, @"Could not create the dimmed image data provider.");
        }
        return nil;
    }
    CGColorSpaceRef colorSpace = CGImageGetColorSpace(sourceImage);
    if (!colorSpace) {
        colorSpace = P18SRGBColorSpace();
    }
    CGBitmapInfo canonicalBitmapInfo =
        kCGBitmapByteOrder32Big |
        (alphaMode == P18DimmingAlphaModePremultiplied
             ? kCGImageAlphaPremultipliedLast
             : (alphaMode == P18DimmingAlphaModeStraight ? kCGImageAlphaLast
                                                         : kCGImageAlphaNoneSkipLast));
    CGImageRef dimmedCGImage =
        CGImageCreate(width, height, 8, 32, bytesPerRow, colorSpace, canonicalBitmapInfo,
                      outputProvider, NULL, false, kCGRenderingIntentRelativeColorimetric);
    CGDataProviderRelease(outputProvider);
    if (!dimmedCGImage) {
        if (error) {
            *error = P18RendererError(23, @"Could not create the dimmed Core Graphics image.");
        }
        return nil;
    }

    CIImage *result = [CIImage imageWithCGImage:dimmedCGImage
                                        options:@{kCIImageColorSpace: (__bridge id)colorSpace}];
    CGImageRelease(dimmedCGImage);
    return result;
}

- (nullable P18IconRenderResult *)renderArtwork:(P18PreparedIconArtwork *)artwork
                                          style:(P18IconImageStyle)style
                                      tintColor:(UIColor *)tintColor
                                          error:(NSError **)error {
    if (!artwork) {
        if (error) {
            *error = P18RendererError(4, @"Prepared artwork is required.");
        }
        return nil;
    }

    if (style < P18IconImageStyleLight || style > P18IconImageStyleTinted) {
        if (error) {
            *error = P18RendererError(13, @"Unknown icon image style.");
        }
        return nil;
    }
    if (style == P18IconImageStyleLight) {
        if (artwork.kind == P18IconArtworkKindTintableLuminanceMask ||
            artwork.kind == P18IconArtworkKindForegroundAlphaMask ||
            artwork.kind == P18IconArtworkKindAdaptiveGrayscaleMask ||
            artwork.kind == P18IconArtworkKindIntelligentDimmedOriginal ||
            artwork.kind == P18IconArtworkKindNativeDarkForegroundAlpha ||
            artwork.kind == P18IconArtworkKindNativeDarkComplete ||
            artwork.kind == P18IconArtworkKindSegmentedDarkForeground) {
            if (error) {
                *error = P18RendererError(
                    14, @"A prepared mask cannot be used as Light source artwork.");
            }
            return nil;
        }
        return [self resultWithImage:artwork.sourceImage
                            fidelity:P18IconRenderFidelityNativeArtwork];
    }
    if (style == P18IconImageStyleDark) {
        if (artwork.kind == P18IconArtworkKindNativeDarkComplete) {
            if (artwork.dimmingPrepared && artwork.dimmingChanged) {
                UIImage *rendered = [self imageFromCIImage:artwork.coreImage
                                                   artwork:artwork
                                                     error:error];
                return rendered
                           ? [self resultWithImage:rendered
                                          fidelity:P18IconRenderFidelityNativeDarkDedicatedDimming]
                           : nil;
            }
            return [self resultWithImage:artwork.sourceImage
                                fidelity:P18IconRenderFidelityNativeArtwork];
        }
        if (artwork.kind == P18IconArtworkKindNativeDarkForegroundAlpha ||
            artwork.kind == P18IconArtworkKindSegmentedDarkForeground) {
            CGRect extent = artwork.coreImage.extent;
            CIImage *background = [self darkBackgroundForPixelSize:extent.size
                                                       pointHeight:artwork.pointSize.height];
            background = [background
                imageByApplyingTransform:CGAffineTransformMakeTranslation(extent.origin.x,
                                                                          extent.origin.y)];
            CIFilter *sourceOver = [CIFilter filterWithName:@"CISourceOverCompositing"];
            [sourceOver setValue:artwork.coreImage forKey:kCIInputImageKey];
            [sourceOver setValue:background forKey:kCIInputBackgroundImageKey];
            CIImage *composed = [sourceOver.outputImage imageByCroppingToRect:extent];
            UIImage *rendered = [self imageFromCIImage:composed artwork:artwork error:error];
            return rendered
                       ? [self
                             resultWithImage:rendered
                                    fidelity:artwork.kind ==
                                                     P18IconArtworkKindSegmentedDarkForeground
                                                 ? P18IconRenderFidelityForegroundMask
                                                 : (artwork.dimmingPrepared
                                                        ? P18IconRenderFidelityNativeDarkForeground
                                                        : P18IconRenderFidelityNeedsDimming)]
                       : nil;
        }
        if (artwork.kind == P18IconArtworkKindIntelligentDimmedOriginal) {
            if (!artwork.dimmingChanged) {
                return [self resultWithImage:artwork.sourceImage
                                    fidelity:P18IconRenderFidelityNativeArtwork];
            }
            UIImage *rendered = [self imageFromCIImage:artwork.coreImage
                                               artwork:artwork
                                                 error:error];
            return rendered ? [self resultWithImage:rendered
                                           fidelity:P18IconRenderFidelityIntelligentDimmingFallback]
                            : nil;
        }
        if (artwork.kind != P18IconArtworkKindOriginal) {
            if (error) {
                *error = P18RendererError(
                    15, @"Dark rendering requires original artwork or a native dark rendition.");
            }
            return nil;
        }
        // The basic preparation API deliberately retains original artwork.
        // Segmentation is performed by the style-specific preparation API.
        return [self resultWithImage:artwork.sourceImage
                            fidelity:P18IconRenderFidelityNeedsSegmentation];
    }
    if (!tintColor || artwork.kind == P18IconArtworkKindNativeDarkComplete ||
        artwork.kind == P18IconArtworkKindNativeDarkForegroundAlpha ||
        artwork.kind == P18IconArtworkKindSegmentedDarkForeground ||
        artwork.kind == P18IconArtworkKindIntelligentDimmedOriginal) {
        if (error) {
            *error = P18RendererError(
                5, @"Tinted rendering requires source artwork and a finite tint color.");
        }
        return nil;
    }

    if (artwork.kind == P18IconArtworkKindTintableLuminanceMask ||
        artwork.kind == P18IconArtworkKindForegroundAlphaMask ||
        artwork.kind == P18IconArtworkKindAdaptiveGrayscaleMask) {
        return [self renderPreparedTint:artwork tintColor:tintColor error:error];
    }
    if (error) {
        *error = P18RendererError(
            19, @"Original artwork must be prepared for Tinted before interactive rendering.");
    }
    return nil;
}

- (nullable P18IconRenderResult *)renderPreparedTint:(P18PreparedIconArtwork *)artwork
                                           tintColor:(UIColor *)tintColor
                                               error:(NSError **)error {
    if (!artwork || !tintColor ||
        (artwork.kind != P18IconArtworkKindTintableLuminanceMask &&
         artwork.kind != P18IconArtworkKindForegroundAlphaMask &&
         artwork.kind != P18IconArtworkKindAdaptiveGrayscaleMask)) {
        if (error) {
            *error = P18RendererError(6, @"Fast tinting requires artwork prepared as a mask.");
        }
        return nil;
    }

    CIColor *color = [self sRGBColorFromUIColor:tintColor];
    if (!color) {
        if (error) {
            *error = P18RendererError(7, @"Tint color must resolve to finite sRGB components.");
        }
        return nil;
    }

    CGRect extent = artwork.coreImage.extent;
    CIImage *background = [self darkBackgroundForPixelSize:extent.size
                                               pointHeight:artwork.pointSize.height];
    CIImage *solid = [CIFilter filterWithName:@"CIConstantColorGenerator"
                          withInputParameters:@{kCIInputColorKey: color}]
                         .outputImage;
    if (!background || !solid) {
        if (error) {
            *error = P18RendererError(8, @"Could not create tint source or dark icon background.");
        }
        return nil;
    }
    background = [background imageByApplyingTransform:CGAffineTransformMakeTranslation(
                                                          extent.origin.x, extent.origin.y)];

    CIImage *composed = nil;
    if (artwork.kind == P18IconArtworkKindTintableLuminanceMask) {
        // ISBlendledTintEffect uses the tintable artwork as a luminance mask.
        CIFilter *blend = [CIFilter filterWithName:@"CIBlendWithMask"];
        [blend setValue:solid forKey:kCIInputImageKey];
        [blend setValue:artwork.coreImage forKey:kCIInputMaskImageKey];
        [blend setValue:background forKey:kCIInputBackgroundImageKey];
        composed = [blend.outputImage imageByCroppingToRect:extent];
    } else if (artwork.kind == P18IconArtworkKindForegroundAlphaMask) {
        // Segmentation output carries foreground coverage in alpha. Source-in
        // preserves soft antialiased edges; source-over places it on the gradient.
        CIFilter *sourceIn = [CIFilter filterWithName:@"CISourceInCompositing"];
        [sourceIn setValue:solid forKey:kCIInputImageKey];
        [sourceIn setValue:artwork.coreImage forKey:kCIInputBackgroundImageKey];
        CIImage *foreground = sourceIn.outputImage;
        CIFilter *sourceOver = [CIFilter filterWithName:@"CISourceOverCompositing"];
        [sourceOver setValue:foreground forKey:kCIInputImageKey];
        [sourceOver setValue:background forKey:kCIInputBackgroundImageKey];
        composed = [sourceOver.outputImage imageByCroppingToRect:extent];
    } else {
        // ISGreyscaleEffect + CIMultiplyCompositing forms a luminance-scaled tint.
        CIFilter *multiply = [CIFilter filterWithName:@"CIMultiplyCompositing"];
        [multiply setValue:solid forKey:kCIInputImageKey];
        [multiply setValue:artwork.coreImage forKey:kCIInputBackgroundImageKey];
        CIImage *colored = [multiply.outputImage imageByCroppingToRect:extent];
        CIFilter *sourceOver = [CIFilter filterWithName:@"CISourceOverCompositing"];
        [sourceOver setValue:colored forKey:kCIInputImageKey];
        [sourceOver setValue:background forKey:kCIInputBackgroundImageKey];
        composed = [sourceOver.outputImage imageByCroppingToRect:extent];
    }
    if (!composed) {
        if (error) {
            *error = P18RendererError(9, @"Core Image did not produce a tinted rendition.");
        }
        return nil;
    }

    UIImage *rendered = [self imageFromCIImage:composed artwork:artwork error:error];
    if (!rendered) {
        return nil;
    }
    P18IconRenderFidelity fidelity;
    switch (artwork.kind) {
    case P18IconArtworkKindTintableLuminanceMask:
        fidelity = P18IconRenderFidelityTintableMask;
        break;
    case P18IconArtworkKindForegroundAlphaMask:
        fidelity = P18IconRenderFidelityForegroundMask;
        break;
    case P18IconArtworkKindAdaptiveGrayscaleMask:
        fidelity = P18IconRenderFidelityAdaptiveGrayscale;
        break;
    default:
        return nil;
    }
    return [self resultWithImage:rendered fidelity:fidelity];
}

- (nullable CIColor *)sRGBColorFromUIColor:(UIColor *)color {
    CGColorRef matched = CGColorCreateCopyByMatchingToColorSpace(
        P18SRGBColorSpace(), kCGRenderingIntentRelativeColorimetric, color.CGColor, NULL);
    if (!matched) {
        return nil;
    }
    CIColor *converted = [CIColor colorWithCGColor:matched];
    CGColorRelease(matched);
    const CGFloat values[] = {converted.red, converted.green, converted.blue, converted.alpha};
    for (NSUInteger index = 0; index < sizeof(values) / sizeof(values[0]); index++) {
        if (!isfinite(values[index])) {
            return nil;
        }
    }
    return converted;
}

- (UIImage *)darkBackgroundForReferenceImage:(UIImage *)reference error:(NSError **)error {
    P18PreparedIconArtwork *artwork = [self prepareImage:reference
                                                    kind:P18IconArtworkKindOriginal
                                                   error:error];
    if (!artwork)
        return nil;
    CIImage *background = [self darkBackgroundForPixelSize:artwork.coreImage.extent.size
                                               pointHeight:artwork.pointSize.height];
    return [self imageFromCIImage:background artwork:artwork error:error];
}

- (CIImage *)darkBackgroundForPixelSize:(CGSize)pixelSize pointHeight:(CGFloat)pointHeight {
    if (!P18FiniteSize(pixelSize) || !isfinite(pointHeight) || pointHeight <= 0.0 ||
        pixelSize.width > 4096.0 || pixelSize.height > 4096.0) {
        return nil;
    }
    NSUInteger width = (NSUInteger)llround(pixelSize.width);
    NSUInteger height = (NSUInteger)llround(pixelSize.height);
    if (width == 0 || height == 0 || width > (16U * 1024U * 1024U) / height) {
        return nil;
    }
    NSString *key = [NSString stringWithFormat:@"%lux%lu-%0.4f", (unsigned long)width,
                                               (unsigned long)height, pointHeight];
    CIImage *cached = [self.backgroundCache objectForKey:key];
    if (cached) {
        return cached;
    }

    Class contextClass = NSClassFromString(@"IFGraphicsContext");
    Class colorClass = NSClassFromString(@"IFColor");
    if (![contextClass respondsToSelector:@selector(bitmapContextWithSize:scale:preset:)] ||
        ![colorClass respondsToSelector:@selector(deviceRGBColorSpace)] ||
        ![CAMediaTimingFunction instancesRespondToSelector:@selector(_solveForInput:)])
        return nil;
    static CAMediaTimingFunction *timingFunction;
    static dispatch_once_t timingOnce;
    dispatch_once(&timingOnce, ^{
        timingFunction = [CAMediaTimingFunction
            functionWithControlPoints:P18GradientControlPoints[0]:P18GradientControlPoints[1
        ]:P18GradientControlPoints[2]:P18GradientControlPoints[3]];
    });
    NSUInteger stopCount = MAX(1, (NSUInteger)(5.0 * pointHeight));
    NSMutableArray *colors = [NSMutableArray arrayWithCapacity:stopCount];
    NSMutableData *locationData = [NSMutableData dataWithLength:stopCount * sizeof(CGFloat)];
    CGFloat *locations = locationData.mutableBytes;
    for (NSUInteger index = 0; index < stopCount; ++index) {
        float location = (float)index / (float)stopCount;
        CGFloat blend = [timingFunction _solveForInput:location];
        CGFloat component = fma(P18GradientEnd, blend, P18GradientStart * (1.0 - blend));
        IFColor *color = [[colorClass alloc] initWithRed:component
                                                   green:component
                                                    blue:component
                                                   alpha:1.0];
        if (!color.cgColor)
            return nil;
        [colors addObject:(__bridge id)color.cgColor];
        locations[index] = location;
    }
    CGFloat scale = pixelSize.height / pointHeight;
    CGSize pointSize = CGSizeMake(pixelSize.width / scale, pointHeight);
    IFGraphicsContext *context = [contextClass bitmapContextWithSize:pointSize
                                                               scale:scale
                                                              preset:0];
    if (!context.cgContext)
        return nil;
    [context clear];
    CGGradientRef gradient = CGGradientCreateWithColors([colorClass deviceRGBColorSpace],
                                                        (__bridge CFArrayRef)colors, locations);
    if (!gradient)
        return nil;
    CGContextDrawLinearGradient(context.cgContext, gradient, CGPointZero,
                                CGPointMake(0.0, pointHeight), 0);
    CGGradientRelease(gradient);
    // IFGraphicsContext returns a temporary IFImage that owns this CGImage.
    CGImageRef image = CGImageRetain(context.image.cgImage);
    if (!image)
        return nil;
    CGColorSpaceRef space = CGImageGetColorSpace(image) ?: P18SRGBColorSpace();
    CIImage *result = [CIImage imageWithCGImage:image
                                        options:@{kCIImageColorSpace: (__bridge id)space}];
    size_t bytesPerRow = CGImageGetBytesPerRow(image);
    CGImageRelease(image);
    if (result)
        [self.backgroundCache setObject:result forKey:key cost:bytesPerRow * height];
    return result;
}

- (nullable UIImage *)imageFromCIImage:(CIImage *)image
                               artwork:(P18PreparedIconArtwork *)artwork
                                 error:(NSError **)error {
    CGRect extent = image.extent;
    if (!P18FiniteSize(extent.size) || extent.size.width > 8192.0 || extent.size.height > 8192.0) {
        if (error) {
            *error = P18RendererError(11, @"Rendered image extent is invalid or too large.");
        }
        return nil;
    }
    CGImageRef output =
        [P18SharedCIContext() createCGImage:image
                                   fromRect:extent
                                     format:artwork.outputFormat
                                 colorSpace:P18OutputColorSpaceForImage(artwork.sourceImage)];
    if (!output) {
        if (error) {
            *error = P18RendererError(12, @"Core Image could not render the final icon.");
        }
        return nil;
    }
    UIImage *result = [UIImage imageWithCGImage:output
                                          scale:artwork.scale
                                    orientation:UIImageOrientationUp];
    CGImageRelease(output);
    return result;
}

- (P18IconRenderResult *)resultWithImage:(UIImage *)image fidelity:(P18IconRenderFidelity)fidelity {
    P18IconRenderResult *result = [P18IconRenderResult new];
    result.image = image;
    result.fidelity = fidelity;
    return result;
}

@end
