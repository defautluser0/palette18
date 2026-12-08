#import "P18CalendarIconAppearance.h"

#import "../../private/LiveIcons.h"

#import <CoreImage/CoreImage.h>
#import <math.h>
#import <stdint.h>

@interface P18CalendarRecipe : NSObject
@property (nonatomic, strong) UIImage *source;
@property (nonatomic, copy) NSDateComponents *dateComponents;
@property (nonatomic, copy) NSCalendar *calendar;
@property (nonatomic) NSInteger format;
@property (nonatomic) CGSize size;
@property (nonatomic) CGFloat scale;
@property (nonatomic) Class generatorClass;
@property (nonatomic) uint64_t revision;
@property (nonatomic, strong) UIImage *darkImage;
@property (nonatomic, strong) P18PreparedIconArtwork *tintableArtwork;
@property (nonatomic, strong) NSCache<NSString *, UIImage *> *renderedImages;
@property (nonatomic) BOOL preparing;
@end
@implementation P18CalendarRecipe
@end

@interface P18CalendarRequest : NSObject
@property (nonatomic, copy) NSString *consumerKey;
@property (nonatomic, copy) NSString *sourceKey;
@property (nonatomic) uint64_t sourceRevision;
@property (nonatomic) P18IconImageStyle style;
@property (nonatomic, strong, nullable) UIColor *tint;
@property (nonatomic, copy, nullable) dispatch_block_t completion;
@end
@implementation P18CalendarRequest
@end

@interface P18CalendarLastResult : NSObject
@property (nonatomic, copy) NSString *sourceKey;
@property (nonatomic) uint64_t sourceRevision;
@property (nonatomic) P18IconImageStyle style;
@property (nonatomic, copy) NSString *tintKey;
@property (nonatomic, strong) UIImage *image;
@end
@implementation P18CalendarLastResult
@end

static _Thread_local P18CalendarCapturePass P18CalendarThreadCapturePass =
    P18CalendarCapturePassNone;
static dispatch_queue_t P18CalendarWorkQueue;
static NSCache<NSString *, P18CalendarRecipe *> *P18CalendarRecipes;
static NSCache<NSString *, P18CalendarLastResult *> *P18CalendarLastResults;
static NSMutableDictionary<NSString *, P18CalendarRequest *> *P18CalendarRequests;
static NSMutableSet<NSString *> *P18CalendarPendingSources;
static NSLock *P18CalendarStateLock;
static uint64_t P18CalendarNextRevision;

static void P18CalendarRenderRequest(P18CalendarRequest *request);

static void P18CalendarInitialize(void) {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        P18CalendarWorkQueue =
            dispatch_queue_create("com.sayome.palette18.calendar-render", DISPATCH_QUEUE_SERIAL);
        P18CalendarRecipes = [NSCache new];
        P18CalendarRecipes.countLimit = 32;
        P18CalendarRecipes.totalCostLimit = 8 * 1024 * 1024;
        P18CalendarLastResults = [NSCache new];
        P18CalendarLastResults.countLimit = 32;
        P18CalendarLastResults.totalCostLimit = 4 * 1024 * 1024;
        P18CalendarRequests = [NSMutableDictionary new];
        P18CalendarPendingSources = [NSMutableSet new];
        P18CalendarStateLock = [NSLock new];
    });
}

static NSString *P18CalendarSourceKey(CGImageRef image, CGSize size, CGFloat scale) {
    if (!image || !isfinite(size.width) || !isfinite(size.height) || !isfinite(scale) ||
        size.width <= 0 || size.height <= 0 || scale <= 0) {
        return nil;
    }
    return [NSString stringWithFormat:@"%p:%.4f:%.4f:%.4f:%zu:%zu", image, size.width, size.height,
                                      scale, CGImageGetWidth(image), CGImageGetHeight(image)];
}

static NSString *P18CalendarTintKey(UIColor *tint) {
    if (!tint)
        return @"none";
    CGFloat red = 0, green = 0, blue = 0, alpha = 0;
    if (![tint getRed:&red green:&green blue:&blue alpha:&alpha]) {
        CIColor *ci = [CIColor colorWithCGColor:tint.CGColor];
        red = ci.red;
        green = ci.green;
        blue = ci.blue;
        alpha = ci.alpha;
    }
    return [NSString stringWithFormat:@"%.5f,%.5f,%.5f,%.5f", red, green, blue, alpha];
}

