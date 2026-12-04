#import "P18Hooks.h"
#import "../private/SpringBoardHome.h"
#import "../customization/P18CustomizationController.h"

#import <objc/runtime.h>

%group HomeScreenLifecycle

%hook SBRootFolderController

- (void)viewDidLoad {
    %orig;
    P18CustomizationController *controller =
        [P18CustomizationController controllerForRootFolderController:self];
    [controller attachToRootFolderController:self];
}

- (void)viewDidAppear:(BOOL)animated {
    %orig;
    P18CustomizationController *controller =
        [P18CustomizationController controllerForRootFolderController:self];
    [controller attachToRootFolderController:self];
}

%end

%end

void P18InstallLifecycleHooks(void) {
    Class controllerClass = objc_getClass("SBRootFolderController");
    if (!controllerClass || !class_getInstanceMethod(controllerClass, @selector(viewDidLoad))) {
        NSLog(@"Palette18: Home Screen lifecycle hook unavailable");
        return;
    }

    %init(HomeScreenLifecycle, SBRootFolderController = controllerClass);
}
