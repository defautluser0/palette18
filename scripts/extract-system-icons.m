#import <Foundation/Foundation.h>
#import <ImageIO/ImageIO.h>

struct _renditionkeytoken {
    unsigned short identifier;
    unsigned short value;
};

@interface CUIRenditionKey : NSObject
@property (readonly) struct _renditionkeytoken *keyList;
@end

@interface CUIThemeRendition : NSObject
@property (nonatomic, readonly) CGFloat scale;
@property (nonatomic, readonly) NSString *name;
@property (nonatomic, readonly) CGImageRef unslicedImage;
@end

@interface CUICommonAssetStorage : NSObject
@property (readonly) NSArray<CUIRenditionKey *> *allAssetKeys;
@end

@interface CUIStructuredThemeStore : NSObject
@property (readonly) CUICommonAssetStorage *themeStore;
- (CUIThemeRendition *)renditionWithKey:(const struct _renditionkeytoken *)key;
@end

@interface CUICatalog : NSObject
- (instancetype)initWithURL:(NSURL *)url error:(NSError **)error;
- (CUIStructuredThemeStore *)_themeStore;
@end

static unsigned short nameIdentifier(CUIRenditionKey *key) {
    const struct _renditionkeytoken *tokens = key.keyList;
    if (!tokens) {
        return 0;
    }
    for (NSUInteger i = 0; i < 32 && tokens[i].identifier != 0; i++) {
        if (tokens[i].identifier == 17) {
            return tokens[i].value;
        }
    }
    return 0;
}

