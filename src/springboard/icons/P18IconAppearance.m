#import "P18IconAppearanceInternal.h"
#import "P18LiveIconAppearance.h"
#import "../layout/P18IconSize.h"
#import "../widgets/P18WidgetAppearance.h"
#import "../../customization/P18CustomizationController.h"
#import "../../customization/P18HomeScreenConfiguration.h"
#import "../../customization/P18PublishedAppearance.h"
#import "../../private/IconRendering.h"

#import <objc/runtime.h>

@implementation P18AppearanceState
@end

@implementation P18AppearanceContext
@end

static char P18AppearanceContextKey;
static char P18ViewAppearanceKey;
static char P18FolderAppearanceKey;

P18AppearanceContext *P18ContextForManager(SBHIconManager *manager) {
    return objc_getAssociatedObject(manager, &P18AppearanceContextKey);
}

@interface P18ViewAppearance : NSObject
@property (nonatomic) UIUserInterfaceStyle originalStyle;
@property (nonatomic) UIUserInterfaceStyle appliedStyle;
@property (nonatomic, weak) P18AppearanceState *folderState;
@property (nonatomic, weak) SBFolderIconImageCache *folderCache;
@property (nonatomic, weak) SBFolderIcon *folderIcon;
@end
@implementation P18ViewAppearance
@end

static NSHashTable<P18AppearanceContext *> *P18Contexts(void) {
    static NSHashTable *contexts;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        contexts = [NSHashTable weakObjectsHashTable];
    });
    return contexts;
}

BOOL P18IsUpdatingFolderPreviewSize(SBIconView *view) {
    SBHIconManager *manager = P18ContextForView(view).manager;
    return manager && P18IsUpdatingIconSize(manager);
}

void P18RefreshIconAppearanceCaches(SBHIconManager *manager) {
    P18AppearanceContext *context = P18ContextForManager(manager);
    if (!context)
        return;
    P18RegisterCache(manager.iconImageCache, context);
    P18RegisterCache(manager.folderIconImageCache.iconImageCache, context);
    P18RegisterCache(context.root.iconImageCache, context);
    P18RegisterCache(context.root.folderIconImageCache.iconImageCache, context);
    P18RegisterCache(P18AppSwitcherIconCache(context), context);
    for (SBHLibraryViewController *library in context.libraries.allObjects) {
        P18RegisterCache(library.iconImageCache, context);
        P18RegisterCache(library.folderIconImageCache.iconImageCache, context);
        P18RegisterCache(library.iconTableViewController.iconImageCache, context);
    }
}

void P18RegisterLibraryIconAppearance(SBHLibraryViewController *library) {
    UIWindowScene *scene = library.viewIfLoaded.window.windowScene;
    NSArray *contexts = P18Contexts().allObjects;
    for (P18AppearanceContext *context in contexts) {
        if (scene && context.root.viewIfLoaded.window.windowScene != scene)
            continue;
        // Before window attachment, match the manager's original cache identity.
        if (!scene && contexts.count != 1 &&
            library.iconImageCache != context.manager.iconImageCache)
            continue;
        BOOL changed =
            ![context.libraries containsObject:library] ||
            P18ContextForCache(library.iconImageCache) != context ||
            P18ContextForCache(library.iconTableViewController.iconImageCache) != context;
        [context.libraries addObject:library];
        P18RefreshIconAppearanceCaches(context.manager);
        if (changed && context.state)
            P18UpdateVisibleAppearance(context, NO, NO);
        return;
    }
}

static void P18CollectIconViews(UIView *view, NSHashTable<SBIconView *> *views) {
    if ([view isKindOfClass:NSClassFromString(@"SBIconView")])
        [views addObject:(SBIconView *)view];
    for (UIView *child in view.subviews)
        P18CollectIconViews(child, views);
}

