#import "P18ConsumerIcons.h"
#import "../icons/P18PreferencePaneArtwork.h"
#import "P18SettingsIconSources.h"

#import "../customization/P18PublishedAppearance.h"
#import "../icons/P18ApplicationIconAssets.h"
#import "../icons/P18IconRenderingCache.h"

#import <stdint.h>

static UIImage *P18StableConsumerArtwork(UIImage *source, NSString *identifier) {
    static NSCache<NSString *, UIImage *> *artwork;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        artwork = [NSCache new];
        artwork.countLimit = 128;
        artwork.totalCostLimit = 8 * 1024 * 1024;
    });
    @synchronized(artwork) {
        UIImage *original = [artwork objectForKey:identifier];
        if (!original) {
            size_t bytes = CGImageGetBytesPerRow(source.CGImage) * CGImageGetHeight(source.CGImage);
            [artwork setObject:source forKey:identifier cost:bytes];
        }
        return original ?: source;
    }
}

static NSString *P18ConsumerImageContentIdentity(CGImageRef image) {
    CGDataProviderRef provider = CGImageGetDataProvider(image);
    CFDataRef data = provider ? CGDataProviderCopyData(provider) : NULL;
    if (!data || CFDataGetLength(data) <= 0 || !CFDataGetBytePtr(data)) {
        // Some providers do not expose backing bytes. Retain the identity fallback
        // for those images; ordinary app icons use data-backed CGImages.
        if (data) {
            CFRelease(data);
        }
        return [NSString stringWithFormat:@"cgimage-%p", image];
    }
    const uint8_t *bytes = CFDataGetBytePtr(data);
    CFIndex length = CFDataGetLength(data);
    uint64_t hash = UINT64_C(14695981039346656037);
    size_t width = CGImageGetWidth(image);
    size_t height = CGImageGetHeight(image);
    size_t bytesPerRow = CGImageGetBytesPerRow(image);
    size_t bytesPerPixel = (CGImageGetBitsPerPixel(image) + 7) / 8;
    size_t pixelBytesPerRow =
        bytesPerPixel && width <= SIZE_MAX / bytesPerPixel ? width * bytesPerPixel : SIZE_MAX;
    if (height && pixelBytesPerRow != SIZE_MAX && bytesPerRow >= pixelBytesPerRow &&
        bytesPerRow <= SIZE_MAX / height && (size_t)length == bytesPerRow * height) {
        for (size_t row = 0; row < height; row++) {
            const uint8_t *rowBytes = bytes + row * bytesPerRow;
            for (size_t column = 0; column < pixelBytesPerRow; column++) {
                hash ^= rowBytes[column];
                hash *= UINT64_C(1099511628211);
            }
        }
    } else {
        for (CFIndex index = 0; index < length; index++) {
            hash ^= bytes[index];
            hash *= UINT64_C(1099511628211);
        }
    }
    CGColorSpaceRef colorSpace = CGImageGetColorSpace(image);
    CFStringRef colorSpaceName = colorSpace ? CGColorSpaceCopyName(colorSpace) : NULL;
    NSString *identity = [NSString
        stringWithFormat:@"%zux%zu/%zu/%zu/%u/%@/%016llx", CGImageGetWidth(image),
                         CGImageGetHeight(image), CGImageGetBytesPerRow(image), (size_t)length,
                         (unsigned int)CGImageGetBitmapInfo(image),
                         colorSpaceName ? (__bridge NSString *)colorSpaceName : @"unknown",
                         (unsigned long long)hash];
    if (colorSpaceName) {
        CFRelease(colorSpaceName);
    }
    CFRelease(data);
    return identity;
}

