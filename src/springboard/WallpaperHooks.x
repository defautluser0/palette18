#import "P18Hooks.h"
#import "P18WallpaperDimming.h"
#import "../customization/P18CustomizationController.h"
#import "../private/PaperBoardUI.h"
#import "../private/SpringBoard.h"

#import <objc/runtime.h>

static void P18UpdateHomePoster(PBUIPosterHomeViewController *poster) {
    P18RegisterHomePoster(poster);
    P18CustomizationController *controller = [P18CustomizationController controllerForWindowScene:poster.viewIfLoaded.window.windowScene];
    if (controller)
        P18ApplyHomePosterDimming(poster, controller.isWallpaperDimmed, NO);
}

%group WallpaperState

%hook SBWallpaperController

- (void)_updateForLockScreenPosterConfiguration:(id)lockConfiguration homeScreenPosterConfiguration:(id)homeConfiguration {
    %orig;
    [P18CustomizationController wallpaperDidChange];
}

- (void)setActiveVariant:(long long)variant {
    %orig;
    [P18CustomizationController wallpaperDidChange];
}

- (void)setActiveVariant:(long long)variant withOutAnimationFactory:(id)outFactory inAnimationFactory:(id)inFactory completion:(id)completion {
    %orig;
    [P18CustomizationController wallpaperDidChange];
}

%end

%end

%group LegacyWallpaperState

%hook SBWallpaperController

- (void)setVariant:(long long)variant withOutAnimationFactory:(id)outFactory inAnimationFactory:(id)inFactory completion:(id)completion {
    %orig;
    [P18CustomizationController wallpaperDidChange];
}

- (void)wallpaperPresenter:(id)presenter didChangeWallpaperForLocations:(long long)locations
         withConfiguration:(id)configuration {
    %orig;
    [P18CustomizationController wallpaperDidChange];
}

%end

%end

%group HomePoster

%hook PBUIPosterHomeViewController

- (void)viewDidLoad {
    %orig;
    P18UpdateHomePoster(self);
}

- (void)viewDidLayoutSubviews {
    %orig;
    P18UpdateHomePoster(self);
}

- (BOOL)updatePresentation {
    BOOL updated = %orig;
    P18UpdateHomePoster(self);
    return updated;
}

%end

%end

void P18InstallWallpaperHooks(void) {
    Class wallpaper = NSClassFromString(@"SBWallpaperController");
    if (class_getInstanceMethod(wallpaper, @selector(_updateForLockScreenPosterConfiguration:homeScreenPosterConfiguration:))) {
        %init(WallpaperState, SBWallpaperController = wallpaper);
    } else if (class_getInstanceMethod(wallpaper, @selector(variant)) &&
               class_getInstanceMethod(wallpaper, @selector(setVariant:withOutAnimationFactory:inAnimationFactory:completion:)) &&
               class_getInstanceMethod(wallpaper, @selector(wallpaperPresenter:didChangeWallpaperForLocations:withConfiguration:))) {
        %init(LegacyWallpaperState, SBWallpaperController = wallpaper);
    }
    Class poster = NSClassFromString(@"PBUIPosterHomeViewController");
    if (class_getInstanceMethod(poster, @selector(unlockProgress)) && class_getInstanceMethod(poster, @selector(updatePresentation))) {
        %init(HomePoster, PBUIPosterHomeViewController = poster);
    }
}
