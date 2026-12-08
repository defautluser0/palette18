#import "P18SettingsPrivacySources.h"

#import "../private/P18IconConsumers.h"

typedef struct {
    __unsafe_unretained NSString *label;
    __unsafe_unretained NSString *detail;
    __unsafe_unretained NSString *iconCache;
    __unsafe_unretained NSString *identifier;
} P18PrivacyIconSource;

// These fields are copied from the privacy row specifiers on iPhone10,6
// (20H392) and iPad7,5 (22H374). Matching the row's label, detail controller,
// and iconCache keeps these short cache keys scoped to the Privacy pane.
static const P18PrivacyIconSource P18PrivacyIconSources[] = {
    {@"LOCATION", @"PUILocationServicesListController", @"Location",
     @"com.apple.graphic-icon.location"},
    {@"BT_PERIPHERAL", @"PUITCCAccessController", @"BluetoothSharing",
     @"com.apple.graphic-icon.bluetooth"},
    {@"LOCAL_NETWORK", @"PUINetworkController", @"Network",
     @"com.apple.graphic-icon.internet-sharing"},
    {@"NEARBY_INTERACTIONS", @"PUITCCAccessController", @"NearbyInteractions",
     @"com.apple.graphic-icon.nearby-interactions"},
    {@"MICROPHONE", @"PUITCCAccessController", @"Microphone",
     @"com.apple.graphic-icon.microphone-access"},
    {@"SPEECH_RECOGNITION", @"PUITCCAccessController", @"SpeechRecognition",
     @"com.apple.graphic-icon.waveform"},
    {@"CAMERA", @"PUITCCAccessController", @"Camera", @"com.apple.graphic-icon.camera"},
    {@"HEALTH_DATA", nil, @"HealthData", @"com.apple.graphic-icon.health-data"},
    {@"FOCUS", @"FCUISettingsAvailabilityStatusListController", @"DND",
     @"com.apple.graphic-icon.focus"},
    {@"CONTACTLESS_NFC", @"PUITCCAccessController", nil,
     @"com.apple.graphic-icon.contactless-and-nfc"},
    {@"SECURE_ELEMENT", @"PUITCCAccessController", nil, @"com.apple.graphic-icon.secure-element"},
    {@"PASSKEYS", @"PUITCCAccessController", nil, @"com.apple.graphic-icon.person-passkey"},
    {@"WILLOW", @"PUITCCAccessController", @"HomeData", @"com.apple.Home"},
    {@"MEDIALIBRARY", @"PUITCCAccessController", @"MediaLibrary", @"com.apple.Music"},
    {@"FILEACCESS", @"PUIFileAccessController", @"Files", @"com.apple.DocumentsApp"},
};

static BOOL P18PrivacyPropertyMatches(PSSpecifier *specifier, NSString *key, NSString *expected) {
    id value = [specifier propertyForKey:key];
    if (!expected)
        return value == nil;
    return [value isKindOfClass:NSString.class] && [value isEqualToString:expected];
}

NSString *P18SettingsPrivacyIconIdentifierForSpecifier(PSSpecifier *specifier) {
    if (!specifier)
        return nil;

    // On iOS 18 the plist replaces iconCache with this direct IconServices ID.
    id typeIdentifier = [specifier propertyForKey:@"iconUTTypeIdentifier"];
    if ([typeIdentifier isKindOfClass:NSString.class] &&
        [typeIdentifier hasPrefix:@"com.apple.graphic-icon."]) {
        return typeIdentifier;
    }

    id specifierID = [specifier propertyForKey:@"id"];
    BOOL hasIdentifier = [specifierID isKindOfClass:NSString.class];
    // The two programmatic rows have no target. Identify their actual detail
    // controllers so Motion in Accessibility can keep its own artwork.
    if (![specifier respondsToSelector:@selector(target)] ||
        ![specifier.target isKindOfClass:NSClassFromString(@"PUIPrivacyController")]) {
        if (!hasIdentifier ||
            !([specifierID isEqualToString:@"MOTION"] ||
              [specifierID isEqualToString:@"PRIVACY_REPORT"]) ||
            ![specifier respondsToSelector:@selector(detailControllerClass)])
            return nil;
        Class detail = specifier.detailControllerClass;
        if ([specifierID isEqualToString:@"MOTION"] && detail &&
            detail == NSClassFromString(@"PUIMotionFitnessController"))
            return @"com.apple.graphic-icon.motion-and-fitness";
        if ([specifierID isEqualToString:@"PRIVACY_REPORT"] && detail &&
            detail == NSClassFromString(@"PUIReportController"))
            return @"com.apple.graphic-icon.app-privacy-report";
        return nil;
    }

    // These runtime-created public rows are not in Privacy.plist on iOS 16.
    // Their stable specifier IDs and native UIImage sources were inspected on
    // 20H392; the matching IconServices identifiers are present in 22H374's
    // PrivacyAndSecuritySettings bundle.
    if (hasIdentifier) {
        static NSDictionary<NSString *, NSString *> *runtimeIdentifiers;
        static dispatch_once_t once;
        dispatch_once(&once, ^{
            runtimeIdentifiers = @{
                @"USER_TRACKING": @"com.apple.graphic-icon.app-tracking-transparency",
                @"ALMANAC": @"com.apple.graphic-icon.research-sensor-and-usage-data",
                @"MOTION": @"com.apple.graphic-icon.motion-and-fitness",
                @"SAFETY_CHECK": @"com.apple.graphic-icon.safety-check",
                @"PROBLEM_REPORTING": @"com.apple.graphic-icon.analytics-and-improvements",
                @"ADVERTISING": @"com.apple.graphic-icon.apple-advertising",
                @"PRIVACY_REPORT": @"com.apple.graphic-icon.app-privacy-report",
                @"LOCKDOWN_MODE": @"com.apple.graphic-icon.privacy",
            };
        });
        NSString *identifier = runtimeIdentifiers[specifierID];
        if (identifier)
            return identifier;
    }

    for (NSUInteger index = 0;
         index < sizeof(P18PrivacyIconSources) / sizeof(P18PrivacyIconSources[0]); index++) {
        const P18PrivacyIconSource *source = &P18PrivacyIconSources[index];
        if (!P18PrivacyPropertyMatches(specifier, @"label", source->label) ||
            !P18PrivacyPropertyMatches(specifier, @"detail", source->detail) ||
            !P18PrivacyPropertyMatches(specifier, @"iconCache", source->iconCache)) {
            continue;
        }
        return source->identifier;
    }

    return nil;
}
