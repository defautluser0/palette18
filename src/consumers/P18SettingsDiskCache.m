#import "P18SettingsDiskCache.h"
#import "P18SettingsIconSources.h"
#import "../icons/P18SystemIconAssets.h"

#import "../private/LaunchServices.h"

#import <CommonCrypto/CommonDigest.h>
#import <objc/runtime.h>
#import <math.h>
#import <stdint.h>
#import <string.h>

static NSUInteger const P18SettingsDiskCacheFormatVersion = 2;
// Changes to a bundled rendition invalidate previous per-app output as well.
static NSUInteger const P18SettingsDiskCacheRendererVersion = 6;
static NSUInteger const P18SettingsDiskCacheMaximumEntryBytes = 2 * 1024 * 1024;
static unsigned long long const P18SettingsDiskCacheMaximumTotalBytes = 32 * 1024 * 1024;
static NSTimeInterval const P18SettingsDiskCacheMaximumAge = 30.0 * 24.0 * 60.0 * 60.0;
static NSUInteger const P18SettingsDiskCacheCleanupInterval = 24;

@interface P18SettingsCachedIcon ()
@property (nonatomic, copy) NSString *key;
@property (nonatomic, strong, readwrite) UIImage *image;
@property (nonatomic, copy) NSData *sourceDigest;
@end

@implementation P18SettingsCachedIcon
@end

@interface P18SettingsDiskCache ()
@property (nonatomic, strong) NSCache<NSString *, P18SettingsCachedIcon *> *memoryCache;
@property (nonatomic, strong) dispatch_queue_t ioQueue;
@property (nonatomic, copy) NSString *directoryPath;
@property (nonatomic) NSUInteger writesSinceCleanup;
@end

static BOOL P18SettingsMethodHasEncoding(Class cls, SEL selector, const char *encoding,
                                         BOOL classMethod) {
    Method method =
        classMethod ? class_getClassMethod(cls, selector) : class_getInstanceMethod(cls, selector);
    return method && strcmp(method_getTypeEncoding(method), encoding) == 0;
}

static NSString *P18SettingsAppVersionIdentity(NSString *bundleIdentifier) {
    static NSCache<NSString *, NSString *> *versions;
    static Class proxyClass;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        Class cls = NSClassFromString(@"LSApplicationProxy");
        if (P18SettingsMethodHasEncoding(cls, @selector(applicationProxyForIdentifier:),
                                         "@24@0:8@16", YES) &&
            P18SettingsMethodHasEncoding(cls, @selector(bundleVersion), "@16@0:8", NO) &&
            P18SettingsMethodHasEncoding(cls, @selector(alternateIconName), "@16@0:8", NO)) {
            proxyClass = cls;
            versions = [NSCache new];
            versions.countLimit = 256;
            [NSNotificationCenter.defaultCenter
                addObserverForName:UIApplicationWillEnterForegroundNotification
                            object:nil
                             queue:nil
                        usingBlock:^(__unused NSNotification *note) {
                            [versions removeAllObjects];
                        }];
        }
    });
    NSString *cached = [versions objectForKey:bundleIdentifier];
    if (cached)
        return cached;
    LSApplicationProxy *proxy = [proxyClass applicationProxyForIdentifier:bundleIdentifier];
    NSString *version = proxy.bundleVersion;
    NSString *alternate = proxy.alternateIconName;
    if (![version isKindOfClass:NSString.class] || ![version length] ||
        (alternate && ![alternate isKindOfClass:NSString.class])) {
        return nil;
    }
    NSString *identity = [NSString stringWithFormat:@"%@/%@", version, alternate ?: @""];
    [versions setObject:identity forKey:bundleIdentifier];
    return identity;
}

