#import "../private/P18JailbreakPath.h"
#import "P18PreferencePaneArtwork.h"
#import "P18TintGraphicArtwork.h"

static NSBundle *P18PreferencePaneBundle(void) {
    static NSBundle *bundle;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        bundle = [NSBundle bundleWithIdentifier:@"moe.sayaome.palette18.preferences"];
        if (!bundle) {
            bundle = [NSBundle
                bundleWithPath:P18JailbreakPath(
                                   @"/Library/PreferenceBundles/Palette18Preferences.bundle")];
        }
    });
    return bundle;
}

static UIImage *P18PreferencePaneImage(NSString *name, CGFloat scale) {
    if (scale != 2.0 && scale != 3.0)
        return nil;
    static NSCache<NSString *, UIImage *> *cache;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        cache = [NSCache new];
        cache.countLimit = 12;
    });
    NSString *cacheKey = [NSString stringWithFormat:@"%@-scale-%.0f", name, scale];
    UIImage *cached = [cache objectForKey:cacheKey];
    if (cached)
        return cached;

    NSBundle *bundle = P18PreferencePaneBundle();
    NSString *scaledName = [NSString stringWithFormat:@"%@@%dx", name, (int)scale];
    NSString *path = [bundle pathForResource:scaledName ofType:@"png" inDirectory:@"Icons"];
    if (!path)
        path = [bundle pathForResource:scaledName ofType:@"png"];
    if (!path)
        return nil;
    UIImage *source = [UIImage imageWithContentsOfFile:path];
    if (!source.CGImage)
        return nil;
    UIImage *image = [UIImage imageWithCGImage:source.CGImage
                                         scale:scale
                                   orientation:UIImageOrientationUp];
    [cache setObject:image forKey:cacheKey];
    return image;
}

static UIImage *P18PreferencePaneArtwork(NSString *prefix, P18IconImageStyle style, UIColor *tint,
                                         CGFloat scale) {
    if (style == P18IconImageStyleLight || style == P18IconImageStyleDark) {
        NSString *appearance = style == P18IconImageStyleLight ? @"Light" : @"Dark";
        return P18PreferencePaneImage([prefix stringByAppendingString:appearance], scale);
    }
    if (style != P18IconImageStyleTinted || !tint)
        return nil;

    UIImage *black = P18PreferencePaneImage([prefix stringByAppendingString:@"TintBlack"], scale);
    UIImage *white = P18PreferencePaneImage([prefix stringByAppendingString:@"TintWhite"], scale);
    return black && white ? P18TintGraphicArtwork(black, white, tint, scale) : nil;
}

UIImage *P18PreferencePaneSettingsRowIcon(P18IconImageStyle style, UIColor *tint, CGFloat scale) {
    return P18PreferencePaneArtwork(@"Palette18Settings", style, tint, scale);
}

UIImage *P18PreferencePaneHeaderIcon(P18IconImageStyle style, UIColor *tint, CGFloat scale) {
    return P18PreferencePaneArtwork(@"Palette18Header-", style, tint, scale);
}
