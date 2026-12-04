#import "P18IconSegmentationBridge.h"
#import "P18IconSegmentationCache.h"
#include "P18IconSegmentation.hpp"

#include <cstdint>
#include <new>
#include <vector>

CGImageRef P18CreateSegmentedIconImage(CGImageRef source, BOOL dark) {
    if (!source || CGImageGetBitsPerComponent(source) != 8 || CGImageGetBitsPerPixel(source) != 32)
        return NULL;
    const std::size_t width = CGImageGetWidth(source), height = CGImageGetHeight(source);
    if (width < 3 || width != height || width > 4096)
        return NULL;
    const std::size_t stride = CGImageGetBytesPerRow(source), byteCount = width * height * 4;
    if (stride < width * 4 || stride > SIZE_MAX / height)
        return NULL;
    const CGBitmapInfo info = CGImageGetBitmapInfo(source);
    const CGImageAlphaInfo alpha = static_cast<CGImageAlphaInfo>(info & kCGBitmapAlphaInfoMask);
    const BOOL first = alpha == kCGImageAlphaPremultipliedFirst || alpha == kCGImageAlphaFirst ||
                       alpha == kCGImageAlphaNoneSkipFirst;
    const BOOL last = alpha == kCGImageAlphaPremultipliedLast || alpha == kCGImageAlphaLast ||
                      alpha == kCGImageAlphaNoneSkipLast;
    if (!first && !last)
        return NULL;
    const CGBitmapInfo order = info & kCGBitmapByteOrderMask;
    if (order != kCGBitmapByteOrderDefault && order != kCGBitmapByteOrder32Big &&
        order != kCGBitmapByteOrder32Little)
        return NULL;
    const BOOL little = order == kCGBitmapByteOrder32Little;
    const std::size_t red = first ? (little ? 2 : 1) : (little ? 3 : 0);
    const std::size_t green = first ? (little ? 1 : 2) : (little ? 2 : 1);
    const std::size_t blue = first ? (little ? 0 : 3) : (little ? 1 : 2);
    const std::size_t coverage = first ? (little ? 3 : 0) : (little ? 0 : 3);
    const BOOL opaque = alpha == kCGImageAlphaNoneSkipFirst || alpha == kCGImageAlphaNoneSkipLast;
    CGDataProviderRef provider = CGImageGetDataProvider(source);
    NSData *data = provider ? CFBridgingRelease(CGDataProviderCopyData(provider)) : nil;
    if (!data || data.length < stride * height)
        return NULL;
    try {
        std::vector<std::uint8_t> rgba(byteCount);
        const auto *bytes = static_cast<const std::uint8_t *>(data.bytes);
        for (std::size_t y = 0; y < height; ++y) {
            for (std::size_t x = 0; x < width; ++x) {
                const auto *pixel = bytes + y * stride + x * 4;
                auto *destination = rgba.data() + (y * width + x) * 4;
                destination[0] = pixel[red];
                destination[1] = pixel[green];
                destination[2] = pixel[blue];
                destination[3] = opaque ? 255 : pixel[coverage];
            }
        }
        NSData *input = [NSData dataWithBytesNoCopy:rgba.data() length:byteCount freeWhenDone:NO];
        NSString *key = P18IconSegmentationCacheKey(input, width, dark);
        const std::size_t resultSize = dark ? byteCount : width * height;
        NSData *result = key ? P18CachedIconSegmentation(key, resultSize) : nil;
        if (!result) {
            std::vector<std::uint8_t> output(resultSize);
            bool segmented =
                palette18::segmentIcon(width, height, rgba.data(), dark ? nullptr : output.data(),
                                       dark ? output.data() : nullptr);
            result =
                segmented ? [NSData dataWithBytes:output.data() length:output.size()] : NSData.data;
            if (key)
                P18CacheIconSegmentation(key, result);
        }
        if (!result.length)
            return NULL;
        NSData *resultData = result;
        if (!dark) {
            NSMutableData *expanded = [NSMutableData dataWithLength:byteCount];
            auto *pixels = static_cast<std::uint8_t *>(expanded.mutableBytes);
            const auto *mask = static_cast<const std::uint8_t *>(result.bytes);
            for (std::size_t index = 0; index < result.length; ++index) {
                pixels[index * 4] = pixels[index * 4 + 1] = pixels[index * 4 + 2] =
                    pixels[index * 4 + 3] = mask[index];
            }
            resultData = expanded;
        }
        // Native ISIconSegmentation constructs its result in sRGB, even when
        // the original 8-bit channel data came from a different RGB profile.
        CGDataProviderRef resultProvider =
            CGDataProviderCreateWithCFData((__bridge CFDataRef)resultData);
        if (!resultProvider)
            return NULL;
        CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
        CGImageRef image =
            CGImageCreate(width, height, 8, 32, width * 4, space, kCGImageAlphaPremultipliedLast,
                          resultProvider, NULL, false, kCGRenderingIntentDefault);
        CGColorSpaceRelease(space);
        CGDataProviderRelease(resultProvider);
        return image;
    } catch (const std::bad_alloc &) {
        return NULL;
    }
}
