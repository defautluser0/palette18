#import "P18Localization.h"
#import <rootless.h>

NSBundle *P18ResourceBundle(void) {
    static NSBundle *bundle;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        bundle = [NSBundle
            bundleWithPath:ROOT_PATH_NS(@"/Library/Application Support/Palette18.bundle")];
    });
    return bundle;
}

NSString *P18LocalizedString(NSString *key) {
    return [P18ResourceBundle() localizedStringForKey:key value:key table:nil] ?: key;
}