static BOOL colorSpaceMatches(NSString *actual, NSString *expected) {
    if ([expected isEqualToString:@"any"]) {
        return YES;
    }
    if ([expected isEqualToString:@"srgb"]) {
        return [actual isEqualToString:@"kCGColorSpaceSRGB"];
    }
    if ([expected isEqualToString:@"extended-srgb"]) {
        return [actual isEqualToString:@"kCGColorSpaceExtendedSRGB"] ||
               [actual isEqualToString:@"kCGColorSpaceDisplayP3"];
    }
    if ([expected isEqualToString:@"gray"]) {
        return [actual containsString:@"Gray"] || [actual containsString:@"gray"];
    }
    return NO;
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        if (argc < 3) {
            fprintf(stderr, "usage: extract-system-icons <Assets.car> <output-dir> [rendition#name-id|colorspace=output.png ...]\n");
            return 2;
        }

        NSString *catalogPath = [NSString stringWithUTF8String:argv[1]];
        NSString *outputPath = [NSString stringWithUTF8String:argv[2]];
        NSBundle *coreUI = [NSBundle bundleWithPath:@"/System/Library/PrivateFrameworks/CoreUI.framework"];
        if (![coreUI load]) {
            fprintf(stderr, "failed to load CoreUI.framework\n");
            return 1;
        }

        NSError *error = nil;
        CUICatalog *catalog = [[CUICatalog alloc] initWithURL:[NSURL fileURLWithPath:catalogPath] error:&error];
        if (!catalog) {
            fprintf(stderr, "CoreUI could not read %s: %s\n", catalogPath.UTF8String, error.localizedDescription.UTF8String ?: "unknown error");
            return 1;
        }

        NSMutableDictionary<NSString *, NSDictionary<NSString *, NSString *> *> *requested = [NSMutableDictionary dictionary];
        for (int i = 3; i < argc; i++) {
            NSString *mapping = [NSString stringWithUTF8String:argv[i]];
            NSRange equals = [mapping rangeOfString:@"="];
            NSRange separator = [mapping rangeOfString:@"|"];
            NSRange identifierSeparator = [mapping rangeOfString:@"#"];
            if (equals.location == NSNotFound || separator.location == NSNotFound ||
                identifierSeparator.location == NSNotFound || identifierSeparator.location > separator.location ||
                separator.location > equals.location) {
                fprintf(stderr, "invalid rendition mapping: %s\n", argv[i]);
                return 2;
            }
            NSString *name = [mapping substringToIndex:identifierSeparator.location];
            NSString *identifier = [mapping substringWithRange:NSMakeRange(identifierSeparator.location + 1,
                                                                            separator.location - identifierSeparator.location - 1)];
            NSString *colorSpace = [mapping substringWithRange:NSMakeRange(separator.location + 1,
                                                                            equals.location - separator.location - 1)];
            NSString *filename = [mapping substringFromIndex:equals.location + 1];
            if (filename.length == 0 || [filename containsString:@"/"] || [filename containsString:@"\\"]) {
                fprintf(stderr, "invalid output filename: %s\n", argv[i]);
                return 2;
            }
            requested[[NSString stringWithFormat:@"%@#%@|%@", name, identifier, colorSpace]] = @{
                @"name": name,
                @"identifier": identifier,
                @"colorSpace": colorSpace,
                @"filename": filename,
            };
        }

        if (![NSFileManager.defaultManager createDirectoryAtPath:outputPath
                                    withIntermediateDirectories:YES
                                                     attributes:nil
                                                          error:&error]) {
            fprintf(stderr, "failed to create output directory: %s\n", error.localizedDescription.UTF8String ?: "unknown error");
            return 1;
        }

        CUIStructuredThemeStore *themeStore = catalog._themeStore;
        CUICommonAssetStorage *storage = themeStore.themeStore;
        NSMutableSet<NSString *> *exported = [NSMutableSet set];

        for (CUIRenditionKey *key in storage.allAssetKeys) {
            @autoreleasepool {
                CUIThemeRendition *rendition = [themeStore renditionWithKey:key.keyList];
                NSString *name = rendition.name ?: @"";
                CGImageRef image = rendition.unslicedImage;
                if (!image) {
                    continue;
                }

                NSString *colorName = (__bridge NSString *)CGColorSpaceGetName(CGImageGetColorSpace(image));
                NSString *identifier = [NSString stringWithFormat:@"%u", nameIdentifier(key)];
                for (NSString *mappingKey in requested) {
                    NSDictionary<NSString *, NSString *> *mapping = requested[mappingKey];
                    if (![name isEqualToString:mapping[@"name"]] ||
                        ![identifier isEqualToString:mapping[@"identifier"]] ||
                        !colorSpaceMatches(colorName ?: @"", mapping[@"colorSpace"])) {
                        continue;
                    }

                    size_t width = CGImageGetWidth(image);
                    size_t height = CGImageGetHeight(image);
                    if (width == 0 || height == 0 || width > 1024 || height > 1024) {
                        continue;
                    }

                    NSString *destination = [outputPath stringByAppendingPathComponent:mapping[@"filename"]];
                    CGImageDestinationRef imageDestination = CGImageDestinationCreateWithURL((__bridge CFURLRef)[NSURL fileURLWithPath:destination], CFSTR("public.png"), 1, NULL);
                    if (!imageDestination) {
                        fprintf(stderr, "failed to create PNG destination: %s\n", destination.UTF8String);
                        return 1;
                    }
                    CGImageDestinationAddImage(imageDestination, image, NULL);
                    BOOL written = CGImageDestinationFinalize(imageDestination);
                    CFRelease(imageDestination);
                    if (!written) {
                        fprintf(stderr, "failed to write PNG: %s\n", destination.UTF8String);
                        return 1;
                    }

                    [exported addObject:mappingKey];
                    printf("%s\t%zux%zu\t%s\t%s\n", name.UTF8String, width, height, colorName.UTF8String ?: "?", mapping[@"filename"].UTF8String);
                }
            }
        }

        BOOL complete = exported.count == requested.count;
        for (NSString *mappingKey in requested) {
            if (![exported containsObject:mappingKey]) {
                NSDictionary<NSString *, NSString *> *mapping = requested[mappingKey];
                fprintf(stderr, "rendition not found: %s (%s)\n", mapping[@"name"].UTF8String, mapping[@"colorSpace"].UTF8String);
            }
        }
        fprintf(stderr, "exported %lu of %lu requested renditions\n", (unsigned long)exported.count, (unsigned long)requested.count);
        return complete ? 0 : 1;
    }
}