static NSData *P18SettingsImageDigest(UIImage *image) {
    if (!image.CGImage || !isfinite(image.scale) || image.scale <= 0 ||
        !isfinite(image.size.width) || !isfinite(image.size.height) || image.size.width <= 0 ||
        image.size.height <= 0) {
        return nil;
    }
    CGFloat pixelWidth = image.size.width * image.scale;
    CGFloat pixelHeight = image.size.height * image.scale;
    if (!isfinite(pixelWidth) || !isfinite(pixelHeight) || pixelWidth > 4096 ||
        pixelHeight > 4096 || pixelWidth * pixelHeight > 16 * 1024 * 1024) {
        return nil;
    }
    size_t width = (size_t)llround(pixelWidth);
    size_t height = (size_t)llround(pixelHeight);
    if (!width || !height || width > SIZE_MAX / 4 || height > SIZE_MAX / (width * 4)) {
        return nil;
    }

    size_t bytesPerRow = width * 4;
    NSMutableData *rgba = [NSMutableData dataWithLength:bytesPerRow * height];
    CGColorSpaceRef colorSpace = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    if (!colorSpace) {
        return nil;
    }
    CGContextRef context =
        CGBitmapContextCreate(rgba.mutableBytes, width, height, 8, bytesPerRow, colorSpace,
                              kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(colorSpace);
    if (!context) {
        return nil;
    }

    CGContextClearRect(context, CGRectMake(0, 0, width, height));
    CGContextTranslateCTM(context, 0, height);
    CGContextScaleCTM(context, image.scale, -image.scale);
    UIGraphicsPushContext(context);
    [image drawInRect:CGRectMake(0, 0, image.size.width, image.size.height)];
    UIGraphicsPopContext();
    CGContextRelease(context);

    CC_SHA256_CTX hash;
    CC_SHA256_Init(&hash);
    uint64_t dimensions[] = {width, height};
    CC_SHA256_Update(&hash, (const void *)dimensions, (CC_LONG)sizeof(dimensions));
    CC_SHA256_Update(&hash, rgba.bytes, (CC_LONG)rgba.length);
    unsigned char digest[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256_Final(digest, &hash);
    return [NSData dataWithBytes:digest length:sizeof(digest)];
}

@implementation P18SettingsDiskCache

+ (instancetype)sharedCache {
    static P18SettingsDiskCache *cache;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        cache = [self new];
    });
    return cache;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _memoryCache = [NSCache new];
        _memoryCache.countLimit = 96;
        _memoryCache.totalCostLimit = 8 * 1024 * 1024;
        _ioQueue = dispatch_queue_create("moe.sayaome.palette18.settings-disk-cache",
                                         DISPATCH_QUEUE_SERIAL);
        NSURL *cacheRoot =
            [[NSFileManager.defaultManager URLsForDirectory:NSCachesDirectory
                                                  inDomains:NSUserDomainMask] firstObject];
        _directoryPath =
            [[cacheRoot URLByAppendingPathComponent:@"moe.sayaome.palette18/settings-icons-v2"
                                        isDirectory:YES].path copy];
        dispatch_async(_ioQueue, ^{
            [self cleanDiskCache];
        });
    }
    return self;
}

