#import "P18Hooks.h"
#import "../customization/P18CustomizationController.h"
#import "../private/SpringBoardHome.h"
#import "../ui/P18Localization.h"

#import <objc/runtime.h>
#import <string.h>

static BOOL P18SupportsEditPages;
static const NSInteger P18HomeScreenTextButtonType = 1;

static UIImage *P18EditMenuImage(SBRootFolderView *view, NSString *action) {
    NSString *device = @"Phone";
    if (view.traitCollection.userInterfaceIdiom == UIUserInterfaceIdiomPad) {
        UIInterfaceOrientation orientation = view.window.windowScene.interfaceOrientation;
        device = UIInterfaceOrientationIsLandscape(orientation) ? @"PadLandscape" : @"Pad";
    }
    BOOL rtl = view.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    NSString *name = [NSString stringWithFormat:@"EditMenu/%@%@%@", action, device,
                                                rtl ? @"RTL" : @""];
    // These are the system glyphs selected by the iOS 18.7 SpringBoardHome edit menu.
    UIImage *image = [UIImage imageNamed:name inBundle:P18ResourceBundle()
           compatibleWithTraitCollection:view.traitCollection];
    return [image imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
}

static void P18ConfigureEditMenu(SBRootFolderView *view) {
    SBTitledHomeScreenButton *button = view.widgetButton;
    NSString *identifier = @"moe.sayaome.palette18.edit";
    if (!view.showsAddWidgetButton || !button || [button.menu.identifier isEqualToString:identifier]) {
        return;
    }
    SBRootFolderController *root = view.delegate;
    if (![root isKindOfClass:NSClassFromString(@"SBRootFolderController")]) {
        return;
    }
    P18CustomizationController *controller = [P18CustomizationController controllerForRootFolderController:root];
    if (!controller) {
        return;
    }
    [controller attachToRootFolderController:root];

    __weak SBRootFolderView *weakView = view;
    UIImage *widgetImage = [UIImage systemImageNamed:@"widget.small.badge.plus"] ?:
                           [UIImage systemImageNamed:@"plus"];
    UIImage *customizeImage = P18EditMenuImage(view, @"Customize") ?:
                              [UIImage systemImageNamed:@"paintbrush"];
    UIAction *addWidget = [UIAction actionWithTitle:P18LocalizedString(@"Add Widget")
                                            image:widgetImage identifier:@"addwidget"
                                          handler:^(__unused UIAction *action) {
        SBRootFolderView *current = weakView;
        [current widgetButtonTriggered:current.widgetButton];
    }];
    UIAction *customize = [UIAction actionWithTitle:P18LocalizedString(@"Customize")
                                            image:customizeImage identifier:@"customize"
                                          handler:^(__unused UIAction *action) {
        SBRootFolderController *currentRoot = weakView.delegate;
        if ([currentRoot isKindOfClass:NSClassFromString(@"SBRootFolderController")]) {
            P18CustomizationController *currentController =
                [P18CustomizationController controllerForRootFolderController:currentRoot];
            [currentController attachToRootFolderController:currentRoot];
            [currentController presentCustomization];
        }
    }];
    NSMutableArray<UIMenuElement *> *items = [NSMutableArray arrayWithObjects:addWidget, customize, nil];
    if (P18SupportsEditPages) {
        [items addObject:[UIAction actionWithTitle:P18LocalizedString(@"Edit Pages")
                                           image:P18EditMenuImage(view, @"EditPages")
                                      identifier:@"pageManagement"
                                         handler:^(__unused UIAction *action) {
            [weakView enterPageManagementUIWithCompletionHandler:nil];
        }]];
    }
    if (button.menu) {
        [items addObjectsFromArray:button.menu.children];
    }
    // Keep the Done button's native style when present. Configurations without
    // one use the native text button style for the Edit title.
    SBTitledHomeScreenButton *doneButton = view.doneButton;
    button.type = doneButton ? doneButton.type : P18HomeScreenTextButtonType;
    [button setContent:P18LocalizedString(@"Edit")];
    button.accessibilityIdentifier = @"avocado-widget-add-button";
    [button removeTarget:view
                  action:@selector(widgetButtonTriggered:)
        forControlEvents:UIControlEventTouchUpInside | UIControlEventPrimaryActionTriggered];
    button.menu = [UIMenu menuWithTitle:@"" image:nil identifier:identifier options:0 children:items];
    button.showsMenuAsPrimaryAction = YES;
    [view setNeedsLayout];
}

%group EditMenu

%hook SBHIconManager

- (void)setRootFolderController:(SBRootFolderController *)controller {
    %orig;
    [[P18CustomizationController controllerForIconManager:self] attachToRootFolderController:controller];
}

%end

%hook SBRootFolderView

- (void)setShowsAddWidgetButton:(BOOL)shows animated:(BOOL)animated {
    %orig;
    P18ConfigureEditMenu(self);
}

- (void)_updateEditingStateAnimated:(BOOL)animated {
    %orig;
    P18ConfigureEditMenu(self);
}

%end

%end

void P18InstallEditMenuHooks(void) {
    Class manager = NSClassFromString(@"SBHIconManager");
    Class view = NSClassFromString(@"SBRootFolderView");
    if (!manager || !view || !class_getInstanceMethod(manager, @selector(setRootFolderController:)) ||
        !class_getInstanceMethod(view, @selector(setShowsAddWidgetButton:animated:)) ||
        !class_getInstanceMethod(view, @selector(_updateEditingStateAnimated:))) {
        NSLog(@"Palette18: Edit menu hooks unavailable");
        return;
    }
    Method pages = class_getInstanceMethod(view, @selector(enterPageManagementUIWithCompletionHandler:));
    P18SupportsEditPages = pages && strcmp(method_getTypeEncoding(pages), "v24@0:8@?16") == 0;
    %init(EditMenu, SBHIconManager = manager, SBRootFolderView = view);
}
