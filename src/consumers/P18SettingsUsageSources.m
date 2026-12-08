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
        NSDictionary *entry = [specifier propertyForKey:@"APP_ENERGY_ENTRY"];
        if (![entry isKindOfClass:NSDictionary.class])
            return nil;
        NSNumber *kind = entry[@"PLBatteryUIAppTypeKey"];
        NSString *identifier = entry[@"PLBatteryUIAppBundleIDKey"];
        if (![kind isKindOfClass:NSNumber.class] || ![identifier isKindOfClass:NSString.class] ||
            !identifier.length)
            return nil;
        if (kind.integerValue == 0)
            return identifier;

        // BatteryUsageUI 19D52 and 22H374 use these keys for system activity.
        if ([identifier isEqualToString:@"Flashlight"])
            return @"com.apple.graphic-icon.flashlight";
        if ([identifier isEqualToString:@"HLS"]) {
            return UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPad
                       ? @"com.apple.graphic-icon.apps-on-ipad"
                       : @"com.apple.graphic-icon.apps-on-iphone";
        }
        if ([identifier isEqualToString:@"PoorCellCondition"])
            return @"com.apple.graphic-icon.cellular-settings";
        if ([identifier isEqualToString:@"EN"])
            return @"com.apple.graphic-icon.exposure-notifications";
        return nil;
    }

    if (P18SpecifierHasCellClass(cellClass, @"STStorageSystemCell"))
        return @"com.apple.graphic-icon.internal-drive";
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