- (NSString *)keyForBundleIdentifier:(NSString *)bundleIdentifier
                          appearance:(P18PublishedAppearance *)appearance
                      referenceImage:(UIImage *)referenceImage
                              traits:(UITraitCollection *)traits {
    if (!bundleIdentifier.length || !appearance || !referenceImage.CGImage || !traits ||
        appearance.style == P18IconImageStyleLight ||
        (appearance.style != P18IconImageStyleDark &&
         appearance.style != P18IconImageStyleTinted) ||
        [bundleIdentifier isEqualToString:@"com.apple.mobiletimer"]) {
        return nil;
    }
    BOOL rowArtwork = [bundleIdentifier hasPrefix:P18PreferenceIconPrefix] ||
                      P18IsSystemGraphicType(bundleIdentifier);
    NSString *version = rowArtwork ? @"row" : P18SettingsAppVersionIdentity(bundleIdentifier);
    // Settings also uses system services and extension IDs that have no installed app
    // version on iOS 16. Their entries still validate the source pixels on delivery.
    if (!version && [bundleIdentifier hasPrefix:@"com.apple."])
        version = @"system";
    NSString *system = NSProcessInfo.processInfo.operatingSystemVersionString;
    if (!version.length || !system.length) {
        return nil;
    }
    NSString *identity = [NSString
        stringWithFormat:@"%lu|%@|%@|%@|%llu|%@|%@|%@|%@|%@|%@|%@",
                         (unsigned long)P18SettingsDiskCacheRendererVersion, bundleIdentifier,
                         version, system, (unsigned long long)appearance.state,
                         NSStringFromCGSize(referenceImage.size), @(referenceImage.scale),
                         @(referenceImage.imageOrientation), @(traits.userInterfaceIdiom),
                         @(traits.displayGamut), @(traits.layoutDirection),
                         @(traits.userInterfaceStyle)];
    unsigned char digest[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(identity.UTF8String, (CC_LONG)strlen(identity.UTF8String), digest);
    NSMutableString *hex = [NSMutableString stringWithCapacity:sizeof(digest) * 2];
    for (NSUInteger index = 0; index < sizeof(digest); index++) {
        [hex appendFormat:@"%02x", digest[index]];
    }
    return hex;
}

- (NSString *)pathForKey:(NSString *)key {
    return [self.directoryPath
        stringByAppendingPathComponent:[key stringByAppendingPathExtension:@"plist"]];
}

- (NSDictionary *)recordAtPath:(NSString *)path key:(NSString *)key {
    NSData *data = [NSData dataWithContentsOfFile:path options:NSDataReadingMappedIfSafe error:nil];
    if (!data || data.length > P18SettingsDiskCacheMaximumEntryBytes + 64 * 1024) {
        return nil;
    }
    NSDictionary *record = [NSPropertyListSerialization propertyListWithData:data
                                                                     options:NSPropertyListImmutable
                                                                      format:nil
                                                                       error:nil];
    if (![record isKindOfClass:NSDictionary.class]) {
        return nil;
    }
    NSDate *writtenAt =
        [record[@"writtenAt"] isKindOfClass:NSDate.class] ? record[@"writtenAt"] : nil;
    NSData *sourceDigest =
        [record[@"sourceDigest"] isKindOfClass:NSData.class] ? record[@"sourceDigest"] : nil;
    NSData *png = [record[@"image"] isKindOfClass:NSData.class] ? record[@"image"] : nil;
    CGFloat scale = [record[@"scale"] doubleValue];
    UIImageOrientation orientation = (UIImageOrientation)[record[@"orientation"] integerValue];
    if ([record[@"format"] unsignedIntegerValue] != P18SettingsDiskCacheFormatVersion ||
        ![record[@"key"] isEqualToString:key] || !writtenAt ||
        -writtenAt.timeIntervalSinceNow > P18SettingsDiskCacheMaximumAge ||
        sourceDigest.length != CC_SHA256_DIGEST_LENGTH || !png.length ||
        png.length > P18SettingsDiskCacheMaximumEntryBytes || !isfinite(scale) || scale <= 0 ||
        orientation < UIImageOrientationUp || orientation > UIImageOrientationRightMirrored) {
        return nil;
    }
    return record;
}

- (P18SettingsCachedIcon *)entryForIdentifier:(NSString *)bundleIdentifier
                                   appearance:(P18PublishedAppearance *)appearance
                               referenceImage:(UIImage *)referenceImage
                                       traits:(UITraitCollection *)traits {
    NSString *key = [self keyForBundleIdentifier:bundleIdentifier
                                      appearance:appearance
                                  referenceImage:referenceImage
                                          traits:traits];
    if (!key) {
        return nil;
    }
    P18SettingsCachedIcon *cached = [self.memoryCache objectForKey:key];
    if (cached)
        return cached;
    // A late disk read must not republish an entry after validation has evicted it.
    @synchronized(self.memoryCache) {
        return [self.memoryCache objectForKey:key]
                   ?: [self loadEntryForKey:key referenceImage:referenceImage];
    }
}

- (P18SettingsCachedIcon *)loadEntryForKey:(NSString *)key
                            referenceImage:(UIImage *)referenceImage {
    NSString *path = [self pathForKey:key];
    NSDictionary *record = [self recordAtPath:path key:key];
    NSData *png = record[@"image"];
    UIImage *decoded = png ? [UIImage imageWithData:png] : nil;
    if (!decoded.CGImage ||
        CGImageGetWidth(decoded.CGImage) != CGImageGetWidth(referenceImage.CGImage) ||
        CGImageGetHeight(decoded.CGImage) != CGImageGetHeight(referenceImage.CGImage)) {
        return nil;
    }
    P18SettingsCachedIcon *entry = [P18SettingsCachedIcon new];
    UIImageOrientation orientation = (UIImageOrientation)[record[@"orientation"] integerValue];
    entry.image = [[UIImage imageWithCGImage:decoded.CGImage
                                       scale:[record[@"scale"] doubleValue]
                                 orientation:orientation]
        imageWithRenderingMode:referenceImage.renderingMode];
    entry.sourceDigest = record[@"sourceDigest"];
    entry.key = key;
    size_t cost =
        CGImageGetBytesPerRow(entry.image.CGImage) * CGImageGetHeight(entry.image.CGImage);
    [self.memoryCache setObject:entry forKey:key cost:cost];
    return entry;
}

- (void)storeImage:(UIImage *)image
       sourceImage:(UIImage *)sourceImage
        identifier:(NSString *)identifier
        appearance:(P18PublishedAppearance *)appearance
            traits:(UITraitCollection *)traits {
    NSString *key = [self keyForBundleIdentifier:identifier
                                      appearance:appearance
                                  referenceImage:sourceImage
                                          traits:traits];
    if (!key || !image.CGImage || !sourceImage.CGImage || image.isSymbolImage ||
        !CGSizeEqualToSize(image.size, sourceImage.size) || image.scale != sourceImage.scale)
        return;
    dispatch_async(self.ioQueue, ^{
        NSString *path = [self pathForKey:key];
        if ([self.memoryCache objectForKey:key] || [self recordAtPath:path key:key])
            return;
        NSData *sourceDigest = P18SettingsImageDigest(sourceImage);
        NSData *png = UIImagePNGRepresentation(image);
        if (sourceDigest.length != CC_SHA256_DIGEST_LENGTH || !png.length ||
            png.length > P18SettingsDiskCacheMaximumEntryBytes) {
            return;
        }
        NSDictionary *record = @{
            @"format": @(P18SettingsDiskCacheFormatVersion),
            @"key": key,
            @"writtenAt": NSDate.date,
            @"sourceDigest": sourceDigest,
            @"image": png,
            @"scale": @(image.scale),
            @"orientation": @(image.imageOrientation),
        };
        NSData *serialized =
            [NSPropertyListSerialization dataWithPropertyList:record
                                                       format:NSPropertyListBinaryFormat_v1_0
                                                      options:0
                                                        error:nil];
        if (!serialized || serialized.length > P18SettingsDiskCacheMaximumEntryBytes + 64 * 1024 ||
            ![NSFileManager.defaultManager createDirectoryAtPath:self.directoryPath
                                     withIntermediateDirectories:YES
                                                      attributes:nil
                                                           error:nil] ||
            ![serialized writeToFile:path options:NSDataWritingAtomic error:nil]) {
            return;
        }
        P18SettingsCachedIcon *entry = [P18SettingsCachedIcon new];
        entry.image = image;
        entry.sourceDigest = sourceDigest;
        entry.key = key;
        size_t cost = CGImageGetBytesPerRow(image.CGImage) * CGImageGetHeight(image.CGImage);
        @synchronized(self.memoryCache) {
            [self.memoryCache setObject:entry forKey:key cost:cost];
        }
        if (++self.writesSinceCleanup >= P18SettingsDiskCacheCleanupInterval) {
            self.writesSinceCleanup = 0;
            [self cleanDiskCache];
        }
    });
}

- (void)validateEntry:(P18SettingsCachedIcon *)entry
               source:(UIImage *)source
           completion:(void (^)(BOOL))completion {
    dispatch_async(self.ioQueue, ^{
        BOOL matches = [entry.sourceDigest isEqualToData:P18SettingsImageDigest(source)];
        if (!matches) {
            NSString *path = [self pathForKey:entry.key];
            NSDictionary *record = [self recordAtPath:path key:entry.key];
            if ([record[@"sourceDigest"] isEqualToData:entry.sourceDigest]) {
                [NSFileManager.defaultManager removeItemAtPath:path error:nil];
            }
            @synchronized(self.memoryCache) {
                P18SettingsCachedIcon *current = [self.memoryCache objectForKey:entry.key];
                if ([current.sourceDigest isEqualToData:entry.sourceDigest])
                    [self.memoryCache removeObjectForKey:entry.key];
            }
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            completion(matches);
        });
    });
}

