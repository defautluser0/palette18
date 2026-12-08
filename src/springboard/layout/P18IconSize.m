#import "P18IconSize.h"
#import "../icons/P18ClockIconSizeTransition.h"
#import "../icons/P18IconImageSizeTransition.h"
#import "../widgets/P18WidgetSizeTransition.h"
#import "P18IconAccessoryUpdate.h"
#import "../../customization/P18CustomizationController.h"
#import "../../private/SpringBoardHome.h"
#import "P18IconLabelTransition.h"

#import <objc/runtime.h>

static const unsigned long long P18LargeIconOptions = 0x18;
static const unsigned long long P18HiddenLabelOption = 0x10;
static char P18NativeLayoutOptionsKey;
static char P18UpdatingIconSizeKey;
static char P18IncrementalIconSizeKey;
static char P18PreserveIconViewsKey;

BOOL P18IsUpdatingIconSize(SBHIconManager *manager) {
    return [objc_getAssociatedObject(manager, &P18UpdatingIconSizeKey) boolValue];
}

BOOL P18UpdatesIconSizeInPlace(SBHIconManager *manager) {
    return objc_getAssociatedObject(manager, &P18IncrementalIconSizeKey) != nil;
}

static BOOL P18CanUpdateIconSizeInPlace(SBHDefaultIconListLayoutProvider *oldProvider,
                                        SBHDefaultIconListLayoutProvider *newProvider) {
    SBIconListGridLayoutConfiguration *oldLayout =
        [oldProvider layoutForIconLocation:@"SBIconLocationRoot"].layoutConfiguration;
    SBIconListGridLayoutConfiguration *newLayout =
        [newProvider layoutForIconLocation:@"SBIconLocationRoot"].layoutConfiguration;
    return oldLayout.numberOfPortraitColumns == newLayout.numberOfPortraitColumns &&
           oldLayout.numberOfPortraitRows == newLayout.numberOfPortraitRows &&
           oldLayout.numberOfLandscapeColumns == newLayout.numberOfLandscapeColumns &&
           oldLayout.numberOfLandscapeRows == newLayout.numberOfLandscapeRows;
}

static void P18SetFolderLayoutProvider(id object, SBHDefaultIconListLayoutProvider *provider) {
    // iOS 16 has no provider setter on folder controllers or folder views. Resolve
    // the checked object ivar by name; the runtime performs the strong assignment.
    Ivar ivar = class_getInstanceVariable(object_getClass(object), "_listLayoutProvider");
    if (ivar) {
        object_setIvarWithStrongDefault(object, ivar, provider);
    }
}

static void P18UpdateFolderControllers(UIViewController *host,
                                       SBHDefaultIconListLayoutProvider *previous,
                                       SBHIconManager *manager) {
    if ([host isKindOfClass:NSClassFromString(@"SBFolderController")]) {
        SBFolderController *controller = (SBFolderController *)host;
        if (controller.listLayoutProvider == previous) {
            P18SetFolderLayoutProvider(controller, manager.listLayoutProvider);
            SBFolderView *view = controller.folderViewIfLoaded;
            if (view.listLayoutProvider == previous) {
                P18SetFolderLayoutProvider(view, manager.listLayoutProvider);
            }
            SBHIconImageCache *imageCache = manager.iconImageCache;
            SBFolderIconImageCache *folderCache = manager.folderIconImageCache;
            controller.iconImageCache = imageCache;
            controller.folderIconImageCache = folderCache;
            [view setNeedsLayout];
            if ([view isKindOfClass:NSClassFromString(@"SBRootFolderView")]) {
                // iOS 18 explicitly notifies the Dock when its layout provider changes.
                SBDockView *dock = [(SBRootFolderView *)view dockView];
                if ([dock respondsToSelector:@selector(_updateCornerRadii)]) {
                    [dock _updateCornerRadii];
                }
                [dock setNeedsLayout];
            }
        }
    }
    for (UIViewController *child in host.childViewControllers) {
        P18UpdateFolderControllers(child, previous, manager);
    }
}

void P18UpdateIconSizeControllers(SBHIconManager *manager) {
    SBHDefaultIconListLayoutProvider *previous =
        objc_getAssociatedObject(manager, &P18IncrementalIconSizeKey);
    if (previous) {
        P18UpdateFolderControllers(manager.rootViewController, previous, manager);
        P18UpdateFolderControllers(manager.floatingDockViewController, previous, manager);
    }
}

