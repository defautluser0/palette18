#import "P18IconRenderingCache.h"
#import "P18ApplicationIconAssets.h"
#import "P18SystemIconAssets.h"
#import "../customization/P18PublishedAppearance.h"

#import <objc/runtime.h>
#import <math.h>
#import <stdint.h>
#import <string.h>

@interface P18IconRenderingRequest : NSObject
@property (nonatomic, strong) UIImage *artwork;
@property (nonatomic, strong) UIImage *mask;
@property (nonatomic, copy) NSString *bundleIdentifier;
@property (nonatomic) P18IconImageStyle style;
@property (nonatomic, strong) UIColor *tintColor;
@property (nonatomic, strong) UITraitCollection *traits;
@property (nonatomic) BOOL usesIOS18IconAssets;
@property (nonatomic, copy) NSString *preparedKey;
@property (nonatomic, copy) NSString *presentationKey;
@property (nonatomic, copy) NSString *outputKey;
@property (nonatomic, copy) P18IconImagePreparation originalArtwork;
@property (nonatomic, copy) P18IconImagePreparation renderedArtwork;
@end
@implementation P18IconRenderingRequest
@end

@interface P18IconRenderingWork : NSObject
@property (nonatomic, strong) P18IconRenderingRequest *latestRequest;
@property (nonatomic, readonly) NSMutableArray<dispatch_block_t> *completions;
@property (nonatomic, weak) NSBlockOperation *operation;
@property (nonatomic) NSUInteger revision;
@property (nonatomic) NSUInteger order;
@end
@implementation P18IconRenderingWork
- (instancetype)init {
    self = [super init];
    if (self)
        _completions = [NSMutableArray array];
    return self;
}
@end

@interface P18IconPreparedEntry : NSObject
@property (nonatomic, strong) P18PreparedIconArtwork *prepared;
@end
@implementation P18IconPreparedEntry
@end

@interface P18IconRenderedEntry : NSObject
@property (nonatomic, strong) UIImage *image;
@property (nonatomic, copy) NSString *presentationKey;
@property (nonatomic) NSUInteger cost;
@end
@implementation P18IconRenderedEntry
@end

static char P18ImageIdentityAssociationKey;

static NSString *P18StableUIImageIdentity(UIImage *image) {
    // Cache entries can outlive native cache wrappers. A per-object token avoids
    // stale hits if an evicted CGImage's address is later reused.
    @synchronized(image) {
        NSString *identity = objc_getAssociatedObject(image, &P18ImageIdentityAssociationKey);
        if (!identity) {
            identity = NSUUID.UUID.UUIDString;
            objc_setAssociatedObject(image, &P18ImageIdentityAssociationKey, identity,
                                     OBJC_ASSOCIATION_COPY_NONATOMIC);
        }
        return identity;
    }
}

static NSString *P18ImageIdentity(UIImage *image) {
    if (!image) {
        return @"none";
    }
    uint64_t scale;
    double value = image.scale;
    memcpy(&scale, &value, sizeof(scale));
    return [NSString stringWithFormat:@"%@/%016llx/%ld/%@", P18StableUIImageIdentity(image),
                                      (unsigned long long)scale, (long)image.imageOrientation,
                                      NSStringFromCGSize(image.size)];
}

static NSString *P18TintIdentity(UIColor *color) {
    CGFloat red = 1, green = 1, blue = 1, alpha = 1;
    if (![color getRed:&red green:&green blue:&blue alpha:&alpha]) {
        CGFloat white;
        if ([color getWhite:&white alpha:&alpha]) {
            red = green = blue = white;
        }
    }
    double components[] = {red, green, blue, alpha};
    uint64_t bits[4];
    memcpy(bits, components, sizeof(bits));
    return [NSString stringWithFormat:@"%016llx%016llx%016llx%016llx", (unsigned long long)bits[0],
                                      (unsigned long long)bits[1], (unsigned long long)bits[2],
                                      (unsigned long long)bits[3]];
}

static NSUInteger P18ImageCost(UIImage *image) {
    if (image.CGImage) {
        size_t rowBytes = CGImageGetBytesPerRow(image.CGImage);
        size_t height = CGImageGetHeight(image.CGImage);
        return height && rowBytes <= NSUIntegerMax / height ? rowBytes * height : NSUIntegerMax;
    }
    double cost = image.size.width * image.size.height * image.scale * image.scale * 4.0;
    return isfinite(cost) && cost > 0 && cost < (double)NSUIntegerMax ? (NSUInteger)cost
                                                                      : NSUIntegerMax;
}