BOOL P18CalendarHasRecipeForSource(UIImage *source) {
    P18CalendarInitialize();
    NSString *key = P18CalendarSourceKey(source.CGImage, source.size, source.scale);
    return key && [P18CalendarRecipes objectForKey:key] != nil;
}

P18CalendarCapturePass P18CalendarSetCapturePass(P18CalendarCapturePass capturePass) {
    P18CalendarCapturePass previous = P18CalendarThreadCapturePass;
    P18CalendarThreadCapturePass = capturePass;
    return previous;
}

P18CalendarCapturePass P18CalendarCurrentCapturePass(void) {
    return P18CalendarThreadCapturePass;
}

BOOL P18CalendarDrawBackground(CGContextRef context, CGSize size,
                               P18CalendarCapturePass capturePass) {
    if (!context || !isfinite(size.width) || !isfinite(size.height) || size.width <= 0 ||
        size.height <= 0 ||
        (capturePass != P18CalendarCapturePassDark &&
         capturePass != P18CalendarCapturePassTintable)) {
        return NO;
    }

    CGRect bounds = CGRectMake(0, 0, size.width, size.height);
    CGContextSaveGState(context);
    CGContextSetBlendMode(context, kCGBlendModeCopy);
    if (capturePass == P18CalendarCapturePassDark) {
        CGColorSpaceRef colorSpace = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
        CGFloat darkComponents[] = {49.0 / 255.0, 49.0 / 255.0, 49.0 / 255.0, 1.0};
        CGFloat lightComponents[] = {20.0 / 255.0, 20.0 / 255.0, 20.0 / 255.0, 1.0};
        if (!colorSpace) {
            CGContextRestoreGState(context);
            return NO;
        }
        CGColorRef dark = CGColorCreate(colorSpace, darkComponents);
        CGColorRef light = CGColorCreate(colorSpace, lightComponents);
        CFRelease(colorSpace);
        if (!dark || !light) {
            if (dark)
                CGColorRelease(dark);
            if (light)
                CGColorRelease(light);
            CGContextRestoreGState(context);
            return NO;
        }
        CGGradientRef gradient = CGGradientCreateWithColors(
            NULL, (__bridge CFArrayRef) @[(__bridge id)dark, (__bridge id)light], NULL);
        BOOL drawn = gradient != NULL;
        if (gradient) {
            CGContextDrawLinearGradient(context, gradient, CGPointMake(0, CGRectGetMinY(bounds)),
                                        CGPointMake(0, CGRectGetMaxY(bounds)), 0);
            CGGradientRelease(gradient);
        }
        CGColorRelease(dark);
        CGColorRelease(light);
        CGContextRestoreGState(context);
        return drawn;
    }

    CGContextSetRGBFillColor(context, 0.0, 0.0, 0.0, 1.0);
    CGContextFillRect(context, bounds);
    CGContextRestoreGState(context);
    return YES;
}

