#import "../private/P18JailbreakPath.h"
#import "P18SystemIconAssets.h"
#import "P18TintGraphicArtwork.h"
#import "../customization/P18PublishedAppearance.h"

#import <CoreGraphics/CoreGraphics.h>
#import <ImageIO/ImageIO.h>
#import <math.h>

static NSString *P18SystemIconAssetsRoot(void) {
    return P18JailbreakPath(@"/Library/Application Support/Palette18/SystemIcons");
}

BOOL P18IsSystemGraphicType(NSString *identifier) {
    return [identifier hasPrefix:@"com.apple.graphic-icon."] ||
           [identifier hasPrefix:@"com.apple.application-icon."] ||
           [identifier hasPrefix:@"com.apple.AccessibilityUIServer."];
}

static NSString *P18PresentationDirectory(NSString *identifier, P18DestinationSurface surface,
                                          size_t width) {
    if (![identifier hasPrefix:@"com.apple."] ||
        ![identifier isEqualToString:identifier.lastPathComponent])
        return nil;
    BOOL graphic = P18IsSystemGraphicType(identifier);
    if (!graphic && !P18IOS18IconAssetsAreActive())
        return nil;
    NSString *root = P18SystemIconAssetsRoot();
    if (graphic)
        root = [root stringByAppendingPathComponent:@"GraphicIcons"];
    NSString *directory = [[root stringByAppendingPathComponent:identifier]
        stringByAppendingPathComponent:surface == P18DestinationShareGrid ? @"HomeScreen"
                                                                          : @"TableUI"];
    if (surface == P18DestinationSettingsTable && width) {
        return [directory stringByAppendingPathComponent:[NSString stringWithFormat:@"%zu", width]];
    }
    return [identifier isEqualToString:@"com.apple.graphic-icon.airdrop"] ? directory : nil;
}

@implementation P18SystemIconAssets

+ (UIImage *)settingsIconForType:(NSString *)identifier
                           style:(P18IconImageStyle)style
                           scale:(CGFloat)scale {
    if (scale != 2 && scale != 3)
        return nil;
    if (style != P18IconImageStyleLight && style != P18IconImageStyleDark)
        return nil;
    NSString *directory =
        P18PresentationDirectory(identifier, P18DestinationSettingsTable, (size_t)(29 * scale));
    if (!directory)
        return nil;
    static NSCache<NSString *, id> *cache;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        cache = [NSCache new];
        cache.countLimit = 160;
    });
    NSString *path =
        [directory stringByAppendingPathComponent:style == P18IconImageStyleLight ? @"light.png"
                                                                                  : @"dark.png"];
    id cached = [cache objectForKey:path];
    if (cached)
        return cached == NSNull.null ? nil : cached;
    UIImage *image = [UIImage imageWithContentsOfFile:path];
    if (!image.CGImage) {
        [cache setObject:NSNull.null forKey:path];
        return nil;
    }
    UIImage *baseline = [UIImage imageWithCGImage:image.CGImage
                                            scale:scale
                                      orientation:UIImageOrientationUp];
    [cache setObject:baseline forKey:path];
    return baseline;
}

+ (UIImage *)presentationIconForIdentifier:(NSString *)identifier
                                   surface:(P18DestinationSurface)surface
                            referenceImage:(UIImage *)reference
                                     style:(P18IconImageStyle)style
                                 tintColor:(UIColor *)tintColor {
    if (!reference.CGImage)
        return nil;
    NSString *directory =
        P18PresentationDirectory(identifier, surface, CGImageGetWidth(reference.CGImage));
    if (!directory)
        return nil;
    if (style == P18IconImageStyleDark) {
        UIImage *dark = [UIImage
            imageWithContentsOfFile:[directory stringByAppendingPathComponent:@"dark.png"]];
        return dark.CGImage ? [UIImage imageWithCGImage:dark.CGImage
                                                  scale:reference.scale
                                            orientation:UIImageOrientationUp]
                            : nil;
    }
    if (style == P18IconImageStyleTinted && tintColor) {
        UIImage *black = [UIImage
            imageWithContentsOfFile:[directory stringByAppendingPathComponent:@"tint-black.png"]];
        UIImage *white = [UIImage
            imageWithContentsOfFile:[directory stringByAppendingPathComponent:@"tint-white.png"]];
        return P18TintGraphicArtwork(black, white, tintColor, reference.scale);
    }
    return nil;
}

+ (nullable UIImage *)imageForBundleIdentifier:(NSString *)bundleIdentifier
                                    appearance:(P18SystemIconAssetAppearance)appearance {
    return [self imageForBundleIdentifier:bundleIdentifier appearance:appearance traits:nil];
}

+ (nullable UIImage *)imageForBundleIdentifier:(NSString *)bundleIdentifier
                                    appearance:(P18SystemIconAssetAppearance)appearance
                                        traits:(UITraitCollection *)traits {
    return [self imageForBundleIdentifier:bundleIdentifier
                               appearance:appearance
                           referenceImage:nil
                                   traits:traits];
}