static UIImage *P18DrawArtwork(UIImage *image, UIImage *reference, UIImage *mask) {
    double pixelWidth = round(reference.size.width * reference.scale);
    double pixelHeight = round(reference.size.height * reference.scale);
    if (!image.CGImage || !isfinite(pixelWidth) || !isfinite(pixelHeight) || pixelWidth < 1 ||
        pixelHeight < 1 || pixelWidth > 4096 || pixelHeight > 4096) {
        return nil;
    }
    CGColorSpaceRef space = CGImageGetColorSpace(image.CGImage);
    CGColorSpaceRef fallback = NULL;
    if (!space || CGColorSpaceGetModel(space) != kCGColorSpaceModelRGB) {
        fallback = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
        space = fallback;
    }
    BOOL extended = CGImageGetBitsPerComponent(image.CGImage) > 8;
    CGBitmapInfo info =
        kCGImageAlphaPremultipliedLast |
        (extended ? kCGBitmapFloatComponents | kCGBitmapByteOrder16Host : kCGBitmapByteOrder32Big);
    CGContextRef context = CGBitmapContextCreate(NULL, (size_t)pixelWidth, (size_t)pixelHeight,
                                                 extended ? 16 : 8, 0, space, info);
    if (fallback) {
        CGColorSpaceRelease(fallback);
    }
    if (!context) {
        return nil;
    }
    CGRect rect = CGRectMake(0, 0, pixelWidth, pixelHeight);
    CGContextSetInterpolationQuality(context, kCGInterpolationHigh);
    CGContextDrawImage(context, rect, image.CGImage);
    if (mask.CGImage) {
        CGContextSetBlendMode(context, kCGBlendModeDestinationIn);
        CGContextDrawImage(context, rect, mask.CGImage);
    }
    CGImageRef output = CGBitmapContextCreateImage(context);
    CGContextRelease(context);
    if (!output) {
        return nil;
    }
    UIImage *result = [UIImage imageWithCGImage:output
                                          scale:reference.scale
                                    orientation:UIImageOrientationUp];
    CGImageRelease(output);
    return result;
}

static UIImage *P18NormalizeArtwork(UIImage *image, UIImage *reference) {
    if (CGSizeEqualToSize(image.size, reference.size) && image.scale == reference.scale &&
        image.imageOrientation == UIImageOrientationUp) {
        return image;
    }
    return P18DrawArtwork(image, reference, nil);
}

static UIImage *P18ApplyNativeMask(UIImage *image, UIImage *mask) {
    return mask ? P18DrawArtwork(image, mask, mask) : image;
}

static NSString *P18RenderedIconKey(NSString *presentationKey, P18IconImageStyle style,
                                    UIColor *tintColor) {
    return [NSString
        stringWithFormat:@"%@/%@", presentationKey,
                         style == P18IconImageStyleTinted ? P18TintIdentity(tintColor) : @""];
}

static P18IconRenderingRequest *
P18RenderingRequest(UIImage *artwork, UIImage *mask, NSUInteger sourceRevision,
                    NSString *bundleIdentifier, P18IconImageStyle style, UIColor *tintColor,
                    UITraitCollection *traits, P18IconImagePreparation originalArtwork,
                    P18IconImagePreparation renderedArtwork) {
    P18IconRenderingRequest *request = [P18IconRenderingRequest new];
    request.artwork = artwork;
    request.mask = mask;
    request.style = style;
    request.tintColor = tintColor;
    request.bundleIdentifier = bundleIdentifier;
    request.traits = traits;
    request.usesIOS18IconAssets = style != P18IconImageStyleLight && P18IOS18IconAssetsAreActive();
    request.originalArtwork = originalArtwork;
    request.renderedArtwork = renderedArtwork;
    request.preparedKey = [NSString
        stringWithFormat:@"%lu/%@/%@/%ld/%ld/%ld/%ld/%d/%d/%d", (unsigned long)sourceRevision,
                         P18ImageIdentity(artwork), bundleIdentifier ?: @"", (long)style,
                         (long)traits.userInterfaceIdiom, (long)traits.displayGamut,
                         (long)traits.layoutDirection, originalArtwork != nil,
                         renderedArtwork != nil, request.usesIOS18IconAssets];
    request.presentationKey =
        [NSString stringWithFormat:@"%@/%@", request.preparedKey, P18ImageIdentity(mask)];
    request.outputKey = P18RenderedIconKey(request.presentationKey, style, tintColor);
    return request;
}

