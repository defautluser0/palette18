#import "P18ConsumerIcons.h"
#import "P18SettingsGeneralSources.h"
#import "P18SettingsStorageCells.h"
#import "P18SettingsPrivacySources.h"
#import "P18SettingsArtwork.h"
#import "../icons/P18SystemIconAssets.h"
#import "../private/P18IconConsumers.h"

#import <dlfcn.h>
#import <objc/runtime.h>
#import <string.h>

%group P18SettingsAppIcons
%hook PSTableCell

- (UIImage *)getLazyIcon {
    if (NSThread.isMainThread) return %orig;
    NSString *identifier = [(PSTableCell *)self getLazyIconID];
    UITraitCollection *traits = [P18SettingsArtwork requestTraitsForCell:(PSTableCell *)self];
    UIImage *icon = %orig;
    if (![identifier isKindOfClass:NSString.class] || !identifier.length ||
        ![identifier isEqualToString:[(PSTableCell *)self getLazyIconID]]) return icon;
    return [P18SettingsArtwork prepareLazyIcon:icon identifier:identifier traits:traits];
}

- (void)refreshCellContentsWithSpecifier:(PSSpecifier *)specifier {
    PSTableCell *cell = (PSTableCell *)self;
    if (![specifier propertyForKey:@"iconImage"]) {
        // Preferences builds the row layout from iconImage. Several iOS 16
        // rows have an empty slot where the iOS 18 model specifies artwork.
        NSString *rowType = P18SettingsGeneralIconIdentifier(specifier) ?:
                            P18SettingsPrivacyIconIdentifierForSpecifier(specifier);
        if (rowType) {
            UIImage *baseline = [P18SystemIconAssets settingsIconForType:rowType
                style:P18IconImageStyleLight scale:cell.traitCollection.displayScale];
            if (baseline) [specifier setProperty:baseline forKey:@"iconImage"];
        }
    }
    [P18SettingsArtwork refreshCell:cell withSpecifier:specifier performingNativeRefresh:^{
        %orig;
    }];
}

- (void)setIcon:(UIImage *)icon {
    if (!P18HandleSettingsIcon((PSTableCell *)self, icon)) %orig;
}

- (void)didMoveToWindow {
    %orig;
    PSTableCell *cell = (PSTableCell *)self;
    [P18SettingsArtwork didMoveToWindow:cell];
}

- (void)prepareForReuse {
    %orig;
    [P18SettingsArtwork prepareForReuse:(PSTableCell *)self];
}

%end
%end

%group P18SettingsMultilineIcons
%hook PSMultilineTableCell
- (void)setContentConfiguration:(id<UIContentConfiguration>)configuration {
    // updateConfigurationUsingState: rebuilds the configuration from PSIconImageKey.
    // Keep its text and layout while supplying the current rendition in that assignment.
    %orig([P18SettingsArtwork contentConfiguration:configuration cell:(PSTableCell *)self]);
}
%end
%end

static BOOL P18SettingsMethodMatches(Class cls, SEL selector, const char *encoding) {
    Method method = class_getInstanceMethod(cls, selector);
    return method && strcmp(method_getTypeEncoding(method), encoding) == 0;
}

void P18InstallSettingsIconHook(void) {
    if (![NSBundle.mainBundle.bundleIdentifier isEqualToString:@"com.apple.Preferences"]) {
        return;
    }

    void *preferences = dlopen("/System/Library/PrivateFrameworks/Preferences.framework/Preferences",
                               RTLD_LAZY | RTLD_LOCAL);
    if (!preferences) {
        return;
    }
    CFStringRef const *property = dlsym(preferences, "PSLazyIconAppID");
    Class cell = objc_getClass("PSTableCell");
    Class specifier = objc_getClass("PSSpecifier");
    if (!property || !*property ||
        !P18SettingsMethodMatches(cell, @selector(specifier), "@16@0:8") ||
        !P18SettingsMethodMatches(cell, @selector(iconImageView), "@16@0:8") ||
        !P18SettingsMethodMatches(cell, @selector(blankIcon), "@16@0:8") ||
        !P18SettingsMethodMatches(cell, @selector(getLazyIcon), "@16@0:8") ||
        !P18SettingsMethodMatches(cell, @selector(getLazyIconID), "@16@0:8") ||
        !P18SettingsMethodMatches(cell, @selector(setIcon:), "v24@0:8@16") ||
        !P18SettingsMethodMatches(cell, @selector(refreshCellContentsWithSpecifier:), "v24@0:8@16") ||
        !P18SettingsMethodMatches(cell, @selector(didMoveToWindow), "v16@0:8") ||
        !P18SettingsMethodMatches(cell, @selector(prepareForReuse), "v16@0:8") ||
        !P18SettingsMethodMatches(specifier, @selector(setProperty:forKey:), "v32@0:8@16@24") ||
        !P18SettingsMethodMatches(specifier, @selector(propertyForKey:), "@24@0:8@16")) {
        return;
    }

    [P18SettingsArtwork configureAppIDProperty:(__bridge NSString *)*property
                      nativeSetterImplementation:class_getMethodImplementation(
                          cell, @selector(setIcon:))];
    %init(P18SettingsAppIcons, PSTableCell = cell);
    Class multiline = objc_getClass("PSMultilineTableCell");
    if (P18SettingsMethodMatches(multiline, @selector(setContentConfiguration:), "v24@0:8@16")) {
        %init(P18SettingsMultilineIcons, PSMultilineTableCell = multiline);
    }
    [P18SettingsArtwork installObservers];
}