static UIImage *P18CalendarImageWithSourceAlpha(UIImage *artwork, UIImage *source) {
    CGImageRef artworkCG = artwork.CGImage;
    CGImageRef sourceCG = source.CGImage;
    if (!artworkCG || !sourceCG || CGImageGetWidth(artworkCG) != CGImageGetWidth(sourceCG) ||
        CGImageGetHeight(artworkCG) != CGImageGetHeight(sourceCG)) {
        return nil;
    }
    CGImageAlphaInfo sourceAlphaInfo = CGImageGetAlphaInfo(sourceCG);
    if (sourceAlphaInfo == kCGImageAlphaNone || sourceAlphaInfo == kCGImageAlphaNoneSkipFirst ||
        sourceAlphaInfo == kCGImageAlphaNoneSkipLast) {
        return artwork;
    }

    size_t width = CGImageGetWidth(artworkCG);
    size_t height = CGImageGetHeight(artworkCG);
    if (width > SIZE_MAX / 4)
        return nil;
    size_t rowBytes = width * 4;
    if (height > SIZE_MAX / rowBytes)
        return nil;
    uint8_t *pixels = calloc(height, rowBytes);
    uint8_t *sourcePixels = calloc(height, rowBytes);
    if (!pixels || !sourcePixels) {
        free(pixels);
        free(sourcePixels);
        return nil;
    }
    CGColorSpaceRef colorSpace = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    if (!colorSpace) {
        free(pixels);
        free(sourcePixels);
        return nil;
    }
    CGBitmapInfo info = kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big;
    CGContextRef outputContext =
        CGBitmapContextCreate(pixels, width, height, 8, rowBytes, colorSpace, info);
    CGContextRef sourceContext =
        CGBitmapContextCreate(sourcePixels, width, height, 8, rowBytes, colorSpace, info);
    BOOL success = outputContext && sourceContext;
    if (success) {
        CGContextDrawImage(outputContext, CGRectMake(0, 0, width, height), artworkCG);
        CGContextDrawImage(sourceContext, CGRectMake(0, 0, width, height), sourceCG);
        for (size_t index = 0; index < width * height; index++) {
            uint8_t *pixel = pixels + index * 4;
            uint8_t alpha = sourcePixels[index * 4 + 3];
            pixel[0] = (uint8_t)((pixel[0] * alpha + 127) / 255);
            pixel[1] = (uint8_t)((pixel[1] * alpha + 127) / 255);
            pixel[2] = (uint8_t)((pixel[2] * alpha + 127) / 255);
            pixel[3] = (uint8_t)((pixel[3] * alpha + 127) / 255);
        }
    }
    CGImageRef resultCG = success ? CGBitmapContextCreateImage(outputContext) : NULL;
    UIImage *result = resultCG ? [UIImage imageWithCGImage:resultCG
                                                     scale:source.scale
                                               orientation:source.imageOrientation]
                               : nil;
    if (resultCG)
        CGImageRelease(resultCG);
    if (outputContext)
        CGContextRelease(outputContext);
    if (sourceContext)
        CGContextRelease(sourceContext);
    CGColorSpaceRelease(colorSpace);
    free(pixels);
    free(sourcePixels);
    return result;
}

static UIImage *P18CalendarCapture(P18CalendarRecipe *recipe, P18CalendarCapturePass pass) {
    id generator = [[recipe.generatorClass alloc] init];
    if (!generator)
        return nil;
    P18CalendarCapturePass previous = P18CalendarSetCapturePass(pass);
    CGImageRef captured = NULL;
    @try {
        captured = [generator iconImageWithDateComponents:recipe.dateComponents
                                                 calendar:recipe.calendar
                                                   format:recipe.format
                                                     size:recipe.size
                                                    scale:recipe.scale];
    } @catch (__unused NSException *exception) {
        captured = NULL;
    } @finally {
        P18CalendarSetCapturePass(previous);
    }
    if (!captured)
        return nil;
    UIImage *image = [UIImage imageWithCGImage:captured
                                         scale:recipe.scale
                                   orientation:UIImageOrientationUp];
    // CalendarUIKit on iOS 15 returns the drawing's borrowed UIImage.CGImage.
    if (@available(iOS 16.0, *)) {
        CGImageRelease(captured);
    }
    if (CGImageGetWidth(image.CGImage) != CGImageGetWidth(recipe.source.CGImage) ||
        CGImageGetHeight(image.CGImage) != CGImageGetHeight(recipe.source.CGImage)) {
        return nil;
    }
    return image;
}

static BOOL P18CalendarPrepare(P18CalendarRecipe *recipe) {
    UIImage *nativeDark = P18CalendarCapture(recipe, P18CalendarCapturePassDark);
    UIImage *tintable = P18CalendarCapture(recipe, P18CalendarCapturePassTintable);
    if (!nativeDark || !tintable)
        return NO;
    UIImage *dark = P18CalendarImageWithSourceAlpha(nativeDark, recipe.source);
    NSError *error = nil;
    P18PreparedIconArtwork *prepared =
        [[P18IconRenderer sharedRenderer] prepareImage:tintable
                                                  kind:P18IconArtworkKindTintableLuminanceMask
                                              forStyle:P18IconImageStyleTinted
                                                 error:&error];
    if (!dark || !prepared)
        return NO;
    [P18CalendarStateLock lock];
    recipe.darkImage = dark;
    recipe.tintableArtwork = prepared;
    recipe.renderedImages = [NSCache new];
    recipe.renderedImages.countLimit = 8;
    recipe.renderedImages.totalCostLimit = 4 * 1024 * 1024;
    [recipe.renderedImages
        setObject:dark
           forKey:@"dark"
             cost:CGImageGetBytesPerRow(dark.CGImage) * CGImageGetHeight(dark.CGImage)];
    [P18CalendarStateLock unlock];
    return YES;
}

