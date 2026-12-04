#import "P18SettingsGeneralSources.h"

#import "../private/P18IconConsumers.h"

NSString *P18SettingsGeneralIconIdentifier(PSSpecifier *specifier) {
    // These IDs belong to the General pane. Other controllers reuse IDs such
    // as About and Keyboard for unrelated rows.
    if (![specifier respondsToSelector:@selector(target)] ||
        ![specifier.target isKindOfClass:NSClassFromString(@"PSGGeneralController")])
        return nil;
    id row = [specifier propertyForKey:@"id"];
    if (![row isKindOfClass:NSString.class])
        return nil;
    // The verified iOS 18 About glyph depicts iPad hardware on both table
    // sizes; do not use it for the iPhone's different native artwork.
    if ([row isEqualToString:@"About"] &&
        UIDevice.currentDevice.userInterfaceIdiom != UIUserInterfaceIdiomPad)
        return nil;

    static NSDictionary<NSString *, NSString *> *types;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        types = @{
            @"AIRDROP_LINK": @"com.apple.graphic-icon.airdrop",
            @"AUTO_CONTENT_DOWNLOAD": @"com.apple.graphic-icon.background-app-refresh",
            @"About": @"com.apple.graphic-icon.about-current-device",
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
