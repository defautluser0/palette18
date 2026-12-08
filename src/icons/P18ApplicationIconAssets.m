#import "P18ApplicationIconAssets.h"

#import "../private/CoreUI.h"
#import "../private/LaunchServices.h"
#import "../private/LiveIcons.h"

#import <dlfcn.h>
#import <objc/runtime.h>
#import <math.h>

@interface P18ApplicationIconCatalog : NSObject
@property (nonatomic, strong) CUICatalog *catalog;
@property (nonatomic, copy) NSString *iconName;
@end

@implementation P18ApplicationIconCatalog
@end

static NSCache<NSString *, P18ApplicationIconCatalog *> *P18ApplicationCatalogs(void) {
    static NSCache *cache;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        cache = [NSCache new];
        cache.countLimit = 32;
    });
    return cache;
}

static BOOL P18CoreUIIconLookupIsAvailable(void) {
    static BOOL available;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        Class proxy = NSClassFromString(@"LSApplicationProxy");
        Class catalog = NSClassFromString(@"CUICatalog");
        Class image = NSClassFromString(@"CUINamedImage");
        available = class_getClassMethod(proxy, @selector(applicationProxyForIdentifier:)) &&
                    class_getInstanceMethod(proxy, @selector(bundleURL)) &&
                    class_getInstanceMethod(proxy, @selector(alternateIconName)) &&
                    class_getInstanceMethod(catalog, @selector(initWithName:fromBundle:error:)) &&
                    class_getInstanceMethod(
                        catalog, @selector(iconImageWithName:scaleFactor:deviceIdiom:deviceSubtype:
                                           displayGamut:layoutDirection:sizeClassHorizontal:
                                           sizeClassVertical:desiredSize:appearanceName:)) &&
                    class_getInstanceMethod(image, @selector(appearance)) &&
                    class_getInstanceMethod(image, @selector(image));
    });
    return available;
}

static CUINamedImage *P18ExplicitAppearanceImage(CUICatalog *catalog, NSString *name,
                                                 NSString *appearance, UIImage *reference,
                                                 UITraitCollection *traits) {
    if (![catalog respondsToSelector:@selector(_themeStore)])
        return nil;
    CUIStructuredThemeStore *store = catalog._themeStore;
    if (![store respondsToSelector:@selector(imagesWithName:)])
        return nil;
    NSInteger idiom = traits.userInterfaceIdiom == UIUserInterfaceIdiomPad ? 2 : 1;
    // The stored facet direction uses CUI's pointing-right/pointing-left values.
    NSInteger direction =
        traits.layoutDirection == UITraitEnvironmentLayoutDirectionRightToLeft ? 4 : 5;
    NSInteger gamut = traits.displayGamut == UIDisplayGamutP3 ? 2 : 1;
    CGFloat target = round(reference.size.width * reference.scale);
    CUINamedImage *best = nil;
    NSUInteger bestScore = NSUIntegerMax;
    for (CUINamedImage *candidate in [store imagesWithName:name]) {
        if (![candidate respondsToSelector:@selector(image)] ||
            ![candidate respondsToSelector:@selector(size)] ||
            ![candidate.appearance isEqualToString:appearance])
            continue;
        if (candidate.idiom != 0 && candidate.idiom != idiom)
            continue;
        if (candidate.layoutDirection != 0 && candidate.layoutDirection != direction)
            continue;
        if (candidate.displayGamut != 0 && candidate.displayGamut != gamut)
            continue;
        CGSize size = candidate.size;
        CGFloat pixels = round(size.width * candidate.scale);
        if (size.width != size.height || !isfinite(pixels) || pixels < 1 || pixels > 4096)
            continue;
        // Fixed-size icon renditions are used at their exact output size. A
        // different size resolves to the master instead of stretching a small icon.
        NSUInteger score = pixels == target ? 0 : pixels == 1024 ? 16 : 32;
        score += candidate.idiom == idiom ? 0 : 4;
        score += candidate.displayGamut == gamut ? 0 : 2;
        score += candidate.layoutDirection == direction ? 0 : 1;
        if (score < bestScore) {
            best = candidate;
            bestScore = score;
        }
    }
    return best;
}