static UIImage *P18ImageForConsumer(UIImage *source, NSString *sourceIdentifier,
                                    NSString *bundleIdentifier,
                                    P18IconImagePreparation originalArtwork,
                                    NSString *presentationIdentifier, P18DestinationSurface surface,
                                    BOOL renderImmediately, P18ConsumerIconReadyHandler completion,
                                    BOOL *ready, P18PublishedAppearance *appearanceOverride) {
    if (![source isKindOfClass:UIImage.class] || !source.CGImage || source.isSymbolImage ||
        !sourceIdentifier.length || source.renderingMode == UIImageRenderingModeAlwaysTemplate) {
        if (ready) {
            *ready = YES;
        }
        return source;
    }

    P18PublishedAppearance *appearance = appearanceOverride ?: P18ReadPublishedAppearance();
    if (!appearance || appearance.style == P18IconImageStyleLight ||
        (appearance.style == P18IconImageStyleTinted && !appearance.tint)) {
        if (ready) {
            *ready = YES;
        }
        return source;
    }

    UITraitCollection *traits = UITraitCollection.currentTraitCollection;
    if (!traits) {
        traits = UIScreen.mainScreen.traitCollection;
    }
    NSString *identifier =
        [NSString stringWithFormat:@"consumer/%@/%@/%@/%g/%ld/%ld/%ld", sourceIdentifier,
                                   P18ConsumerImageContentIdentity(source.CGImage),
                                   NSStringFromCGSize(source.size), source.scale,
                                   (long)source.imageOrientation, (long)traits.displayGamut,
                                   (long)traits.layoutDirection];
    // Providers may recreate identical CGImages on every request. Content
    // identity keeps those requests on one render/cache entry while new pixels
    // from an app icon change naturally produce a different entry.
    UIImage *artwork = P18StableConsumerArtwork(source, identifier);
    P18IconRenderingCache *cache = P18IconRenderingCache.sharedCache;
    UIColor *tint = appearance.tint ?: UIColor.whiteColor;
    P18IconImagePreparation renderedArtwork;
    if (presentationIdentifier) {
        renderedArtwork = ^UIImage * {
            if (bundleIdentifier &&
                [P18ApplicationIconAssets hasAlternateIconForBundleIdentifier:bundleIdentifier])
                return nil;
            return [P18SystemIconAssets presentationIconForIdentifier:presentationIdentifier
                                                              surface:surface
                                                       referenceImage:artwork
                                                                style:appearance.style
                                                            tintColor:appearance.tint];
        };
    }

    if (renderImmediately) {
        P18IconImagePreparation prepare = [cache preparationForArtwork:artwork
                                                                  mask:artwork
                                                        sourceRevision:0
                                                      bundleIdentifier:bundleIdentifier
                                                                 style:appearance.style
                                                             tintColor:tint
                                                                traits:traits
                                                       originalArtwork:originalArtwork
                                                       renderedArtwork:renderedArtwork];
        UIImage *rendered = prepare();
        if (ready)
            *ready = rendered != nil;
        return rendered ? [rendered imageWithRenderingMode:source.renderingMode] : source;
    }

    UIImage *rendered = [cache imageForArtwork:artwork
                                          mask:artwork
                                    identifier:identifier
                                sourceRevision:0
                              bundleIdentifier:bundleIdentifier
                                         style:appearance.style
                                     tintColor:tint
                                        traits:traits
                               originalArtwork:originalArtwork
                               renderedArtwork:renderedArtwork
                                         ready:ready
                                    completion:completion];
    return rendered && rendered != artwork ? [rendered imageWithRenderingMode:source.renderingMode]
                                           : source;
}

UIImage *P18ConsumerIcon(UIImage *source, NSString *bundleIdentifier,
                         P18ConsumerIconReadyHandler completion, BOOL *ready) {
    return P18ImageForConsumer(source, bundleIdentifier, bundleIdentifier, nil, nil,
                               P18DestinationShareGrid, NO, completion, ready, nil);
}