BOOL P18PreservesIconViews(SBIconListView *list) {
    return [objc_getAssociatedObject(list, &P18PreserveIconViewsKey) boolValue];
}

unsigned long long P18LayoutOptionsForIconSize(SBHIconManager *manager,
                                               unsigned long long nativeOptions) {
    if (!P18IsUpdatingIconSize(manager)) {
        NSNumber *previous = objc_getAssociatedObject(manager, &P18NativeLayoutOptionsKey);
        if ((nativeOptions & P18HiddenLabelOption) && previous) {
            // An echoed Large value carries our synthetic size bit, not a changed iPad preference.
            nativeOptions =
                (nativeOptions & ~P18LargeIconOptions) | (previous.unsignedLongLongValue & 0x8);
        }
        objc_setAssociatedObject(manager, &P18NativeLayoutOptionsKey,
                                 @(nativeOptions & ~P18HiddenLabelOption),
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return [P18CustomizationController usesLargeIcons] ? nativeOptions | P18LargeIconOptions
                                                       : nativeOptions & ~P18HiddenLabelOption;
}

BOOL P18IconViewHidesLabel(SBIconView *view) {
    SBHDefaultIconListLayoutProvider *provider = view.listLayoutProvider;
    if (![provider respondsToSelector:@selector(layoutOptionsForIconLocation:)]) {
        return NO;
    }
    return ([provider layoutOptionsForIconLocation:view.location] & P18HiddenLabelOption) != 0;
}

UIView *P18IconLabelAccessoryView(SBIconView *view) {
    if ([view respondsToSelector:@selector(labelAccessoryView)]) {
        return view.labelAccessoryView;
    }
    // On iOS 15 the accessory is stored directly on SBIconView.
    Ivar ivar = class_getInstanceVariable(object_getClass(view), "_labelAccessoryView");
    const char *type = ivar ? ivar_getTypeEncoding(ivar) : NULL;
    return type && type[0] == '@' ? object_getIvar(view, ivar) : nil;
}

CGSize P18SmallIconSize(SBHIconManager *manager) {
    NSNumber *savedOptions = objc_getAssociatedObject(manager, &P18NativeLayoutOptionsKey);
    unsigned long long options =
        savedOptions ? savedOptions.unsignedLongLongValue
                     : manager.listLayoutProviderLayoutOptions & ~P18LargeIconOptions;
    SBHDefaultIconListLayoutProvider *provider =
        [[NSClassFromString(@"SBHDefaultIconListLayoutProvider") alloc]
            initWithScreenType:manager.listLayoutProvider.screenType
                 layoutOptions:options];
    SBIconListGridLayout *layout = [provider layoutForIconLocation:@"SBIconLocationRoot"];
    return layout.layoutConfiguration.iconImageInfo.size;
}

static BOOL P18IconImageInfoEqual(SBIconImageInfo first, SBIconImageInfo second) {
    return CGSizeEqualToSize(first.size, second.size) && first.scale == second.scale &&
           first.continuousCornerRadius == second.continuousCornerRadius;
}

static void P18UpdateExplicitImageInfo(SBIconView *view,
                                       SBHDefaultIconListLayoutProvider *previous) {
    SBIconListGridLayout *oldLayout = [previous layoutForIconLocation:view.location];
    SBIconListGridLayout *newLayout = [view.listLayoutProvider layoutForIconLocation:view.location];
    SBIconImageInfo current = view.iconImageInfo;
    for (unsigned long long sizeClass = 0; sizeClass <= 5; sizeClass++) {
        SBIconImageInfo oldInfo = [oldLayout iconImageInfoForGridSizeClass:sizeClass];
        if (P18IconImageInfoEqual(current, oldInfo)) {
            SBIconImageInfo newInfo = [newLayout iconImageInfoForGridSizeClass:sizeClass];
            if (!P18IconImageInfoEqual(current, newInfo)) {
                // Widget hosts retain explicit image metrics on iOS 16 instead of
                // resolving them again when their layout provider changes.
                view.iconImageInfo = newInfo;
            }
            break;
        }
    }
}

static void P18UpdateListViews(UIView *host, SBHDefaultIconListLayoutProvider *previous,
                               SBHIconManager *manager, SBHIconImageCache *previousCache,
                               BOOL animated,
                               NSMutableArray<P18ClockIconSizeTransition *> *clockTransitions,
                               NSMutableArray<P18IconImageSizeTransition *> *imageTransitions,
                               NSMutableArray<P18WidgetSizeTransition *> *widgetTransitions) {
    if ([host isKindOfClass:NSClassFromString(@"SBIconListView")]) {
        SBIconListView *list = (SBIconListView *)host;
        if (list.layoutProvider == previous) {
            objc_setAssociatedObject(list, &P18PreserveIconViewsKey, @YES,
                                     OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            @try {
                list.layoutProvider = manager.listLayoutProvider;
            } @finally {
                objc_setAssociatedObject(list, &P18PreserveIconViewsKey, nil,
                                         OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
            [list enumerateDisplayedIconViewsUsingBlock:^(SBIconView *view) {
                UIView *oldLabel = view.labelView;
                UIView *oldAccessory = P18IconLabelAccessoryView(view);
                UIView *labelParent = oldLabel.superview;
                UIView *accessoryParent = oldAccessory.superview;
                BOOL previouslyHidLabels = P18IconViewHidesLabel(view);
                BOOL labelWasVisible = oldLabel && !oldLabel.hidden && !previouslyHidLabels;
                BOOL accessoryWasVisible =
                    oldAccessory && !oldAccessory.hidden && !previouslyHidLabels;
                BOOL hidesLabels =
                    ([manager.listLayoutProvider layoutOptionsForIconLocation:view.location] &
                     P18HiddenLabelOption) != 0;
                if (!hidesLabels && previouslyHidLabels) {
                    P18PrepareIconLabelForReuse(oldLabel, animated && view.window != nil);
                    P18PrepareIconLabelForReuse(oldAccessory, animated && view.window != nil);
                }
                P18ClockIconSizeTransition *clockTransition =
                    [P18ClockIconSizeTransition beginWithImageView:[view _iconImageView]
                                                          animated:animated && view.window != nil];
                P18IconImageSizeTransition *imageTransition =
                    animated && view.window ? [P18IconImageSizeTransition beginWithIconView:view]
                                            : nil;
                P18WidgetSizeTransition *widgetTransition =
                    animated ? [P18WidgetSizeTransition beginWithIconView:view] : nil;
                view.listLayoutProvider = manager.listLayoutProvider;
                if (view.iconImageCache == previousCache) {
                    view.iconImageCache = manager.iconImageCache;
                }
                view.folderIconImageCache = manager.folderIconImageCache;
                P18UpdateExplicitImageInfo(view, previous);
                P18UpdateIconAccessoryAfterImageInfoChange(view, animated && view.window != nil);
                if (![view respondsToSelector:@selector(customIconImageViewController)] ||
                    !view.customIconImageViewController) {
                    // Let native layout set image bounds and position together.
                    // iOS 18 defers custom widget hosts until the list has its
                    // final geometry instead of laying them out per icon here.
                    [view setNeedsLayout];
                    [view layoutIfNeeded];
                }
                if (clockTransition) {
                    [clockTransition updateMetrics];
                    [clockTransitions addObject:clockTransition];
                }
                if (imageTransition) {
                    [imageTransitions addObject:imageTransition];
                }
                if (widgetTransition) {
                    [widgetTransitions addObject:widgetTransition];
                }
                if (animated && view.window) {
                    if (labelWasVisible && (hidesLabels || oldLabel != view.labelView)) {
                        if (oldLabel != view.labelView && labelParent) {
                            [labelParent addSubview:oldLabel];
                        }
                        __weak SBIconView *weakView = view;
                        P18AnimateIconLabel(oldLabel, NO, ^{
                            if (weakView.labelView != oldLabel) {
                                [oldLabel removeFromSuperview];
                            } else if (!weakView.allowsLabelArea) {
                                oldLabel.hidden = YES;
                            }
                        });
                    }
                    if (!hidesLabels && view.labelView && !view.labelView.hidden &&
                        (!labelWasVisible || oldLabel != view.labelView)) {
                        P18AnimateIconLabel(view.labelView, YES, nil);
                    }
                    UIView *accessory = P18IconLabelAccessoryView(view);
                    if (accessoryWasVisible && (hidesLabels || oldAccessory != accessory)) {
                        if (oldAccessory != accessory && accessoryParent) {
                            [accessoryParent addSubview:oldAccessory];
                        }
                        __weak SBIconView *weakView = view;
                        P18AnimateIconLabel(oldAccessory, NO, ^{
                            if (P18IconLabelAccessoryView(weakView) != oldAccessory) {
                                [oldAccessory removeFromSuperview];
                            } else if (!weakView.allowsLabelArea) {
                                oldAccessory.hidden = YES;
                            }
                        });
                    }
                    if (!hidesLabels && accessory && !accessory.hidden &&
                        (!accessoryWasVisible || oldAccessory != accessory)) {
                        P18AnimateIconLabel(accessory, YES, nil);
                    }
                }
            }];
            [list setIconsNeedLayout];
            [list layoutIconsIfNeeded];
        }
        return;
    }
    if ([host isKindOfClass:NSClassFromString(@"SBFolderView")]) {
        [(SBFolderView *)host enumerateIconListViewsUsingBlock:^(SBIconListView *list) {
            P18UpdateListViews(list, previous, manager, previousCache, animated, clockTransitions,
                               imageTransitions, widgetTransitions);
        }];
    }
    for (UIView *view in host.subviews) {
        P18UpdateListViews(view, previous, manager, previousCache, animated, clockTransitions,
                           imageTransitions, widgetTransitions);
    }
}

BOOL P18IconSizeNeedsUpdate(SBHIconManager *manager, BOOL largeIcons) {
    return manager && !P18IsUpdatingIconSize(manager) &&
           ((manager.listLayoutProviderLayoutOptions & P18HiddenLabelOption) != 0) != largeIcons;
}

void P18ApplyIconSize(SBHIconManager *manager, BOOL largeIcons, BOOL animated) {
    if (!P18IconSizeNeedsUpdate(manager, largeIcons)) {
        return;
    }
    SBHDefaultIconListLayoutProvider *previous = manager.listLayoutProvider;
    SBHIconImageCache *previousCache = manager.iconImageCache;
    NSNumber *savedOptions = objc_getAssociatedObject(manager, &P18NativeLayoutOptionsKey);
    unsigned long long baseOptions =
        savedOptions ? savedOptions.unsignedLongLongValue
                     : manager.listLayoutProviderLayoutOptions & ~P18HiddenLabelOption;
    unsigned long long options = largeIcons ? baseOptions | P18LargeIconOptions : baseOptions;
    SBHDefaultIconListLayoutProvider *candidate =
        [[NSClassFromString(@"SBHDefaultIconListLayoutProvider") alloc]
            initWithScreenType:previous.screenType
                 layoutOptions:options];
    BOOL incremental = P18CanUpdateIconSizeInPlace(previous, candidate);
    NSMutableArray<P18ClockIconSizeTransition *> *clockTransitions = [NSMutableArray array];
    NSMutableArray<P18IconImageSizeTransition *> *imageTransitions = [NSMutableArray array];
    NSMutableArray<P18WidgetSizeTransition *> *widgetTransitions = [NSMutableArray array];
    void (^update)(void) = ^{
        objc_setAssociatedObject(manager, &P18UpdatingIconSizeKey, @YES,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(manager, &P18IncrementalIconSizeKey, incremental ? previous : nil,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        @try {
            manager.listLayoutProviderLayoutOptions = options;
            P18UpdateListViews(manager.rootViewController.viewIfLoaded, previous, manager,
                               previousCache, animated, clockTransitions, imageTransitions,
                               widgetTransitions);
            P18UpdateListViews(manager.floatingDockViewController.viewIfLoaded, previous, manager,
                               previousCache, animated, clockTransitions, imageTransitions,
                               widgetTransitions);
            [manager.rootViewController.viewIfLoaded layoutIfNeeded];
            [manager.floatingDockViewController.viewIfLoaded layoutIfNeeded];
            for (P18IconImageSizeTransition *transition in imageTransitions) {
                [transition applyAfterLayout];
            }
            for (P18WidgetSizeTransition *transition in widgetTransitions) {
                [transition applyAfterLayout];
            }
        } @finally {
            objc_setAssociatedObject(manager, &P18IncrementalIconSizeKey, nil,
                                     OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            objc_setAssociatedObject(manager, &P18UpdatingIconSizeKey, nil,
                                     OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
    };
    void (^finish)(BOOL) = ^(BOOL finished) {
        for (P18ClockIconSizeTransition *transition in clockTransitions) {
            [transition finish];
        }
        for (P18WidgetSizeTransition *transition in widgetTransitions) {
            [transition finishGeometry:finished];
        }
    };
    if (animated) {
        // iOS 18 animates each icon view's provider change over 0.3 seconds.
        [UIView animateWithDuration:0.3
                              delay:0.0
                            options:UIViewAnimationOptionBeginFromCurrentState
                         animations:update
                         completion:finish];
    } else {
        [UIView performWithoutAnimation:update];
        finish(YES);
    }
}