NSArray<SBIconView *> *P18VisibleIconViews(P18AppearanceContext *context) {
    NSHashTable *views = [NSHashTable weakObjectsHashTable];
    P18CollectIconViews(context.root.viewIfLoaded, views);
    P18CollectIconViews(context.manager.floatingDockViewController.viewIfLoaded, views);
    if ([context.manager respondsToSelector:@selector(openedFolderController)])
        P18CollectIconViews(context.manager.openedFolderController.viewIfLoaded, views);
    [context.root.folderViewIfLoaded enumerateIconListViewsUsingBlock:^(SBIconListView *list) {
        [list enumerateDisplayedIconViewsUsingBlock:^(SBIconView *view) {
            [views addObject:view];
        }];
    }];
    for (SBHLibraryViewController *library in context.libraries.allObjects) {
        P18CollectIconViews(library.viewIfLoaded, views);
        [library.iconTableViewController enumerateDisplayedIconViewsUsingBlock:^(SBIconView *view) {
            [views addObject:view];
        }];
    }
    return views.allObjects;
}

P18AppearanceContext *P18ContextForView(SBIconView *view) {
    P18AppearanceContext *registered = P18ContextForCache(view.iconImageCache);
    if (registered || !NSThread.isMainThread)
        return registered;
    for (P18AppearanceContext *context in P18Contexts().allObjects) {
        if ([view isDescendantOfView:context.root.viewIfLoaded] ||
            [view isDescendantOfView:context.manager.floatingDockViewController.viewIfLoaded])
            return context;
        if ([context.manager respondsToSelector:@selector(openedFolderController)] &&
            [view isDescendantOfView:context.manager.openedFolderController.viewIfLoaded])
            return context;
        for (SBHLibraryViewController *library in context.libraries.allObjects) {
            if ([view isDescendantOfView:library.viewIfLoaded])
                return context;
        }
    }
    return nil;
}

void P18RegisterIconViewCaches(SBIconView *view, P18AppearanceContext *context) {
    if (!view || !context)
        return;
    P18RegisterCache(view.iconImageCache, context);
    P18RegisterCache(view.folderIconImageCache.iconImageCache, context);
    SBIcon *icon = view.icon;
    if ([icon isKindOfClass:NSClassFromString(@"SBFolderIcon")])
        P18RegisterFolderPreview(view.folderIconImageCache, (SBFolderIcon *)icon, context);
}

BOOL P18GetIconAppearanceForImageView(SBIconImageView *view, P18IconImageStyle *styleOut,
                                      UIColor *__autoreleasing *tintOut) {
    if (![view respondsToSelector:@selector(iconImageCache)])
        return NO;
    P18AppearanceState *state = P18ContextForCache(view.iconImageCache).state;
    if (!state && NSThread.isMainThread) {
        for (UIView *ancestor = view.superview; ancestor; ancestor = ancestor.superview) {
            if ([ancestor isKindOfClass:NSClassFromString(@"SBIconView")]) {
                state = P18ContextForView((SBIconView *)ancestor).state;
                break;
            }
        }
    }
    if (!state)
        return NO;
    if (styleOut)
        *styleOut = state.style;
    if (tintOut)
        *tintOut = state.style == P18IconImageStyleTinted ? state.tint : nil;
    return YES;
}