static void P18CalendarQueueSource(NSString *sourceKey) {
    P18CalendarInitialize();
    [P18CalendarStateLock lock];
    if ([P18CalendarPendingSources containsObject:sourceKey]) {
        [P18CalendarStateLock unlock];
        return;
    }
    P18CalendarRecipe *recipe = [P18CalendarRecipes objectForKey:sourceKey];
    if (!recipe || recipe.preparing || recipe.tintableArtwork) {
        [P18CalendarStateLock unlock];
        return;
    }
    recipe.preparing = YES;
    [P18CalendarPendingSources addObject:sourceKey];
    [P18CalendarStateLock unlock];

    dispatch_async(P18CalendarWorkQueue, ^{
        BOOL prepared = P18CalendarPrepare(recipe);
        [P18CalendarStateLock lock];
        recipe.preparing = NO;
        [P18CalendarPendingSources removeObject:sourceKey];
        NSArray<P18CalendarRequest *> *requests = P18CalendarRequests.allValues.copy;
        [P18CalendarStateLock unlock];
        if (prepared) {
            for (P18CalendarRequest *request in requests) {
                if ([request.sourceKey isEqualToString:sourceKey]) {
                    P18CalendarRenderRequest(request);
                }
            }
        }
    });
}

static UIImage *P18CalendarRender(P18CalendarRecipe *recipe, P18CalendarRequest *request) {
    if (request.style == P18IconImageStyleDark)
        return recipe.darkImage;
    if (request.style != P18IconImageStyleTinted || !request.tint || !recipe.tintableArtwork)
        return nil;
    NSString *tintKey = P18CalendarTintKey(request.tint);
    [P18CalendarStateLock lock];
    UIImage *cached = [recipe.renderedImages objectForKey:tintKey];
    [P18CalendarStateLock unlock];
    if (cached)
        return cached;
    NSError *error = nil;
    P18IconRenderResult *rendered =
        [[P18IconRenderer sharedRenderer] renderPreparedTint:recipe.tintableArtwork
                                                   tintColor:request.tint
                                                       error:&error];
    if (!rendered)
        return nil;
    UIImage *image = P18CalendarImageWithSourceAlpha(rendered.image, recipe.source);
    if (image) {
        [recipe.renderedImages
            setObject:image
               forKey:tintKey
                 cost:CGImageGetBytesPerRow(image.CGImage) * CGImageGetHeight(image.CGImage)];
    }
    return image;
}

UIImage *P18PrepareCalendarAppearance(UIImage *source, P18IconImageStyle style, UIColor *tint) {
    P18CalendarInitialize();
    NSString *key = P18CalendarSourceKey(source.CGImage, source.size, source.scale);
    if (!key)
        return nil;
    __block UIImage *image = nil;
    dispatch_sync(P18CalendarWorkQueue, ^{
        P18CalendarRecipe *recipe = [P18CalendarRecipes objectForKey:key];
        if (!recipe || (!recipe.tintableArtwork && !P18CalendarPrepare(recipe)))
            return;
        P18CalendarRequest *request = [P18CalendarRequest new];
        request.style = style;
        request.tint = tint;
        image = P18CalendarRender(recipe, request);
    });
    return image;
}

static void P18CalendarRenderRequest(P18CalendarRequest *request) {
    P18CalendarRecipe *recipe = [P18CalendarRecipes objectForKey:request.sourceKey];
    if (!recipe || recipe.revision != request.sourceRevision)
        return;
    UIImage *image = P18CalendarRender(recipe, request);
    if (!image)
        return;

    NSString *tintKey = P18CalendarTintKey(request.tint);
    [P18CalendarStateLock lock];
    P18CalendarRequest *current = P18CalendarRequests[request.consumerKey];
    BOOL currentRequest = current == request && current.sourceRevision == request.sourceRevision &&
                          [current.sourceKey isEqualToString:request.sourceKey];
    if (currentRequest) {
        P18CalendarLastResult *last = [P18CalendarLastResult new];
        last.sourceKey = request.sourceKey;
        last.sourceRevision = request.sourceRevision;
        last.style = request.style;
        last.tintKey = tintKey;
        last.image = image;
        [P18CalendarLastResults
            setObject:last
               forKey:request.consumerKey
                 cost:CGImageGetBytesPerRow(image.CGImage) * CGImageGetHeight(image.CGImage)];
        if (request.completion) {
            dispatch_block_t completion = request.completion;
            dispatch_async(dispatch_get_main_queue(), completion);
        }
        [P18CalendarRequests removeObjectForKey:request.consumerKey];
    }
    [P18CalendarStateLock unlock];
}

