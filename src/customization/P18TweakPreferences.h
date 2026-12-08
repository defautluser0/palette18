#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Options default to YES. SpringBoard applies the master switch at launch.
FOUNDATION_EXPORT BOOL P18TweakIsEnabled(void);
FOUNDATION_EXPORT BOOL P18WidgetTintIsEnabled(void);
FOUNDATION_EXPORT BOOL P18TweakIconStylingIsEnabled(void);
FOUNDATION_EXPORT BOOL P18AutomaticWallpaperDimmingIsEnabled(void);
FOUNDATION_EXPORT BOOL P18IOS18IconAssetsAreEnabled(void);

/// SpringBoard records the values it starts with, including when the tweak is disabled.
FOUNDATION_EXPORT BOOL P18RecordSpringBoardLaunchPreferences(void);
FOUNDATION_EXPORT BOOL P18TweakWasEnabledAtLaunch(void);
FOUNDATION_EXPORT BOOL P18IOS18IconAssetsWereEnabledAtLaunch(void);
FOUNDATION_EXPORT BOOL P18PreferencesRequireRespring(void);

/// Returns YES once the setting has been saved in the shared preferences domain.
FOUNDATION_EXPORT BOOL P18SetTweakEnabled(BOOL enabled);
FOUNDATION_EXPORT BOOL P18SetWidgetTintEnabled(BOOL enabled);
FOUNDATION_EXPORT BOOL P18SetTweakIconStylingEnabled(BOOL enabled);
FOUNDATION_EXPORT BOOL P18SetAutomaticWallpaperDimmingEnabled(BOOL enabled);
FOUNDATION_EXPORT BOOL P18SetIOS18IconAssetsEnabled(BOOL enabled);

/// Observes subsequent widget-tint changes on the main queue for the process lifetime.
FOUNDATION_EXPORT void P18ObserveWidgetTintPreference(dispatch_block_t handler);
/// Settings applies this option to PreferenceLoader rows as soon as it changes.
FOUNDATION_EXPORT void P18ObserveTweakIconStylingPreference(dispatch_block_t handler);
/// SpringBoard applies automatic wallpaper dimming as soon as this preference changes.
FOUNDATION_EXPORT void P18ObserveAutomaticWallpaperDimmingPreference(dispatch_block_t handler);

NS_ASSUME_NONNULL_END