static UIImage *P18UnmaskedIcon(NSString *identifier, SEL initializer, P18NativeIconFormat format,
                                CGSize size, CGFloat scale) {
    static Class descriptorClass, iconClass;
    static NSString *tableDescriptorName, *homeDescriptorName;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        void *services =
            dlopen("/System/Library/PrivateFrameworks/IconServices.framework/IconServices",
                   RTLD_LAZY | RTLD_LOCAL);
        CFStringRef const *table =
            services ? dlsym(services, "kISImageDescriptorTableUIName") : NULL;
        CFStringRef const *home = services ? dlsym(services, "kISImageDescriptorHomeScreen") : NULL;
        Class descriptor = NSClassFromString(@"ISImageDescriptor");
        Class icon = NSClassFromString(@"ISIcon");
        if ([descriptor respondsToSelector:@selector(imageDescriptorNamed:)] &&
            [descriptor instancesRespondToSelector:@selector(setSize:)] &&
            [descriptor instancesRespondToSelector:@selector(setScale:)] &&
            [descriptor instancesRespondToSelector:@selector(setShouldApplyMask:)] && icon) {
            descriptorClass = descriptor;
            iconClass = icon;
            tableDescriptorName = table ? (__bridge NSString *)*table : nil;
            homeDescriptorName = home ? (__bridge NSString *)*home : nil;
        }
    });
    NSString *descriptorName =
        format == P18NativeIconFormatHomeScreen ? homeDescriptorName : tableDescriptorName;
    if (!descriptorName)
        return nil;
    ISImageDescriptor *descriptor = [descriptorClass imageDescriptorNamed:descriptorName];
    if (!descriptor)
        return nil;
    descriptor.size = size;
    descriptor.scale = scale;
    descriptor.shouldApplyMask = NO;
    // ISIcon allocates an ISIconFactory, which owns the bundle and type initializers.
    ISIcon *factory = [iconClass alloc];
    ISIcon *icon = nil;
    if ([factory respondsToSelector:initializer]) {
        icon = initializer == @selector(initWithType:)
                   ? [factory initWithType:identifier]
                   : [factory initWithBundleIdentifier:identifier];
    }
    if (![icon respondsToSelector:@selector(imageForImageDescriptor:)])
        return nil;
    __attribute__((objc_precise_lifetime)) ISImage *result =
        [icon imageForImageDescriptor:descriptor];
    CGImageRef image = result.CGImage;
    if (!image)
        return nil;
    return [UIImage imageWithCGImage:image scale:scale orientation:UIImageOrientationUp];
}

@implementation P18ApplicationIconAssets

+ (UIImage *)unmaskedHomeScreenArtworkForBundleIdentifier:(NSString *)identifier {
    // Application segmentation needs the square artwork at Home Screen resolution,
    // even when the consumer displays a 29 pt icon.
    const CGFloat side = 60, scale = 3;
    const size_t pixelSide = (size_t)(side * scale);
    UIImage *image = P18UnmaskedIcon(identifier, @selector(initWithBundleIdentifier:),
                                     P18NativeIconFormatHomeScreen, CGSizeMake(side, side), scale);
    CGImageRef pixels = image.CGImage;
    if (!pixels || CGImageGetWidth(pixels) != pixelSide || CGImageGetHeight(pixels) != pixelSide)
        return nil;
    return image;
}

+ (UIImage *)unmaskedIconForBundleIdentifier:(NSString *)identifier
                                      format:(P18NativeIconFormat)format
                              referenceImage:(UIImage *)reference {
    return P18UnmaskedIcon(identifier, @selector(initWithBundleIdentifier:), format, reference.size,
                           reference.scale);
}

+ (UIImage *)unmaskedIconForGraphicType:(NSString *)type
                                 format:(P18NativeIconFormat)format
                         referenceImage:(UIImage *)reference {
    return P18UnmaskedIcon(type, @selector(initWithType:), format, reference.size, reference.scale);
}

+ (BOOL)hasAlternateIconForBundleIdentifier:(NSString *)identifier {
    Class proxyClass = NSClassFromString(@"LSApplicationProxy");
    if (!identifier.length ||
        ![proxyClass respondsToSelector:@selector(applicationProxyForIdentifier:)])
        return NO;
    LSApplicationProxy *proxy = [proxyClass applicationProxyForIdentifier:identifier];
    return [proxy respondsToSelector:@selector(alternateIconName)] &&
           proxy.alternateIconName.length > 0;
}