@interface P18IconRenderingCache ()
@property (nonatomic, strong) NSCache<NSString *, P18IconPreparedEntry *> *prepared;
@property (nonatomic, strong) NSCache<NSString *, P18IconPreparedEntry *> *preparedTint;
@property (nonatomic, strong) NSCache<NSString *, P18IconRenderedEntry *> *renderedDark;
@property (nonatomic, strong) NSCache<NSString *, P18IconRenderedEntry *> *renderedTint;
@property (nonatomic, strong) NSCache<NSString *, P18IconRenderedEntry *> *latest;
@property (nonatomic, strong) NSOperationQueue *queue;
@property (nonatomic, strong) NSOperationQueue *previewQueue;
@property (nonatomic, strong) NSLock *lock;
@property (nonatomic, strong) NSMutableDictionary<NSString *, P18IconRenderingWork *> *pending;
@property (nonatomic) NSUInteger nextOrder;
@end

@implementation P18IconRenderingCache

+ (instancetype)sharedCache {
    static P18IconRenderingCache *cache;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        cache = [self new];
    });
    return cache;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _prepared = [NSCache new];
        _prepared.totalCostLimit = 16 * 1024 * 1024;
        _prepared.countLimit = 128;
        // A new hue reuses the same mask. Keep the Home Screen's masks warm
        // independently of Dark artwork and short-lived rendered colors.
        _preparedTint = [NSCache new];
        _preparedTint.totalCostLimit = 40 * 1024 * 1024;
        _preparedTint.countLimit = 128;
        _renderedDark = [NSCache new];
        _renderedDark.totalCostLimit = 32 * 1024 * 1024;
        _renderedDark.countLimit = 256;
        _renderedTint = [NSCache new];
        _renderedTint.totalCostLimit = 32 * 1024 * 1024;
        _renderedTint.countLimit = 256;
        _latest = [NSCache new];
        _latest.totalCostLimit = 32 * 1024 * 1024;
        _latest.countLimit = 256;
        _pending = [NSMutableDictionary new];
        _lock = [NSLock new];
        _queue = [NSOperationQueue new];
        _queue.name = @"moe.sayaome.palette18.icon-rendering";
        _queue.maxConcurrentOperationCount = 1;
        _queue.qualityOfService = NSQualityOfServiceUserInitiated;
        _previewQueue = [NSOperationQueue new];
        _previewQueue.name = @"moe.sayaome.palette18.icon-preview";
        _previewQueue.maxConcurrentOperationCount = 1;
        _previewQueue.qualityOfService = NSQualityOfServiceUserInitiated;
    }
    return self;
}

- (NSCache<NSString *, P18IconRenderedEntry *> *)renderedCacheForStyle:(P18IconImageStyle)style {
    // New slider positions replace cached tint variants without evicting Dark.
    return style == P18IconImageStyleDark ? self.renderedDark : self.renderedTint;
}

- (UIImage *)imageForArtwork:(UIImage *)artwork
                        mask:(UIImage *)mask
                  identifier:(NSString *)identifier
              sourceRevision:(NSUInteger)sourceRevision
            bundleIdentifier:(NSString *)bundleIdentifier
                       style:(P18IconImageStyle)style
                   tintColor:(UIColor *)tintColor
                      traits:(UITraitCollection *)traits
                       ready:(BOOL *)ready
                  completion:(dispatch_block_t)completion {
    return [self imageForArtwork:artwork
                            mask:mask
                      identifier:identifier
                  sourceRevision:sourceRevision
                bundleIdentifier:bundleIdentifier
                           style:style
                       tintColor:tintColor
                          traits:traits
                 originalArtwork:nil
                 renderedArtwork:nil
                           ready:ready
                      completion:completion];
}