static void P18UpdateIconViewAppearanceAnimated(SBIconView *view, BOOL animated) {
    if (!NSThread.isMainThread)
        return;
    P18AppearanceContext *context = P18ContextForView(view);
    P18AppearanceState *state = context.state;
    if (!state) {
        P18ResetIconViewAppearance(view);
        return;
    }
    P18RegisterIconViewCaches(view, context);
    P18ViewAppearance *owned = objc_getAssociatedObject(view, &P18ViewAppearanceKey);
    if (!owned) {
        owned = [P18ViewAppearance new];
        owned.originalStyle = view.overrideUserInterfaceStyle;
        objc_setAssociatedObject(view, &P18ViewAppearanceKey, owned,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    UIUserInterfaceStyle appearance = state.style == P18IconImageStyleLight
                                          ? UIUserInterfaceStyleLight
                                          : UIUserInterfaceStyleDark;
    if (view.overrideUserInterfaceStyle != appearance)
        view.overrideUserInterfaceStyle = appearance;
    owned.appliedStyle = appearance;
    P18ApplyWidgetAppearance(view, state.configuration, state.traits, animated);
    UIView *image = [view _iconImageView];
    if ([image isKindOfClass:NSClassFromString(@"SBIconImageView")]) {
        P18RefreshLiveIconAppearance((SBIconImageView *)image, animated);
    }
    SBFolderIconImageCache *folderCache = view.folderIconImageCache;
    SBFolderIconImageView *preview = (SBFolderIconImageView *)image;
    if (!view.window || !folderCache || ![preview respondsToSelector:@selector(_folderIcon)])
        return;
    SBFolderIcon *folder = [preview _folderIcon];
    if (!folder || (owned.folderState == state && owned.folderCache == folderCache &&
                    owned.folderIcon == folder))
        return;
    owned.folderState = state;
    owned.folderCache = folderCache;
    owned.folderIcon = folder;
    if (P18RefreshPreparedFolderPreview(folderCache, folder, state))
        return;
    // A view can enter the window after the style changed or while the native
    // setter is assigning its caches. Refresh once its binding has settled.
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!view.window || preview != [view _iconImageView] || folder != [preview _folderIcon] ||
            view.folderIconImageCache != folderCache || state != context.state ||
            objc_getAssociatedObject(view, &P18ViewAppearanceKey) != owned)
            return;
        SBHIconImageCache *sourceCaches[] = {view.iconImageCache, context.manager.iconImageCache};
        P18PrepareFolderIconChildren(folder, folderCache, context, sourceCaches,
                                     sizeof(sourceCaches) / sizeof(sourceCaches[0]), YES);
    });
}