+ (nullable UIImage *)imageForBundleIdentifier:(NSString *)bundleIdentifier
                                    appearance:(P18SystemIconAssetAppearance)appearance
                                referenceImage:(UIImage *)reference
                                        traits:(UITraitCollection *)traits {
    if (!P18IOS18IconAssetsAreActive() || ![bundleIdentifier isKindOfClass:NSString.class] ||
        bundleIdentifier.length == 0 || bundleIdentifier.length > 255 ||
        ![bundleIdentifier rangeOfString:@"^[A-Za-z0-9]+(?:[.-][A-Za-z0-9]+)*$"
                                 options:NSRegularExpressionSearch]
             .length ||
        (appearance != P18SystemIconAssetAppearanceDark &&
         appearance != P18SystemIconAssetAppearanceTintable)) {
        return nil;
    }

    NSString *baseName = appearance == P18SystemIconAssetAppearanceDark ? @"dark" : @"tintable";
    BOOL usesP3 = traits.displayGamut == UIDisplayGamutP3;
    BOOL isRightToLeft = traits.layoutDirection == UITraitEnvironmentLayoutDirectionRightToLeft;
    NSMutableArray<NSString *> *suffixes = [NSMutableArray arrayWithCapacity:4];
    if (usesP3 && isRightToLeft) {
        [suffixes addObjectsFromArray:@[@"-p3-rtl", @"-rtl", @"-p3"]];
    } else if (usesP3) {
        [suffixes addObject:@"-p3"];
    } else if (isRightToLeft) {
        [suffixes addObject:@"-rtl"];
    }
    [suffixes addObject:@""];
    NSMutableArray<NSString *> *stems = [NSMutableArray array];
    CGFloat pixels = round(reference.size.width * reference.scale);
    if (isfinite(pixels) && pixels >= 1 && pixels <= 4096) {
        if (traits.userInterfaceIdiom == UIUserInterfaceIdiomPad) {
            [stems addObject:[NSString stringWithFormat:@"%@-ipad-%.0f", baseName, pixels]];
        }
        [stems addObject:[NSString stringWithFormat:@"%@-%.0f", baseName, pixels]];
    }
    [stems addObject:baseName];
    NSMutableArray<NSString *> *renditionNames = [NSMutableArray array];
    for (NSString *stem in stems) {
        for (NSString *suffix in suffixes) {
            [renditionNames addObject:[NSString stringWithFormat:@"%@%@.png", stem, suffix]];
        }
    }

    NSURL *root = [NSURL fileURLWithPath:P18SystemIconAssetsRoot() isDirectory:YES];
    NSURL *directory = [root URLByAppendingPathComponent:bundleIdentifier isDirectory:YES];
    for (NSString *name in renditionNames) {
        NSURL *file = [directory URLByAppendingPathComponent:name isDirectory:NO];
        NSData *data = [NSData dataWithContentsOfURL:file
                                             options:NSDataReadingMappedIfSafe
                                               error:nil];
        if (data.length == 0) {
            continue;
        }
        CGImageSourceRef source = CGImageSourceCreateWithData((__bridge CFDataRef)data, NULL);
        if (!source) {
            continue;
        }
        CGImageRef image = CGImageSourceCreateImageAtIndex(source, 0, NULL);
        CFRelease(source);
        if (!image) {
            continue;
        }
        UIImage *result = [UIImage imageWithCGImage:image
                                              scale:1.0
                                        orientation:UIImageOrientationUp];
        CGImageRelease(image);
        return result;
    }
    return nil;
}

+ (nullable UIImage *)clockNumbersImageForReferenceImage:(UIImage *)reference
                                         numberingSystem:(NSString *)numberingSystem {
    if (!P18IOS18IconAssetsAreActive() || ![reference isKindOfClass:UIImage.class] ||
        !reference.CGImage || !isfinite(reference.scale) || reference.scale <= 0.0) {
        return nil;
    }

    // The native selector gives Arabic and Devanagari dedicated name prefixes;
    // every other numbering system uses the unqualified ClockIconNumbers set.
    NSString *stem = @"clock";
    if ([numberingSystem isEqualToString:@"arab"]) {
        stem = @"clock-arabic";
    } else if ([numberingSystem isEqualToString:@"deva"]) {
        stem = @"clock-devanagari";
    }

    size_t pixelWidth = CGImageGetWidth(reference.CGImage);
    size_t pixelHeight = CGImageGetHeight(reference.CGImage);
    CGFloat pointWidth = reference.size.width;
    if (!pixelWidth || pixelWidth != pixelHeight || pixelWidth > 4096 || !isfinite(pointWidth) ||
        pointWidth <= 0.0) {
        return nil;
    }

    NSString *sizeSuffix = nil;
    // SBHClockApplicationIconImageView selects its ClockIconNumbers rendition
    // from SBIconImageInfo.size.width using these same native breakpoints.
    if (pointWidth < 76.0) {
        sizeSuffix = @"-60";
    } else if (pointWidth < 83.0) {
        sizeSuffix = @"-76";
    } else if (pointWidth < 100.0) {
        sizeSuffix = @"-83";
    }

    NSMutableArray<NSString *> *names = [NSMutableArray arrayWithCapacity:2];
    if (sizeSuffix) {
        [names addObject:[NSString stringWithFormat:@"%@%@.png", stem, sizeSuffix]];
    }
    [names addObject:[NSString stringWithFormat:@"%@.png", stem]];

    NSURL *directory = [[NSURL fileURLWithPath:P18SystemIconAssetsRoot()
                                   isDirectory:YES] URLByAppendingPathComponent:@"ClockNumbers"
                                                                    isDirectory:YES];
    for (NSString *name in names) {
        NSURL *file = [directory URLByAppendingPathComponent:name isDirectory:NO];
        NSData *data = [NSData dataWithContentsOfURL:file
                                             options:NSDataReadingMappedIfSafe
                                               error:nil];
        if (data.length == 0) {
            continue;
        }
        CGImageSourceRef source = CGImageSourceCreateWithData((__bridge CFDataRef)data, NULL);
        if (!source) {
            continue;
        }
        CGImageRef image = CGImageSourceCreateImageAtIndex(source, 0, NULL);
        CFRelease(source);
        if (!image) {
            continue;
        }
        UIImage *result = [UIImage imageWithCGImage:image
                                              scale:reference.scale
                                        orientation:UIImageOrientationUp];
        CGImageRelease(image);
        return result;
    }
    return nil;
}

@end