+ (UIImage *)imageForBundleIdentifier:(NSString *)identifier
                           appearance:(P18SystemIconAssetAppearance)appearance
                       referenceImage:(UIImage *)reference
                               traits:(UITraitCollection *)traits {
    if (!identifier.length || !reference.CGImage || !P18CoreUIIconLookupIsAvailable()) {
        return nil;
    }
    LSApplicationProxy *proxy =
        [NSClassFromString(@"LSApplicationProxy") applicationProxyForIdentifier:identifier];
    NSURL *url = proxy.bundleURL;
    if (!url.isFileURL) {
        return nil;
    }
    NSBundle *bundle = [NSBundle bundleWithURL:url];
    if (!bundle) {
        return nil;
    }
    NSString *alternate = proxy.alternateIconName;
    NSString *catalogKey = [NSString
        stringWithFormat:@"%@/%@/%ld", url.path, alternate ?: @"", (long)traits.userInterfaceIdiom];
    P18ApplicationIconCatalog *entry = [P18ApplicationCatalogs() objectForKey:catalogKey];
    if (!entry) {
        NSDictionary *icons = nil;
        if (traits.userInterfaceIdiom == UIUserInterfaceIdiomPad) {
            icons = bundle.infoDictionary[@"CFBundleIcons~ipad"];
        }
        if (![icons isKindOfClass:NSDictionary.class]) {
            icons = bundle.infoDictionary[@"CFBundleIcons"];
        }
        NSDictionary *selected = nil;
        if ([icons isKindOfClass:NSDictionary.class]) {
            if (alternate.length) {
                NSDictionary *alternates = icons[@"CFBundleAlternateIcons"];
                selected =
                    [alternates isKindOfClass:NSDictionary.class] ? alternates[alternate] : nil;
            } else {
                selected = icons[@"CFBundlePrimaryIcon"];
            }
        }
        NSString *name =
            [selected isKindOfClass:NSDictionary.class] ? selected[@"CFBundleIconName"] : nil;
        if (!name && !alternate.length)
            name = bundle.infoDictionary[@"CFBundleIconName"];
        if (![name isKindOfClass:NSString.class] || !name.length) {
            return nil;
        }
        CUICatalog *catalog = [[NSClassFromString(@"CUICatalog") alloc] initWithName:@"Assets"
                                                                          fromBundle:bundle
                                                                               error:nil];
        if (!catalog) {
            return nil;
        }
        entry = [P18ApplicationIconCatalog new];
        entry.catalog = catalog;
        entry.iconName = name;
        [P18ApplicationCatalogs() setObject:entry forKey:catalogKey];
    }
    NSString *name = appearance == P18SystemIconAssetAppearanceDark ? @"UIAppearanceDark"
                                                                    : @"ISAppearanceTintable";
    // CoreUI's idiom values differ from UIUserInterfaceIdiom. A phone catalog
    // lookup using UIKit's numeric phone value selects universal art instead.
    NSInteger idiom = traits.userInterfaceIdiom == UIUserInterfaceIdiomPad ? 2 : 1;
    NSInteger gamut = traits.displayGamut == UIDisplayGamutP3 ? 2 : 1;
    NSInteger direction =
        traits.layoutDirection == UITraitEnvironmentLayoutDirectionRightToLeft ? 4 : 5;
    @synchronized(entry) {
        CUINamedImage *image = [entry.catalog iconImageWithName:entry.iconName
                                                    scaleFactor:reference.scale
                                                    deviceIdiom:idiom
                                                  deviceSubtype:0
                                                   displayGamut:gamut
                                                layoutDirection:direction
                                            sizeClassHorizontal:0
                                              sizeClassVertical:0
                                                    desiredSize:reference.size
                                                 appearanceName:name];
        // Unknown appearance names can resolve successfully to UIAppearanceAny
        // on iOS 16. That result must continue through the fallback pipeline.
        if (![image.appearance isEqualToString:name] || !image.image) {
            // iOS 16's icon lookup can reject a newer appearance even when
            // CoreUI can decode the exact named facet from that same catalog.
            image =
                P18ExplicitAppearanceImage(entry.catalog, entry.iconName, name, reference, traits);
            if (!image.image)
                return nil;
        }
        return [UIImage imageWithCGImage:image.image
                                   scale:reference.scale
                             orientation:UIImageOrientationUp];
    }
}

@end
