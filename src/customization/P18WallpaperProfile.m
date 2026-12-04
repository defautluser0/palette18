#import "P18WallpaperProfile.h"

NSString *P18WallpaperProfileIdentifier(NSUserDefaults *defaults, NSString *nativeIdentifier) {
    static NSString *const key = @"LastActiveWallpaper";
    id last = [defaults objectForKey:key];
    if (nativeIdentifier.length) {
        if (![nativeIdentifier isEqual:last])
            [defaults setObject:nativeIdentifier forKey:key];
        return nativeIdentifier;
    }
    return [last isKindOfClass:NSString.class] && [last length] ? last : nil;
}
