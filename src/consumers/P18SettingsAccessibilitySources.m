#import "P18SettingsAccessibilitySources.h"

#import "../private/P18IconConsumers.h"
#import <dlfcn.h>

static NSString *P18AccessibilityButtonIcon(void) {
    static NSString *identifier;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        void *utilities = dlopen("/System/Library/PrivateFrameworks/"
                                 "AccessibilityUtilities.framework/AccessibilityUtilities",
                                 RTLD_LAZY | RTLD_LOCAL);
        if (!utilities)
            return;

        bool hasTopButton;
        bool hasSideButton;
        bool (*hasCapability)(CFStringRef) = dlsym(utilities, "AXHasCapability");
        if (hasCapability) {
            hasTopButton = hasCapability(CFSTR("AXTopButton"));
            hasSideButton = !hasTopButton && hasCapability(CFSTR("AXSideButton"));
        } else {
            // AccessibilitySettings on iOS 15 calls these predicates directly.
            bool (*deviceHasTopButton)(void) = dlsym(utilities, "AXDeviceHasTopButton");
            bool (*deviceHasSideButton)(void) = dlsym(utilities, "AXDeviceHasSideButton");
            if (!deviceHasTopButton || !deviceHasSideButton)
                return;
            hasTopButton = deviceHasTopButton();
            hasSideButton = !hasTopButton && deviceHasSideButton();
        }
        if (hasTopButton)
            identifier = @"com.apple.AccessibilityUIServer.top.button";
        else if (hasSideButton)
            identifier = @"com.apple.AccessibilityUIServer.side.button";
        else
            identifier = @"com.apple.AccessibilityUIServer.home.button";
    });
    return identifier;
}

NSString *P18SettingsAccessibilityIconIdentifier(PSSpecifier *specifier) {
    if (![specifier respondsToSelector:@selector(target)] ||
        ![specifier.target isKindOfClass:NSClassFromString(@"AccessibilitySettingsController")])
        return nil;
    NSString *row = specifier.identifier;
    if (!row.length)
        return nil;
    if ([row isEqualToString:@"HOME_CLICK_TITLE"])
        return P18AccessibilityButtonIcon();

    // These are the types set by AccessibilitySettingsController on 22H374.
    // Most are registered by AccessibilityUIServer and have their own artwork.
    static NSDictionary<NSString *, NSString *> *types;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        types = @{
            @"VOICEOVER_TITLE": @"com.apple.AccessibilityUIServer.voiceover",
            @"ZOOM_TITLE": @"com.apple.AccessibilityUIServer.zoom",
            @"HOVERTEXT_TITLE": @"com.apple.AccessibilityUIServer.hovertext",
            @"DISPLAY_AND_TEXT": @"com.apple.AccessibilityUIServer.text.size",
            @"MOTION_TITLE": @"com.apple.AccessibilityUIServer.motion",
            @"SPEECH_TITLE": @"com.apple.AccessibilityUIServer.spoken.content",
            @"DESCRIPTIVE_VIDEO": @"com.apple.AccessibilityUIServer.audio.descriptions",
            @"TOUCH_REACHABILITY_TITLE": @"com.apple.AccessibilityUIServer.touch",
            @"FACE_ID": @"com.apple.AccessibilityUIServer.faceid",
            @"ScannerSwitchTitle": @"com.apple.AccessibilityUIServer.switch.control",
            @"CommandAndControlTitle": @"com.apple.AccessibilityUIServer.voice.control",
            @"APPLE_WATCH_REMOTE_SCREEN":
                @"com.apple.AccessibilityUIServer.applewatch.remote.mirroring",
            @"CONTROL_NEARBY_DEVICES": @"com.apple.AccessibilityUIServer.control.nearby.devices",
            @"KEYBOARDS": @"com.apple.graphic-icon.keyboard",
            @"APPLE_TV_REMOTE": @"com.apple.AccessibilityUIServer.appletvremote",
            @"POINTER_CONTROL": @"com.apple.AccessibilityUIServer.pointer.control",
            @"HEARING_AID_TITLE": @"com.apple.AccessibilityUIServer.hearing.devices",
            @"SOUND_RECOGNITION_TITLE": @"com.apple.AccessibilityUIServer.sound.recognition",
            @"RTT": @"com.apple.AccessibilityUIServer.rtt.tty",
            @"AUDIO_VISUAL_TITLE": @"com.apple.AccessibilityUIServer.audio.visual",
            @"SUBTITLES_CAPTIONING": @"com.apple.AccessibilityUIServer.subtitles.captioning",
            @"LIVE_TRANSCRIPTION": @"com.apple.AccessibilityUIServer.live.captions",
            @"GUIDED_ACCESS_TITLE": @"com.apple.AccessibilityUIServer.guided.access",
            @"CLARITY_UI_TITLE": @"com.apple.AccessibilityUIServer.assistive.access",
            @"SIRI_SETTINGS_TITLE": @"com.apple.siri",
            @"TRIPLE_CLICK_TITLE": @"com.apple.graphic-icon.accessibility",
            @"APP_AX_SETTINGS_TITLE": @"com.apple.AccessibilityUIServer.per.app.settings",
        };
    });
    return types[row];
}
