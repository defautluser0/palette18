#import "P18SettingsGeneralSources.h"

#import "../private/BaseBoard.h"
#import "../private/P18IconConsumers.h"

static NSString *P18AboutIconIdentifier(void) {
    UIUserInterfaceIdiom idiom = UIDevice.currentDevice.userInterfaceIdiom;
    if (idiom == UIUserInterfaceIdiomPad)
        return @"com.apple.graphic-icon.about-current-device";
    if (idiom != UIUserInterfaceIdiomPhone)
        return nil;

    Class platformClass = NSClassFromString(@"BSPlatform");
    BSPlatform *platform = [platformClass respondsToSelector:@selector(sharedInstance)]
                               ? [platformClass sharedInstance]
                               : nil;
    if (![platform respondsToSelector:@selector(homeButtonType)])
        return nil;
    return platform.homeButtonType == 2 ? @"com.apple.graphic-icon.about-iphone-no-home-button"
                                        : @"com.apple.graphic-icon.iphone-home-button";
}

NSString *P18SettingsGeneralIconIdentifier(PSSpecifier *specifier) {
    if (![specifier respondsToSelector:@selector(target)])
        return nil;

    id target = specifier.target;
    id row = [specifier propertyForKey:@"id"];
    if (![target isKindOfClass:NSClassFromString(@"PSGGeneralController")]) {
        if (![row isKindOfClass:NSString.class])
            return nil;
        // On iOS 15 these bundles supply their own rows to General.
        if ([row isEqualToString:@"FONT_SETTING"] &&
            [target isKindOfClass:NSClassFromString(@"FontSettingsController")])
            return @"com.apple.graphic-icon.fonts";
        if ([row isEqualToString:@"ManagedConfigurationList"] &&
            [target isKindOfClass:NSClassFromString(@"MCUIBundleController")])
            return @"com.apple.graphic-icon.device-management";
        return nil;
    }

    if (![row isKindOfClass:NSString.class]) {
        // Older General plists identify About by its detail controller.
        Class aboutController = NSClassFromString(@"PSGAboutController");
        if (aboutController && [specifier respondsToSelector:@selector(detailControllerClass)] &&
            specifier.detailControllerClass == aboutController)
            return P18AboutIconIdentifier();
        row = [specifier propertyForKey:@"label"];
    }
    if (![row isKindOfClass:NSString.class])
        return nil;
    if ([row isEqualToString:@"About"])
        return P18AboutIconIdentifier();

    static NSDictionary<NSString *, NSString *> *types;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        types = @{
            @"AIRDROP_LINK": @"com.apple.graphic-icon.airdrop",
            @"AUTO_CONTENT_DOWNLOAD": @"com.apple.graphic-icon.background-app-refresh",
            @"CARPLAY": @"com.apple.graphic-icon.carplay",
            @"CONTINUITY_SPEC": @"com.apple.graphic-icon.airplay-video",
            @"DATE_AND_TIME": @"com.apple.graphic-icon.date-and-time",
            @"DICTIONARY": @"com.apple.graphic-icon.dictionary",
            @"FONT_SETTING": @"com.apple.graphic-icon.fonts",
            @"GAME_CONTROLLER": @"com.apple.graphic-icon.game-controller",
            @"HOME_BUTTON": @"com.apple.graphic-icon.iphone-home-button",
            @"INTERNATIONAL": @"com.apple.graphic-icon.language",
            @"Keyboard": @"com.apple.graphic-icon.keyboard",
            @"LEGAL_AND_REGULATORY": @"com.apple.graphic-icon.legal-and-regulatory",
            @"MATTER_ACCESSORIES": @"com.apple.graphic-icon.matter-accessories",
            @"ManagedConfigurationList": @"com.apple.graphic-icon.device-management",
            @"NFC_LINK": @"com.apple.graphic-icon.contactless-and-nfc",
            @"PiP_SPEC": @"com.apple.graphic-icon.picture-in-picture",
            @"SOFTWARE_UPDATE_LINK": @"com.apple.graphic-icon.software-update",
            @"STORAGE_MGMT": @"com.apple.graphic-icon.external-drive",
        };
    });
    return types[row];
}