static UIImage *P18DestinationIcon(UIImage *source, NSString *identifier, BOOL graphic,
                                   P18DestinationSurface surface, BOOL prepareNow,
                                   P18ConsumerIconReadyHandler completion, BOOL *ready,
                                   P18PublishedAppearance *appearanceOverride) {
    BOOL table = surface != P18DestinationShareGrid;
    P18NativeIconFormat format = table ? P18NativeIconFormatTable : P18NativeIconFormatHomeScreen;
    NSString *key = [NSString stringWithFormat:@"%d/%ld/%@", graphic, (long)surface, identifier];
    NSString *presentation =
        graphic || (surface == P18DestinationSettingsTable && [identifier hasPrefix:@"com.apple."])
            ? identifier
            : nil;
    return P18ImageForConsumer(
        source, key, graphic ? nil : identifier,
        ^{
            if (graphic)
                return [P18ApplicationIconAssets unmaskedIconForGraphicType:identifier
                                                                     format:format
                                                             referenceImage:source];
            return
                [P18ApplicationIconAssets unmaskedHomeScreenArtworkForBundleIdentifier:identifier]
                    ?: [P18ApplicationIconAssets unmaskedIconForBundleIdentifier:identifier
                                                                          format:format
                                                                  referenceImage:source];
        },
        presentation, surface, prepareNow, completion, ready, appearanceOverride);
}

UIImage *P18ShareExtensionIcon(UIImage *source, NSString *containingBundleIdentifier, BOOL table) {
    // The slot manager uploads the pixels returned by the extension's worker.
    if (NSThread.isMainThread || !source || !containingBundleIdentifier.length)
        return source;
    return P18DestinationIcon(source, containingBundleIdentifier, NO,
                              table ? P18DestinationShareTable : P18DestinationShareGrid, YES, nil,
                              NULL, nil);
}

UIImage *P18ShareRecipientBadge(UIImage *source, NSString *transportBundleIdentifier) {
    if (!source || !transportBundleIdentifier.length)
        return source;
    BOOL airDrop =
        [transportBundleIdentifier caseInsensitiveCompare:@"com.apple.airdrop"] == NSOrderedSame ||
        [transportBundleIdentifier isEqualToString:@"com.apple.Sharing.AirDrop"];
    if (!airDrop && NSThread.isMainThread)
        return source;
    NSString *identifier = airDrop ? @"com.apple.graphic-icon.airdrop" : transportBundleIdentifier;
    return P18DestinationIcon(source, identifier, airDrop, P18DestinationShareTable, YES, nil, NULL,
                              nil);
}

UIImage *P18PrepareSettingsIcon(UIImage *source, NSString *identifier, UITraitCollection *traits,
                                P18PublishedAppearance *appearance) {
    if (!P18SettingsIconStylingEnabledForIdentifier(identifier))
        return nil;
    P18PublishedAppearance *current = P18ReadPublishedAppearance();
    if (!source.CGImage || !identifier.length || !traits || !appearance || !current ||
        current.state != appearance.state ||
        (appearance.style == P18IconImageStyleTinted && !appearance.tint))
        return nil;
    __block UIImage *image = nil;
    __block BOOL finished = NO;
    [traits performAsCurrentTraitCollection:^{
        if ([identifier isEqualToString:P18OwnSettingsRowIdentifier]) {
            image = P18PreferencePaneSettingsRowIcon(appearance.style, appearance.tint,
                                                     traits.displayScale);
            finished = image != nil;
        } else if ([identifier hasPrefix:P18PreferenceIconPrefix]) {
            image =
                P18ImageForConsumer(source, identifier, nil, nil, nil, P18DestinationSettingsTable,
                                    YES, nil, &finished, appearance);
        } else {
            image =
                P18DestinationIcon(source, identifier, P18IsSystemGraphicType(identifier),
                                   P18DestinationSettingsTable, YES, nil, &finished, appearance);
        }
    }];
    current = P18ReadPublishedAppearance();
    return finished && current && current.state == appearance.state ? image : nil;
}

UIImage *P18ConsumerDestinationIcon(UIImage *source, NSString *identifier, BOOL graphic, BOOL table,
                                    P18ConsumerIconReadyHandler completion, BOOL *ready) {
    return P18DestinationIcon(source, identifier, graphic,
                              table ? P18DestinationShareTable : P18DestinationShareGrid, NO,
                              completion, ready, nil);
}