- (void)cleanDiskCache {
    [NSFileManager.defaultManager createDirectoryAtPath:self.directoryPath
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:nil];
    NSArray<NSURL *> *files = [NSFileManager.defaultManager
          contentsOfDirectoryAtURL:[NSURL fileURLWithPath:self.directoryPath isDirectory:YES]
        includingPropertiesForKeys:@[NSURLFileSizeKey, NSURLContentModificationDateKey]
                           options:NSDirectoryEnumerationSkipsHiddenFiles
                             error:nil];
    NSMutableArray<NSDictionary *> *entries = [NSMutableArray array];
    unsigned long long total = 0;
    NSDate *cutoff = [NSDate dateWithTimeIntervalSinceNow:-P18SettingsDiskCacheMaximumAge];
    for (NSURL *url in files) {
        NSNumber *size = nil;
        NSDate *modified = nil;
        [url getResourceValue:&size forKey:NSURLFileSizeKey error:nil];
        [url getResourceValue:&modified forKey:NSURLContentModificationDateKey error:nil];
        if (![url.pathExtension isEqualToString:@"plist"] || !size)
            continue;
        total += size.unsignedLongLongValue;
        NSDictionary *entry =
            @{@"path": url.path, @"size": size, @"date": modified ?: NSDate.distantPast};
        [entries addObject:entry];
        if ([entry[@"date"] compare:cutoff] == NSOrderedAscending) {
            if ([NSFileManager.defaultManager removeItemAtPath:url.path error:nil]) {
                total -= size.unsignedLongLongValue;
                [entries removeLastObject];
            }
        }
    }
    [entries sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        return [a[@"date"] compare:b[@"date"]];
    }];
    for (NSDictionary *entry in entries) {
        if (total <= P18SettingsDiskCacheMaximumTotalBytes)
            break;
        if ([NSFileManager.defaultManager removeItemAtPath:entry[@"path"] error:nil])
            total -= [entry[@"size"] unsignedLongLongValue];
    }
}

@end