- (UIImage *)imageForArtwork:(UIImage *)artwork
                        mask:(UIImage *)mask
                  identifier:(NSString *)identifier
              sourceRevision:(NSUInteger)sourceRevision
            bundleIdentifier:(NSString *)bundleIdentifier
                       style:(P18IconImageStyle)style
                   tintColor:(UIColor *)tintColor
                      traits:(UITraitCollection *)traits
             originalArtwork:(P18IconImagePreparation)originalArtwork
             renderedArtwork:(P18IconImagePreparation)renderedArtwork
                       ready:(BOOL *)ready
                  completion:(dispatch_block_t)completion {
    UIImage *nativeImage = mask ?: artwork;
    if (ready)
        *ready = style == P18IconImageStyleLight;
    if (!artwork || !identifier.length) {
        return nativeImage;
    }
    P18IconRenderingRequest *request =
        P18RenderingRequest(artwork, mask, sourceRevision, bundleIdentifier, style, tintColor,
                            traits, originalArtwork, renderedArtwork);
    // Keep Dark and Tinted preparation independent while letting rapid tint
    // slider updates replace the previous Tint request for this icon.
    NSString *workKey = [NSString
        stringWithFormat:@"%@/%ld/%@", identifier, (long)style, mask ? @"masked" : @"unmasked"];
    [self.lock lock];
    P18IconRenderingWork *work = self.pending[workKey];
    P18IconRenderedEntry *cached =
        [[self renderedCacheForStyle:style] objectForKey:request.outputKey];
    if (style != P18IconImageStyleLight && cached) {
        if (ready)
            *ready = YES;
        if (completion) {
            // A preview can populate the cache while other views await this same output.
            if (work && ![work.latestRequest.outputKey isEqualToString:request.outputKey]) {
                [work.operation cancel];
                [work.completions removeAllObjects];
                [self.pending removeObjectForKey:workKey];
            }
            [self.latest setObject:cached forKey:workKey cost:cached.cost];
        }
        [self.lock unlock];
        return cached.image;
    }

    P18IconRenderedEntry *latest = [self.latest objectForKey:workKey];
    // Keep the previous tint on screen while a newer slider value is rendered.
    // The presentation key verifies the source, mask, style and traits, so a
    // reused view or changed icon silhouette never shows an unrelated result.
    UIImage *pendingImage = [latest.presentationKey isEqualToString:request.presentationKey]
                                ? latest.image
                                : nativeImage;
    if (work) {
        if (![work.latestRequest.outputKey isEqualToString:request.outputKey]) {
            // Background preparation must not replace a newer interactive tint.
            if (!completion && work.completions.count) {
                [self.lock unlock];
                return pendingImage;
            }
            [work.completions removeAllObjects];
            work.latestRequest = request;
            work.revision++;
        }
        if (completion && [work.completions indexOfObjectIdenticalTo:completion] == NSNotFound)
            [work.completions addObject:[completion copy]];
        if (NSThread.isMainThread) {
            work.operation.queuePriority = NSOperationQueuePriorityHigh;
        }
        [self.lock unlock];
        return pendingImage;
    }
    if (style == P18IconImageStyleLight) {
        [self.lock unlock];
        return nativeImage;
    }
    if (self.pending.count >= 256) {
        NSString *oldestKey = nil;
        P18IconRenderingWork *oldest = nil;
        for (NSString *candidateKey in self.pending) {
            P18IconRenderingWork *candidate = self.pending[candidateKey];
            if (candidate.operation.executing) {
                continue;
            }
            BOOL lowerPriority = candidate.operation.queuePriority < oldest.operation.queuePriority;
            if (!oldest || lowerPriority ||
                (candidate.operation.queuePriority == oldest.operation.queuePriority &&
                 candidate.order < oldest.order)) {
                oldest = candidate;
                oldestKey = candidateKey;
            }
        }
        if (!oldest || (!NSThread.isMainThread &&
                        oldest.operation.queuePriority == NSOperationQueuePriorityHigh)) {
            [self.lock unlock];
            return pendingImage;
        }
        [oldest.operation cancel];
        oldest.latestRequest = nil;
        [oldest.completions removeAllObjects];
        [self.pending removeObjectForKey:oldestKey];
    }
    work = [P18IconRenderingWork new];
    work.order = self.nextOrder++;
    work.latestRequest = request;
    if (completion)
        [work.completions addObject:[completion copy]];
    self.pending[workKey] = work;
    NSBlockOperation *operation = [NSBlockOperation blockOperationWithBlock:^{
        [self processWork:work key:workKey];
    }];
    operation.queuePriority =
        NSThread.isMainThread ? NSOperationQueuePriorityHigh : NSOperationQueuePriorityNormal;
    work.operation = operation;
    [self.lock unlock];
    [self.queue addOperation:operation];
    return pendingImage;
}

- (P18IconImagePreparation)preparationForArtwork:(UIImage *)artwork
                                            mask:(UIImage *)mask
                                  sourceRevision:(NSUInteger)sourceRevision
                                bundleIdentifier:(NSString *)bundleIdentifier
                                           style:(P18IconImageStyle)style
                                       tintColor:(UIColor *)tintColor
                                          traits:(UITraitCollection *)traits {
    return [self preparationForArtwork:artwork
                                  mask:mask
                        sourceRevision:sourceRevision
                      bundleIdentifier:bundleIdentifier
                                 style:style
                             tintColor:tintColor
                                traits:traits
                       originalArtwork:nil
                       renderedArtwork:nil];
}

