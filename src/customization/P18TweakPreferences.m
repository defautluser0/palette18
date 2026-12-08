#import "P18TweakPreferences.h"

#import <notify.h>

static CFStringRef const P18PreferencesDomain = CFSTR("moe.sayaome.palette18");
static CFStringRef const P18LaunchOptionsKey = CFSTR("SpringBoardLaunchOptions");
static const char P18WidgetTintNotification[] = "moe.sayaome.palette18.widget-tint-changed";
static const char P18TweakIconStylingNotification[] =
    "moe.sayaome.palette18.tweak-icon-styling-changed";
static const char P18AutomaticWallpaperDimmingNotification[] =
    "moe.sayaome.palette18.automatic-wallpaper-dimming-changed";

typedef NS_OPTIONS(NSUInteger, P18PreferenceOptions) {
    P18OptionEnabled = 1 << 0,
    P18OptionTintWidgets = 1 << 1,
    P18OptionSkipIOS18IconAssets = 1 << 2,
};

static BOOL P18PreferenceEnabled(CFStringRef key) {
    Boolean found = false;
    Boolean enabled = CFPreferencesGetAppBooleanValue(key, P18PreferencesDomain, &found);
    return found ? enabled : YES;
}

static BOOL P18SavePreference(CFStringRef key, BOOL enabled) {
    CFPreferencesSetAppValue(key, enabled ? kCFBooleanTrue : kCFBooleanFalse, P18PreferencesDomain);
    return CFPreferencesAppSynchronize(P18PreferencesDomain);
}

BOOL P18TweakIsEnabled(void) {
    return P18PreferenceEnabled(CFSTR("Enabled"));
}

BOOL P18WidgetTintIsEnabled(void) {
    return P18PreferenceEnabled(CFSTR("TintWidgets"));
}

BOOL P18TweakIconStylingIsEnabled(void) {
    return P18PreferenceEnabled(CFSTR("StyleTweakIcons"));
}

BOOL P18AutomaticWallpaperDimmingIsEnabled(void) {
    return P18PreferenceEnabled(CFSTR("DimWallpaperInAutomatic"));
}

BOOL P18IOS18IconAssetsAreEnabled(void) {
    return P18PreferenceEnabled(CFSTR("UseIOS18IconAssets"));
}

static P18PreferenceOptions P18SavedOptions(void) {
    return (P18TweakIsEnabled() ? P18OptionEnabled : 0) |
           (P18WidgetTintIsEnabled() ? P18OptionTintWidgets : 0) |
           (P18IOS18IconAssetsAreEnabled() ? 0 : P18OptionSkipIOS18IconAssets);
}

static P18PreferenceOptions P18LaunchOptions(void) {
    NSNumber *options =
        CFBridgingRelease(CFPreferencesCopyAppValue(P18LaunchOptionsKey, P18PreferencesDomain));
    // Older builds ran with the default artwork and both options on.
    return [options isKindOfClass:NSNumber.class] ? options.unsignedIntegerValue
                                                  : P18OptionEnabled | P18OptionTintWidgets;
}

BOOL P18RecordSpringBoardLaunchPreferences(void) {
    CFPreferencesAppSynchronize(P18PreferencesDomain);
    P18PreferenceOptions launch = P18SavedOptions();
    if (launch != P18LaunchOptions()) {
        CFPreferencesSetAppValue(P18LaunchOptionsKey, (__bridge CFNumberRef) @(launch),
                                 P18PreferencesDomain);
        CFPreferencesAppSynchronize(P18PreferencesDomain);
    }
    return (launch & P18OptionEnabled) != 0;
}

BOOL P18TweakWasEnabledAtLaunch(void) {
    return (P18LaunchOptions() & P18OptionEnabled) != 0;
}

BOOL P18IOS18IconAssetsWereEnabledAtLaunch(void) {
    return (P18LaunchOptions() & P18OptionSkipIOS18IconAssets) == 0;
}

BOOL P18PreferencesRequireRespring(void) {
    CFPreferencesAppSynchronize(P18PreferencesDomain);
    return P18SavedOptions() != P18LaunchOptions();
}

BOOL P18SetTweakEnabled(BOOL enabled) {
    return P18SavePreference(CFSTR("Enabled"), enabled);
}

BOOL P18SetIOS18IconAssetsEnabled(BOOL enabled) {
    return P18SavePreference(CFSTR("UseIOS18IconAssets"), enabled);
}

BOOL P18SetWidgetTintEnabled(BOOL enabled) {
    if (!P18SavePreference(CFSTR("TintWidgets"), enabled))
        return NO;
    notify_post(P18WidgetTintNotification);
    return YES;
}

BOOL P18SetTweakIconStylingEnabled(BOOL enabled) {
    if (!P18SavePreference(CFSTR("StyleTweakIcons"), enabled))
        return NO;
    notify_post(P18TweakIconStylingNotification);
    return YES;
}

BOOL P18SetAutomaticWallpaperDimmingEnabled(BOOL enabled) {
    if (!P18SavePreference(CFSTR("DimWallpaperInAutomatic"), enabled))
        return NO;
    notify_post(P18AutomaticWallpaperDimmingNotification);
    return YES;
}

static void P18ObservePreference(const char *notification, dispatch_block_t handler) {
    int token;
    notify_register_dispatch(notification, &token, dispatch_get_main_queue(),
                             ^(__unused int token) {
                                 CFPreferencesAppSynchronize(P18PreferencesDomain);
                                 handler();
                             });
}

void P18ObserveWidgetTintPreference(dispatch_block_t handler) {
    P18ObservePreference(P18WidgetTintNotification, handler);
}

void P18ObserveTweakIconStylingPreference(dispatch_block_t handler) {
    P18ObservePreference(P18TweakIconStylingNotification, handler);
}

void P18ObserveAutomaticWallpaperDimmingPreference(dispatch_block_t handler) {
    P18ObservePreference(P18AutomaticWallpaperDimmingNotification, handler);
}
