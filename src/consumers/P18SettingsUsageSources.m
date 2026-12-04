#import "P18SettingsUsageSources.h"

#import "../private/P18IconConsumers.h"

@protocol P18StorageAppIconSource <NSObject>
- (NSString *)bundleIdentifier;
@end

static BOOL P18SpecifierHasCellClass(id cellClass, NSString *name) {
    if (!cellClass)
        return NO;
    return [cellClass isKindOfClass:NSString.class] ? [cellClass isEqualToString:name]
                                                    : cellClass == NSClassFromString(name);
}

NSString *P18SettingsUsageIconIdentifierForSpecifier(PSSpecifier *specifier) {
    id cellClass = [specifier propertyForKey:@"cellClass"];
    if (P18SpecifierHasCellClass(cellClass, @"PLBatteryUIDisplayTableCell")) {
        // BatteryUsageUI on 22H374 forwards the bundle ID to PSLazyIconAppID
        // for type 0 (application). Other types use separate graphic sources.
        NSDictionary *entry = [specifier propertyForKey:@"APP_ENERGY_ENTRY"];
        if (![entry isKindOfClass:NSDictionary.class])
            return nil;
        NSNumber *kind = entry[@"PLBatteryUIAppTypeKey"];
        if (![kind isKindOfClass:NSNumber.class] || kind.integerValue != 0)
            return nil;
        NSString *identifier = entry[@"PLBatteryUIAppBundleIDKey"];
        return [identifier isKindOfClass:NSString.class] && identifier.length ? identifier : nil;
    }

    if (!P18SpecifierHasCellClass(cellClass, @"STStorageAppCell"))
        return nil;
    id<P18StorageAppIconSource> storageApp = [specifier propertyForKey:@"stStorageApp"];
    Class storageAppClass = NSClassFromString(@"STStorageApp");
    if (!storageAppClass || ![storageApp isKindOfClass:storageAppClass])
        return nil;

    id rowID = [specifier propertyForKey:@"id"];
    if ([rowID isKindOfClass:NSString.class]) {
        if ([rowID isEqualToString:@"HEALTH_DATA"]) {
            return @"com.apple.graphic-icon.health-data";
        }
        if ([rowID isEqualToString:@"MAPS_DATA"]) {
            return @"com.apple.Maps";
        }
    }

    if (![storageApp respondsToSelector:@selector(bundleIdentifier)])
        return nil;
    id bundleIdentifier = [storageApp bundleIdentifier];
    return [bundleIdentifier isKindOfClass:NSString.class] && [bundleIdentifier length]
               ? bundleIdentifier
               : nil;
}