void P18UpdateOpenFolderAppearance(SBFolderController *folder) {
    if (!NSThread.isMainThread ||
        ![folder isKindOfClass:NSClassFromString(@"SBFloatyFolderController")])
        return;
    UIView *view = folder.viewIfLoaded;
    if (!view)
        return;
    P18AppearanceContext *context = P18ContextForCache(folder.iconImageCache);
    SBFolderController *ancestor = folder;
    for (NSUInteger depth = 0; !context && ancestor && depth < 8; depth++) {
        id delegate = ancestor.folderDelegate;
        for (P18AppearanceContext *candidate in P18Contexts().allObjects) {
            if (delegate == candidate.manager || ancestor == candidate.root ||
                delegate == candidate.root) {
                context = candidate;
                break;
            }
        }
        ancestor = ancestor.outerFolderController;
    }
    P18RegisterCache(folder.iconImageCache, context);
    P18RegisterCache(folder.folderIconImageCache.iconImageCache, context);
    P18ViewAppearance *owned = objc_getAssociatedObject(view, &P18FolderAppearanceKey);
    if (!context.state) {
        if (owned && view.overrideUserInterfaceStyle == owned.appliedStyle)
            view.overrideUserInterfaceStyle = owned.originalStyle;
        objc_setAssociatedObject(view, &P18FolderAppearanceKey, nil,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return;
    }
    if (!owned) {
        owned = [P18ViewAppearance new];
        owned.originalStyle = view.overrideUserInterfaceStyle;
        objc_setAssociatedObject(view, &P18FolderAppearanceKey, owned,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    UIUserInterfaceStyle style = context.state.style == P18IconImageStyleLight
                                     ? UIUserInterfaceStyleLight
                                     : UIUserInterfaceStyleDark;
    // The expanded folder has its own material hierarchy. Its traits must
    // match the preview before the native opening transition builds that material.
    if (view.overrideUserInterfaceStyle != style)
        view.overrideUserInterfaceStyle = style;
    owned.appliedStyle = style;
}

void P18UpdateIconViewAppearance(SBIconView *view) {
    P18UpdateIconViewAppearanceAnimated(view, NO);
}

void P18ResetIconViewAppearance(SBIconView *view) {
    P18ViewAppearance *owned = objc_getAssociatedObject(view, &P18ViewAppearanceKey);
    if (!owned)
        return;
    P18ResetWidgetAppearance(view);
    if (view.overrideUserInterfaceStyle == owned.appliedStyle) {
        view.overrideUserInterfaceStyle = owned.originalStyle;
    }
    objc_setAssociatedObject(view, &P18ViewAppearanceKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

BOOL P18IconViewIntersectsWindow(SBIconView *view) {
    UIWindow *window = view.window;
    return window && !view.hidden &&
           CGRectIntersectsRect([view convertRect:view.bounds toView:window], window.bounds);
}

void P18UpdateVisibleAppearance(P18AppearanceContext *context, BOOL animated,
                                BOOL currentPageOnly) {
    if ([context.manager respondsToSelector:@selector(openedFolderController)])
        P18UpdateOpenFolderAppearance(context.manager.openedFolderController);
    for (SBIconView *view in P18VisibleIconViews(context)) {
        if (P18ContextForView(view) != context ||
            (currentPageOnly && !P18IconViewIntersectsWindow(view)))
            continue;
        P18UpdateIconViewAppearanceAnimated(view, animated);
        SBIcon *icon = [view respondsToSelector:@selector(icon)] ? [(id)view icon] : nil;
        if (icon && ![icon isKindOfClass:NSClassFromString(@"SBFolderIcon")])
            P18NotifyIconAppearanceChanged(view.iconImageCache, icon);
    }
    UIUserInterfaceStyle style = context.state.style == P18IconImageStyleLight
                                     ? UIUserInterfaceStyleLight
                                     : UIUserInterfaceStyleDark;
    context.root.rootFolderViewIfLoaded.dockView.overrideUserInterfaceStyle = style;
    context.root.rootFolderViewIfLoaded.pageControl.overrideUserInterfaceStyle = style;
}

void P18PublishVisibleIconAppearance(P18AppearanceContext *context) {
    UIWindowScene *scene = context.root.viewIfLoaded.window.windowScene;
    P18AppearanceState *state = context.state;
    if (state && scene.screen == UIScreen.mainScreen) {
        P18PublishAppearance(state.style, state.tint);
    }
}

void P18CommitAppearance(P18AppearanceContext *context, P18AppearanceState *state) {
    P18AppearanceState *previous = context.state;
    context.state = state;
    // A transition can still hold its previous style. Only the current style
    // needs to retain the prepared grid images for unloaded pages.
    if (previous != state)
        previous.preparedIcons = nil;

    if (!previous || previous.style != state.style || ![previous.traits isEqual:state.traits] ||
        (state.style == P18IconImageStyleTinted && ![previous.tint isEqual:state.tint])) {
        SBHIconImageCache *cache = P18AppSwitcherIconCache(context);
        for (SBIcon *icon in P18AppSwitcherHeaderIcons(cache))
            P18AppSwitcherIconDidChange(cache, icon);
    }
}

void P18EnumerateHomeScreenLists(P18AppearanceContext *context,
                                 void (^block)(SBIconListModel *list)) {
    SBFolder *root = context.manager.rootFolder;
    if ([root isKindOfClass:NSClassFromString(@"SBRootFolder")] &&
        [root respondsToSelector:@selector(enumerateVisibleListsUsingBlock:)]) {
        [root enumerateVisibleListsUsingBlock:block];
    }
}

static void P18ApplyAppearance(SBHIconManager *manager, P18HomeScreenConfiguration *configuration,
                               SBRootFolderController *root, BOOL animated, BOOL isTintInteraction,
                               BOOL tintInteractionFinished, dispatch_block_t updateLayout) {
    if (!manager || !NSThread.isMainThread)
        return;
    if (!root || !configuration) {
        if (updateLayout)
            updateLayout();
        return;
    }
    P18AppearanceContext *context = P18ContextForManager(manager);
    if (!context) {
        context = [P18AppearanceContext new];
        context.manager = manager;
        context.libraries = [NSHashTable weakObjectsHashTable];
        objc_setAssociatedObject(manager, &P18AppearanceContextKey, context,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [P18Contexts() addObject:context];
    }
    context.root = root;
    UITraitCollection *traits = root.traitCollection;
    P18IconImageStyle style = P18IconImageStyleLight;
    switch (configuration.style) {
    case P18HomeScreenStyleAutomatic:
        style = traits.userInterfaceStyle == UIUserInterfaceStyleDark ? P18IconImageStyleDark
                                                                      : P18IconImageStyleLight;
        break;
    case P18HomeScreenStyleDark:
        style = P18IconImageStyleDark;
        break;
    case P18HomeScreenStyleLight:
        break;
    case P18HomeScreenStyleTinted:
        style = P18IconImageStyleTinted;
        break;
    }
    P18AppearanceState *previous = context.state;
    P18AppearanceState *pending = context.queuedAppearance ?: context.preparingAppearance;
    if (!updateLayout && !tintInteractionFinished && pending.configuration == configuration &&
        pending.style == style && [pending.traits isEqual:traits])
        return;

    P18AppearanceState *state = [P18AppearanceState new];
    state.style = style;
    state.tint = configuration.tintColor;
    state.traits = traits;
    state.configuration = configuration;
    state.animated = animated;
    BOOL sameArtwork = previous && previous.style == style && [previous.traits isEqual:traits] &&
                       (style != P18IconImageStyleTinted || [previous.tint isEqual:state.tint]);
    BOOL sameConfiguration = sameArtwork && previous.configuration == configuration;
    BOOL prepare = style != P18IconImageStyleLight &&
                   (!sameArtwork || tintInteractionFinished || updateLayout != nil);
    if (updateLayout || !prepare)
        P18CancelAppearancePreview(context);
    if (!prepare && !sameConfiguration) {
        if (sameArtwork)
            state.preparedIcons = previous.preparedIcons;
        P18CommitAppearance(context, state);
    }
    P18RefreshIconAppearanceCaches(manager);
    if (updateLayout) {
        // Keep the committed appearance through the cache replacement. Any
        // pending change has to prepare against the replacement geometry.
        updateLayout();
        P18RefreshIconAppearanceCaches(manager);
    }
    if (prepare) {
        // Prepare from the native lists as soon as they are available, including
        // before window attachment. Root viewDidLoad retries initial attachment.
        if (!previous && !root.folderViewIfLoaded)
            return;
        P18QueueAppearancePreview(context, state, !isTintInteraction || tintInteractionFinished);
        return;
    }
    if (!sameConfiguration || updateLayout || style != P18IconImageStyleLight)
        P18UpdateVisibleAppearance(context, animated, NO);
    if (updateLayout || !previous || previous.style != style)
        P18PrepareIconAppearances(manager);
    if (!isTintInteraction || tintInteractionFinished)
        P18PublishVisibleIconAppearance(context);
}

void P18ApplyIconAppearance(SBHIconManager *manager, P18HomeScreenConfiguration *configuration,
                            SBRootFolderController *root, BOOL animated) {
    P18ApplyAppearance(manager, configuration, root, animated, NO, NO, nil);
}

void P18ApplyIconTint(SBHIconManager *manager, P18HomeScreenConfiguration *configuration,
                      SBRootFolderController *root, BOOL interactionFinished) {
    P18ApplyAppearance(manager, configuration, root, NO, YES, interactionFinished, nil);
}

void P18ApplyIconAppearanceWithLayoutUpdate(SBHIconManager *manager,
                                            P18HomeScreenConfiguration *configuration,
                                            SBRootFolderController *root, BOOL animated,
                                            dispatch_block_t updateLayout) {
    P18ApplyAppearance(manager, configuration, root, animated, NO, NO, updateLayout);
}

void P18RootIconAppearanceTraitsDidChange(SBRootFolderController *root) {
    P18CustomizationController *controller =
        [P18CustomizationController controllerForRootFolderController:root];
    [controller systemAppearanceDidChangeForRootFolderController:root];
}
