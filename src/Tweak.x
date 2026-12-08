#import "springboard/P18Hooks.h"
#import "springboard/icons/P18LiveIconAppearance.h"
#import "consumers/P18ConsumerIcons.h"
#import "customization/P18TweakPreferences.h"

%ctor {
    @autoreleasepool {
        NSString *bundleIdentifier = NSBundle.mainBundle.bundleIdentifier;
        if ([bundleIdentifier isEqualToString:@"com.apple.springboard"]) {
            if (!P18RecordSpringBoardLaunchPreferences()) {
                P18PublishAppearance(P18IconImageStyleLight, nil);
                return;
            }
            P18InstallLifecycleHooks();
            P18InstallEditMenuHooks();
            P18InstallWallpaperHooks();
            P18InstallIconSizeHooks();
            P18InstallIconSpacingHooks();
            P18InstallWidgetSizeHooks();
            P18InstallIconAppearanceHooks();
            P18InstallLiveIconAppearanceHooks();
            P18InstallNotificationIconHooks();
        } else if ([NSProcessInfo.processInfo.processName isEqualToString:@"sharingd"]) {
            P18InstallShareExtensionIconHook();
        } else {
            BOOL applicationProcess = [NSBundle.mainBundle.bundleURL.pathExtension isEqualToString:@"app"];
            BOOL preferencesProcess = [bundleIdentifier isEqualToString:@"com.apple.Preferences"];
            if (preferencesProcess && P18TweakWasEnabledAtLaunch()) {
                P18InstallSettingsIconHook();
            }
            if (applicationProcess || preferencesProcess) {
                P18InstallShareIconHook();
            }
            P18InstallHostedShareIconHook();
        }
    }
}