- (P18IconImagePreparation)preparationForArtwork:(UIImage *)artwork
                                            mask:(UIImage *)mask
                                  sourceRevision:(NSUInteger)sourceRevision
                                bundleIdentifier:(NSString *)bundleIdentifier
                                           style:(P18IconImageStyle)style
                                       tintColor:(UIColor *)tintColor
                                          traits:(UITraitCollection *)traits
                                 originalArtwork:(P18IconImagePreparation)originalArtwork
                                 renderedArtwork:(P18IconImagePreparation)renderedArtwork {
    P18IconRenderingRequest *request =
        P18RenderingRequest(artwork, mask, sourceRevision, bundleIdentifier, style, tintColor,
                            traits, originalArtwork, renderedArtwork);
    return ^{
        UIImage *image = [self renderRequest:request];
        if (image)
            [self storeRenderedImage:image
                     presentationKey:request.presentationKey
                           outputKey:request.outputKey
                               style:request.style];
        return image;
    };
}

- (NSOperation *)prepareImages:(NSArray<P18IconImagePreparation> *)preparations
                    completion:(void (^)(NSArray<UIImage *> *))completion {
    if (!preparations.count) {
        dispatch_async(dispatch_get_main_queue(), ^{
            completion(@[]);
        });
        return nil;
    }
    NSBlockOperation *operation = [NSBlockOperation new];
    __weak NSBlockOperation *weakOperation = operation;
    [operation addExecutionBlock:^{
        NSBlockOperation *batch = weakOperation;
        NSMutableArray<UIImage *> *images = [NSMutableArray arrayWithCapacity:preparations.count];
        for (P18IconImagePreparation prepare in preparations) {
            if (batch.cancelled)
                return;
            @autoreleasepool {
                UIImage *image = prepare();
                // A source can disappear between collection and rendering.
                // Publish the rest, and let native invalidation retry that icon.
                if (image)
                    [images addObject:image];
            }
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            completion(images);
        });
    }];
    operation.queuePriority = NSOperationQueuePriorityVeryHigh;
    [self.previewQueue addOperation:operation];
    return operation;
}

- (P18IconRenderedEntry *)storeRenderedImage:(UIImage *)image
                             presentationKey:(NSString *)presentationKey
                                   outputKey:(NSString *)outputKey
                                       style:(P18IconImageStyle)style {
    P18IconRenderedEntry *entry = [P18IconRenderedEntry new];
    entry.image = image;
    entry.presentationKey = presentationKey;
    entry.cost = P18ImageCost(image);
    [[self renderedCacheForStyle:style] setObject:entry forKey:outputKey cost:entry.cost];
    return entry;
}

