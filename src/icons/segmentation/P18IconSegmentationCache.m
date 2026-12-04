#import "P18IconSegmentationCache.h"

#import <CommonCrypto/CommonDigest.h>

static const NSUInteger P18SegmentationDiskBudget = 48 * 1024 * 1024;

static BOOL P18IsSettingsProcess(void) {
    static BOOL settings;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        settings = [NSBundle.mainBundle.bundleIdentifier isEqualToString:@"com.apple.Preferences"];
    });
    return settings;
}

NSString *P18IconSegmentationCacheKey(NSData *pixels, NSUInteger side, BOOL dark) {
    // IconServices can supply the 1024 px application master even for a
    // 29 pt Settings row. Subsequent tints reuse its exact segmentation.
    NSUInteger maxSide = P18IsSettingsProcess() ? 1024 : 512;
    if (side == 0 || side > maxSide || pixels.length != side * side * 4)
        return nil;
    uint8_t digest[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(pixels.bytes, (CC_LONG)pixels.length, digest);
    char hex[CC_SHA256_DIGEST_LENGTH * 2 + 1];
    static const char digits[] = "0123456789abcdef";
    for (NSUInteger index = 0; index < sizeof(digest); index++) {
        hex[index * 2] = digits[digest[index] >> 4];
        hex[index * 2 + 1] = digits[digest[index] & 15];
    }
    hex[sizeof(hex) - 1] = 0;
    // Bump the version when segmentIcon or its bridge changes output.
    return [NSString stringWithFormat:@"v1-%lu-%d-%s", (unsigned long)side, dark, hex];
}

static NSCache<NSString *, NSData *> *P18IconSegmentationMemoryCache(void) {
    static NSCache *cache;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        cache = [NSCache new];
        cache.totalCostLimit = 20 * 1024 * 1024;
        cache.countLimit = 512;
    });
    return cache;
}

static NSURL *P18IconSegmentationDirectory(void) {
    static NSURL *directory;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        if (!P18IsSettingsProcess() &&
            ![NSBundle.mainBundle.bundleIdentifier isEqualToString:@"com.apple.springboard"])
            return;
        NSURL *caches = [NSFileManager.defaultManager URLsForDirectory:NSCachesDirectory
                                                             inDomains:NSUserDomainMask]
                            .firstObject;
        directory = [caches URLByAppendingPathComponent:@"moe.sayaome.palette18.segmentation"
                                            isDirectory:YES];
    });
    return directory;
}

static BOOL P18ValidSegmentationLength(NSUInteger length, NSUInteger expected) {
    return length == expected || length == 0;
}

NSData *P18CachedIconSegmentation(NSString *key, NSUInteger byteCount) {
    NSCache *cache = P18IconSegmentationMemoryCache();
    NSData *result = [cache objectForKey:key];
    if (result && P18ValidSegmentationLength(result.length, byteCount))
        return result;
    if (NSThread.isMainThread)
        return nil;

    NSURL *file = [P18IconSegmentationDirectory() URLByAppendingPathComponent:key];
    NSNumber *length = nil;
    if (![file getResourceValue:&length forKey:NSURLFileSizeKey error:nil] || !length ||
        !P18ValidSegmentationLength(length.unsignedIntegerValue, byteCount)) {
        return nil;
    }
    result = [NSData dataWithContentsOfURL:file options:NSDataReadingMappedIfSafe error:nil];
    if (result && P18ValidSegmentationLength(result.length, byteCount)) {
        [cache setObject:result forKey:key cost:MAX(result.length, 1)];
        return result;
    }
    return nil;
}

static void P18TrimIconSegmentationDirectory(NSURL *directory) {
    NSFileManager *files = NSFileManager.defaultManager;
    NSArray *keys = @[NSURLContentModificationDateKey, NSURLFileSizeKey, NSURLIsRegularFileKey];
    NSArray<NSURL *> *entries =
        [files contentsOfDirectoryAtURL:directory
             includingPropertiesForKeys:keys
                                options:NSDirectoryEnumerationSkipsHiddenFiles
                                  error:nil];
    NSMutableArray<NSDictionary *> *sizes = [NSMutableArray array];
    NSUInteger bytes = 0;
    for (NSURL *url in entries) {
        NSDictionary *values = [url resourceValuesForKeys:keys error:nil];
        if (![values[NSURLIsRegularFileKey] boolValue] || !values[NSURLFileSizeKey])
            continue;
        bytes += [values[NSURLFileSizeKey] unsignedIntegerValue];
        [sizes addObject:@{
            @"url": url,
            @"size": values[NSURLFileSizeKey],
            @"date": values[NSURLContentModificationDateKey] ?: NSDate.distantPast
        }];
    }
    if (bytes <= P18SegmentationDiskBudget && sizes.count <= 1024)
        return;
    [sizes sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        return [a[@"date"] compare:b[@"date"]];
    }];
    NSUInteger count = sizes.count;
    for (NSDictionary *entry in sizes) {
        if (bytes <= P18SegmentationDiskBudget && count <= 1024)
            break;
        if ([files removeItemAtURL:entry[@"url"] error:nil]) {
            bytes -= [entry[@"size"] unsignedIntegerValue];
            count--;
        }
    }
}

void P18CacheIconSegmentation(NSString *key, NSData *result) {
    [P18IconSegmentationMemoryCache() setObject:result forKey:key cost:MAX(result.length, 1)];
    NSURL *directory = P18IconSegmentationDirectory();
    if (!directory)
        return;
    static dispatch_queue_t writer;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        writer = dispatch_queue_create(
            "moe.sayaome.palette18.segmentation-cache",
            dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_UTILITY, 0));
    });
    dispatch_async(writer, ^{
        NSFileManager *files = NSFileManager.defaultManager;
        if (![files createDirectoryAtURL:directory
                withIntermediateDirectories:YES
                                 attributes:@{
                                     NSFilePosixPermissions: @0700
                                 }
                                      error:nil])
            return;
        NSURL *file = [directory URLByAppendingPathComponent:key];
        if (![result writeToURL:file atomically:YES])
            return;
        static NSUInteger writesSinceTrim = 32;
        static NSUInteger bytesSinceTrim;
        bytesSinceTrim += result.length;
        if (++writesSinceTrim >= 32 || bytesSinceTrim >= 4 * 1024 * 1024) {
            P18TrimIconSegmentationDirectory(directory);
            writesSinceTrim = 0;
            bytesSinceTrim = 0;
        }
    });
}
