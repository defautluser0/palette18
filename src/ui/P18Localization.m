#import "P18Localization.h"
#import "../private/P18JailbreakPath.h"

NSBundle *P18ResourceBundle(void) {
    static NSBundle *bundle;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        bundle = [NSBundle
            bundleWithPath:P18JailbreakPath(@"/Library/Application Support/Palette18.bundle")];
    });
    return bundle;
}

NSString *P18LocalizedString(NSString *key) {
    return [P18ResourceBundle() localizedStringForKey:key value:key table:nil] ?: key;
}