void P18RememberCalendarRecipe(CGImageRef source, NSDateComponents *dateComponents,
                               NSCalendar *calendar, NSInteger format, CGSize size, CGFloat scale,
                               Class generatorClass) {
    if (!source || !dateComponents || !calendar || !generatorClass || !isfinite(size.width) ||
        !isfinite(size.height) || !isfinite(scale) || size.width <= 0 || size.height <= 0 ||
        scale <= 0)
        return;
    P18CalendarInitialize();
    NSString *key = P18CalendarSourceKey(source, size, scale);
    if (!key)
        return;
    [P18CalendarStateLock lock];
    P18CalendarRecipe *existing = [P18CalendarRecipes objectForKey:key];
    if (existing) {
        [P18CalendarStateLock unlock];
        return;
    }
    P18CalendarRecipe *recipe = [P18CalendarRecipe new];
    recipe.source = [UIImage imageWithCGImage:source scale:scale orientation:UIImageOrientationUp];
    recipe.dateComponents = [dateComponents copy];
    recipe.calendar = [calendar copy];
    recipe.format = format;
    recipe.size = size;
    recipe.scale = scale;
    recipe.generatorClass = generatorClass;
    recipe.revision = ++P18CalendarNextRevision;
    [P18CalendarRecipes setObject:recipe
                           forKey:key
                             cost:CGImageGetBytesPerRow(source) * CGImageGetHeight(source)];
    [P18CalendarStateLock unlock];
}

UIImage *P18CalendarImageForSource(UIImage *source, P18IconImageStyle style, UIColor *tint,
                                   NSString *consumerKey, dispatch_block_t completion) {
    if (!source.CGImage || !consumerKey.length ||
        (style != P18IconImageStyleDark && style != P18IconImageStyleTinted))
        return nil;
    P18CalendarInitialize();
    NSString *sourceKey = P18CalendarSourceKey(source.CGImage, source.size, source.scale);
    if (!sourceKey)
        return nil;
    P18CalendarRecipe *recipe = [P18CalendarRecipes objectForKey:sourceKey];
    if (!recipe)
        return nil;
    NSString *tintKey = P18CalendarTintKey(tint);
    NSString *variantKey = style == P18IconImageStyleDark ? @"dark" : tintKey;
    [P18CalendarStateLock lock];
    UIImage *cached = [recipe.renderedImages objectForKey:variantKey];
    if (cached) {
        [P18CalendarRequests removeObjectForKey:consumerKey];
        P18CalendarLastResult *last = [P18CalendarLastResult new];
        last.sourceKey = sourceKey;
        last.sourceRevision = recipe.revision;
        last.style = style;
        last.tintKey = tintKey;
        last.image = cached;
        [P18CalendarLastResults
            setObject:last
               forKey:consumerKey
                 cost:CGImageGetBytesPerRow(cached.CGImage) * CGImageGetHeight(cached.CGImage)];
    }
    [P18CalendarStateLock unlock];
    if (cached)
        return cached;

    [P18CalendarStateLock lock];
    P18CalendarRequest *request = [P18CalendarRequest new];
    request.consumerKey = consumerKey;
    request.sourceKey = sourceKey;
    request.sourceRevision = recipe.revision;
    request.style = style;
    request.tint = tint;
    request.completion = completion;
    P18CalendarRequest *old = P18CalendarRequests[consumerKey];
    if (!old && P18CalendarRequests.count >= 64) {
        NSString *evictedConsumer = P18CalendarRequests.allKeys.firstObject;
        if (evictedConsumer)
            [P18CalendarRequests removeObjectForKey:evictedConsumer];
    }
    P18CalendarRequests[consumerKey] = request;

    UIImage *lastImage = nil;
    P18CalendarLastResult *last = [P18CalendarLastResults objectForKey:consumerKey];
    if (last && last.sourceRevision == recipe.revision && last.style == style &&
        [last.sourceKey isEqualToString:sourceKey] && last.image) {
        lastImage = last.image;
    }
    BOOL prepared = recipe.tintableArtwork != nil;
    [P18CalendarStateLock unlock];

    P18CalendarQueueSource(sourceKey);
    if (prepared || style == P18IconImageStyleDark) {
        dispatch_async(P18CalendarWorkQueue, ^{
            P18CalendarRenderRequest(request);
        });
    }
    return lastImage;
}
