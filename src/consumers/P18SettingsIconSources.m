#import "P18SettingsIconSources.h"
#import "P18SettingsAccessibilitySources.h"
#import "P18SettingsUsageSources.h"
#import "P18SettingsPrivacySources.h"
#import "P18SettingsGeneralSources.h"
#import "../customization/P18TweakPreferences.h"

#import "../private/P18IconConsumers.h"

NSString *const P18PreferenceIconPrefix = @"PreferenceLoader/";
NSString *const P18OwnSettingsRowIdentifier =
    @"PreferenceLoader/Palette18Preferences/Palette18Settings.png";

BOOL P18SettingsIconStylingEnabledForIdentifier(NSString *identifier) {
    return ![identifier hasPrefix:P18PreferenceIconPrefix] || P18TweakIconStylingIsEnabled();
}

NSString *P18SettingsPreferenceIconIdentifier(PSSpecifier *specifier) {
    if (![specifier propertyForKey:@"pl_bundle"])
        return nil;
    id bundle = [specifier propertyForKey:@"bundle"];
    id icon = [specifier propertyForKey:@"icon"];
    if (![bundle isKindOfClass:NSString.class] || ![bundle length] ||
        ![icon isKindOfClass:NSString.class] || ![icon length])
        return nil;
    return [NSString stringWithFormat:@"%@%@/%@", P18PreferenceIconPrefix, bundle, icon];
}

// Preferences on 20H392 supplies these built-in rows through iconCache.
// The primary Settings list on 22H374 identifies their IconServices artwork
// separately from the preference bundle that opens when the row is tapped.
// iOS 16's iconCache values are not app identifiers. Keep only the rows whose
// corresponding iOS 18 graphic type or registered app identifier was verified.
static NSDictionary<NSString *, NSString *> *P18SettingsGraphicIdentifiers(void) {
    static NSDictionary<NSString *, NSString *> *identifiers;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        identifiers = @{
            @"Accessibility": @"com.apple.graphic-icon.accessibility",
            @"AirplaneMode": @"com.apple.graphic-icon.airplane-mode",
            @"BatteryUsage": @"com.apple.graphic-icon.battery",
            @"Bluetooth": @"com.apple.graphic-icon.bluetooth",
            @"ClassKit": @"com.apple.application-icon.classkit",
            @"Classroom": @"com.apple.application-icon.classroom",
            @"Camera": @"com.apple.graphic-icon.camera",
            @"CellularData": @"com.apple.graphic-icon.cellular-settings",
            @"ControlCenter": @"com.apple.graphic-icon.control-center",
            @"DeveloperSettings": @"com.apple.graphic-icon.developer-tools",
            @"DND": @"com.apple.graphic-icon.focus",
            @"Display": @"com.apple.graphic-icon.display",
            @"Ethernet": @"com.apple.graphic-icon.ethernet",
            @"ExposureNotification": @"com.apple.graphic-icon.exposure-notifications",
            @"FaceID": @"com.apple.graphic-icon.face-id",
            @"General": @"com.apple.graphic-icon.gear",
            @"HealthData": @"com.apple.graphic-icon.health-data",
            @"NotificationCenter": @"com.apple.graphic-icon.notifications",
            @"Privacy": @"com.apple.graphic-icon.privacy",
            @"PersonalHotspot": @"com.apple.graphic-icon.personal-hotspot",
            @"TouchID": @"com.apple.graphic-icon.touch-id",
            @"Passcode": @"com.apple.graphic-icon.passcode",
            @"ScreenTime": @"com.apple.graphic-icon.screen-time",
            @"Sounds": @"com.apple.graphic-icon.sound",
            @"VideoSubscriber": @"com.apple.graphic-icon.tv-provider",
            @"SOS": @"com.apple.graphic-icon.emergency-sos",
            @"Wallpaper": @"com.apple.graphic-icon.wallpaper",
            @"WiFi": @"com.apple.graphic-icon.wifi",
        };
    });
    return identifiers;
}