- (UIImage *)renderRequest:(P18IconRenderingRequest *)request {
    UIImage *nativeImage = request.mask ?: request.artwork;
    if (request.style == P18IconImageStyleLight) {
        return nativeImage;
    }
    if (request.usesIOS18IconAssets != P18IOS18IconAssetsAreActive())
        return nil;
    NSCache<NSString *, P18IconRenderedEntry *> *renderedCache =
        [self renderedCacheForStyle:request.style];
    P18IconRenderedEntry *cached = [renderedCache objectForKey:request.outputKey];
    if (cached)
        return cached.image;
    if (request.renderedArtwork) {
        UIImage *rendered = request.renderedArtwork();
        UIImage *normalized = rendered ? P18NormalizeArtwork(rendered, nativeImage) : nil;
        if (normalized)
            return request.usesIOS18IconAssets == P18IOS18IconAssetsAreActive() ? normalized : nil;
    }
    NSString *unmaskedPresentationKey = nil, *unmaskedOutputKey = nil;
    if (request.mask) {
        // The native launch transition requests the square, unmasked artwork.
        // It shares the same rendered pixels as the grid image before masking.
        unmaskedPresentationKey = [request.preparedKey stringByAppendingString:@"/none"];
        unmaskedOutputKey =
            P18RenderedIconKey(unmaskedPresentationKey, request.style, request.tintColor);
        P18IconRenderedEntry *unmasked = [renderedCache objectForKey:unmaskedOutputKey];
        if (unmasked)
            return P18ApplyNativeMask(unmasked.image, request.mask);
    }
    NSCache<NSString *, P18IconPreparedEntry *> *preparedCache =
        request.style == P18IconImageStyleTinted ? self.preparedTint : self.prepared;
    P18IconPreparedEntry *entry = [preparedCache objectForKey:request.preparedKey];
    P18IconRenderer *renderer = P18IconRenderer.sharedRenderer;
    if (!entry) {
        UIImage *input = request.artwork;
        P18IconArtworkKind kind = P18IconArtworkKindOriginal;
        if (request.bundleIdentifier.length) {
            P18SystemIconAssetAppearance appearance = request.style == P18IconImageStyleDark
                                                          ? P18SystemIconAssetAppearanceDark
                                                          : P18SystemIconAssetAppearanceTintable;
            BOOL alternate = [P18ApplicationIconAssets
                hasAlternateIconForBundleIdentifier:request.bundleIdentifier];
            UIImage *asset =
                alternate ? nil
                          : [P18SystemIconAssets imageForBundleIdentifier:request.bundleIdentifier
                                                               appearance:appearance
                                                           referenceImage:input
                                                                   traits:request.traits];
            if (!asset) {
                asset = [P18ApplicationIconAssets imageForBundleIdentifier:request.bundleIdentifier
                                                                appearance:appearance
                                                            referenceImage:input
                                                                    traits:request.traits];
            }
            UIImage *normalized = asset ? P18NormalizeArtwork(asset, input) : nil;
            if (normalized) {
                input = normalized;
                kind = request.style == P18IconImageStyleDark
                           ? P18IconArtworkKindNativeDarkForegroundAlpha
                           : P18IconArtworkKindTintableLuminanceMask;
            }
        }
        if (kind == P18IconArtworkKindOriginal && request.originalArtwork) {
            UIImage *unmasked = request.originalArtwork();
            if (unmasked.CGImage)
                input = unmasked;
        }
        // The 22A3354 IconServices feature-flags domain enables dimming of
        // dedicated Dark art. The iOS 16 host has no corresponding flag.
        P18PreparedIconArtwork *prepared = [renderer prepareImage:input
                                                             kind:kind
                                                         forStyle:request.style
                                           dimDedicatedDarkAssets:YES
                                                            error:nil];
        if (!prepared || request.usesIOS18IconAssets != P18IOS18IconAssetsAreActive()) {
            return nil;
        }
        entry = [P18IconPreparedEntry new];
        entry.prepared = prepared;
        NSUInteger cost = P18ImageCost(input);
        [preparedCache setObject:entry
                          forKey:request.preparedKey
                            cost:cost <= NSUIntegerMax / 4 ? cost * 4 : NSUIntegerMax];
    }
    P18IconRenderResult *result = [renderer renderArtwork:entry.prepared
                                                    style:request.style
                                                tintColor:request.tintColor
                                                    error:nil];
    if (!result.image)
        return nil;
    if (unmaskedOutputKey)
        [self storeRenderedImage:result.image
                 presentationKey:unmaskedPresentationKey
                       outputKey:unmaskedOutputKey
                           style:request.style];
    return P18ApplyNativeMask(result.image, request.mask);
}

- (void)processWork:(P18IconRenderingWork *)work key:(NSString *)key {
    for (;;) {
        [self.lock lock];
        if (self.pending[key] != work) {
            [self.lock unlock];
            return;
        }
        P18IconRenderingRequest *request = work.latestRequest;
        NSUInteger revision = work.revision;
        [self.lock unlock];

        @autoreleasepool {
            UIImage *image = [self renderRequest:request];
            [self.lock lock];
            if (self.pending[key] != work) {
                [self.lock unlock];
                return;
            }
            if (revision != work.revision) {
                [self.lock unlock];
                continue;
            }
            if (!image) {
                // A temporarily unavailable graphics device is retried on the
                // next native display/update, without caching a Light fallback
                // as a finished Dark/Tinted rendition or polling while locked.
                [self.pending removeObjectForKey:key];
                [self.lock unlock];
                return;
            }
            P18IconRenderedEntry *entry = [self storeRenderedImage:image
                                                   presentationKey:request.presentationKey
                                                         outputKey:request.outputKey
                                                             style:request.style];
            [self.latest setObject:entry forKey:key cost:entry.cost];
            NSArray<dispatch_block_t> *completions = work.completions;
            [self.pending removeObjectForKey:key];
            [self.lock unlock];
            if (completions.count) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    for (dispatch_block_t completion in completions)
                        completion();
                });
            }
            return;
        }
    }
}

@end