static NSDictionary<NSString *, NSString *> *P18SettingsApplicationIdentifiers(void) {
    static NSDictionary<NSString *, NSString *> *identifiers;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        identifiers = @{
            @"AppStore": @"com.apple.AppStore",
            @"Calendar": @"com.apple.mobilecal",
            @"Compass": @"com.apple.compass",
            @"Contacts": @"com.apple.MobileAddressBook",
            @"FaceTime": @"com.apple.facetime",
            @"Freeform": @"com.apple.freeform",
            @"GameCenter": @"com.apple.gamecenter.widgets",
            @"HomeData": @"com.apple.Home",
            @"Health": @"com.apple.Health",
            @"iBooks": @"com.apple.iBooks",
            @"Maps": @"com.apple.Maps",
            @"Music": @"com.apple.Music",
            @"News": @"com.apple.news",
            @"Podcasts": @"com.apple.podcasts",
            @"Stocks": @"com.apple.stocks",
            @"TVApp": @"com.apple.tv",
            @"KeychainSync": @"com.apple.Passwords",
            @"Mail": @"com.apple.mobilemail",
            @"Measure": @"com.apple.measure",
            @"Messages": @"com.apple.MobileSMS",
            @"Notes": @"com.apple.mobilenotes",
            @"Phone": @"com.apple.mobilephone",
            @"Photos": @"com.apple.mobileslideshow",
            @"Reminders": @"com.apple.reminders",
            @"Safari": @"com.apple.mobilesafari",
            @"Shortcuts": @"com.apple.shortcuts",
            @"Translate": @"com.apple.Translate",
            @"VoiceMemos": @"com.apple.VoiceMemos",
            @"Weather": @"com.apple.weather",
            @"Siri": @"com.apple.siri",
        };
    });
    return identifiers;
}

static BOOL P18SettingsSpecifierIsTopLevel(PSSpecifier *specifier) {
    id isTopLevelCell = [specifier propertyForKey:@"isTopLevelCell"];
    if ([isTopLevelCell respondsToSelector:@selector(boolValue)] && [isTopLevelCell boolValue]) {
        return YES;
    }

    id isTopLevel = [specifier propertyForKey:@"isTopLevel"];
    return [isTopLevel respondsToSelector:@selector(boolValue)] && [isTopLevel boolValue];
}

static NSString *P18SettingsWalletIconIdentifier(void) {
    return UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPhone
               ? @"com.apple.Passbook"
               : @"com.apple.PassbookStub";
}

static NSString *P18SettingsHomeScreenIconIdentifier(void) {
    return UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPad
               ? @"com.apple.graphic-icon.apps-on-ipad"
               : @"com.apple.graphic-icon.apps-on-iphone";
}

NSString *P18SettingsIconIdentifierForSpecifier(PSSpecifier *specifier) {
    if (!specifier) {
        return nil;
    }

    NSString *privacy = P18SettingsPrivacyIconIdentifierForSpecifier(specifier);
    if (privacy)
        return privacy;

    id iconCache = [specifier propertyForKey:@"iconCache"];
    if ([iconCache isKindOfClass:NSString.class] && [iconCache length]) {
        if ([iconCache isEqualToString:@"HomeScreen"]) {
            return P18SettingsHomeScreenIconIdentifier();
        }
        if ([iconCache isEqualToString:@"Passbook"]) {
            return P18SettingsWalletIconIdentifier();
        }

        NSString *identifier = P18SettingsGraphicIdentifiers()[iconCache];
        if (identifier) {
            return identifier;
        }

        identifier = P18SettingsApplicationIdentifiers()[iconCache];
        if (identifier) {
            return identifier;
        }
    }

    id specifierIdentifier = [specifier propertyForKey:@"id"];
    if ([specifierIdentifier isKindOfClass:NSString.class]) {
        id target = [specifier respondsToSelector:@selector(target)] ? specifier.target : nil;
        if ([specifierIdentifier isEqualToString:@"VPN"] &&
            (P18SettingsSpecifierIsTopLevel(specifier) ||
             [target isKindOfClass:NSClassFromString(@"VPNBundleController")])) {
            return @"com.apple.graphic-icon.vpn";
        }
        if ([specifierIdentifier isEqualToString:@"PASSBOOK"] &&
            P18SettingsSpecifierIsTopLevel(specifier)) {
            return P18SettingsWalletIconIdentifier();
        }
        if ([specifierIdentifier isEqualToString:@"PREFERRED_LANGUAGE"] &&
            [target isKindOfClass:NSClassFromString(@"PSSystemPolicyForApp")]) {
            return @"com.apple.graphic-icon.language";
        }
    }

    return P18SettingsGeneralIconIdentifier(specifier) ?:
           P18SettingsAccessibilityIconIdentifier(specifier) ?:
           P18SettingsUsageIconIdentifierForSpecifier(specifier);
}
