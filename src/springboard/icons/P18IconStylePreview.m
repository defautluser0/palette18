#import "P18IconAppearanceInternal.h"
#import "P18LiveIconAppearance.h"
#import "../../private/IconRendering.h"

static void
P18AddAppearanceTarget(P18AppearanceContext *context,
                       NSMapTable<SBHIconImageCache *, NSMutableSet<SBIcon *> *> *targets,
                       SBIcon *icon, SBHIconImageCache *cache, SBFolderIconImageCache *folderCache,
                       BOOL includeFolderContents) {
    if (!icon)
        return;
    BOOL folder = [icon isKindOfClass:NSClassFromString(@"SBFolderIcon")];
    NSArray<SBIcon *> *icons;
    if (folder) {
        SBFolder *model = [(SBFolderIcon *)icon folder];
        P18RegisterFolderPreview(folderCache, (SBFolderIcon *)icon, context);
        if (includeFolderContents &&
            [model respondsToSelector:@selector(enumerateVisibleListsUsingBlock:)]) {
            [model enumerateVisibleListsUsingBlock:^(SBIconListModel *list) {
                for (SBIcon *child in list.icons) {
                    P18AddAppearanceTarget(context, targets, child, cache, folderCache, NO);
                }
            }];
        }
        cache = folderCache.iconImageCache;
        icons = [model listAtIndex:0].icons;
    } else {
        icons = @[icon];
    }
    if (!cache || !icons.count)
        return;
    P18RegisterCache(cache, context);
    NSMutableSet<SBIcon *> *needed = [targets objectForKey:cache];
    if (!needed) {
        needed = [NSMutableSet set];
        [targets setObject:needed forKey:cache];
    }
    for (SBIcon *candidate in icons) {
        if (P18CanRenderIcon(candidate) ||
            [candidate.applicationBundleID isEqualToString:@"com.apple.mobilecal"])
            [needed addObject:candidate];
    }
}

static void
P18CollectAppearanceIcons(P18AppearanceContext *context, P18AppearanceState *state, BOOL allPages,
                          NSMapTable<SBHIconImageCache *, NSMutableSet<SBIcon *> *> *targets,
                          NSMutableArray<P18IconImagePreparation> *work) {
    for (SBIconView *view in P18VisibleIconViews(context)) {
        if (P18ContextForView(view) != context || (!allPages && !P18IconViewIntersectsWindow(view)))
            continue;
        P18RegisterIconViewCaches(view, context);
        SBIcon *icon = view.icon;
        if (state.style == P18IconImageStyleTinted &&
            [icon.applicationBundleID isEqualToString:@"com.apple.mobiletimer"]) {
            P18IconImagePreparation prepare =
                P18LiveClockTintPreparation((SBIconImageView *)[view _iconImageView], state.tint);
            if (prepare)
                [work addObject:prepare];
        }
        P18AddAppearanceTarget(context, targets, icon, view.iconImageCache,
                               view.folderIconImageCache, NO);
    }
    SBHIconImageCache *switcherCache = P18AppSwitcherIconCache(context);
    for (SBIcon *icon in P18AppSwitcherHeaderIcons(switcherCache))
        P18AddAppearanceTarget(context, targets, icon, switcherCache, nil, NO);

    if (!allPages)
        return;

    P18EnumerateHomeScreenLists(context, ^(SBIconListModel *list) {
        for (SBIcon *icon in list.icons) {
            P18AddAppearanceTarget(context, targets, icon, context.root.iconImageCache,
                                   context.root.folderIconImageCache, YES);
            P18AddAppearanceTarget(context, targets, icon, context.manager.iconImageCache,
                                   context.manager.folderIconImageCache, YES);
        }
    });

    SBFolderController *opened =
        [context.manager respondsToSelector:@selector(openedFolderController)]
            ? context.manager.openedFolderController
            : nil;
    SBFolderView *folderViews[] = {context.root.folderViewIfLoaded, opened.folderViewIfLoaded};
    for (NSUInteger index = 0; index < sizeof(folderViews) / sizeof(folderViews[0]); index++) {
        [folderViews[index] enumerateIconListViewsUsingBlock:^(SBIconListView *list) {
            if (![list respondsToSelector:@selector(model)] ||
                ![list respondsToSelector:@selector(iconImageCache)] ||
                ![list respondsToSelector:@selector(folderIconImageCache)])
                return;
            SBHIconImageCache *cache = list.iconImageCache;
            SBFolderIconImageCache *folderCache = list.folderIconImageCache;
            for (SBIcon *icon in list.model.icons)
                P18AddAppearanceTarget(context, targets, icon, cache, folderCache, YES);
        }];
    }
}

static void P18StartAppearancePreview(P18AppearanceContext *context) {
    P18AppearanceState *state = context.queuedAppearance;
    if (!state || context.preparingAppearance)
        return;
    BOOL allPages = context.queuedAllPages;
    context.queuedAppearance = nil;
    context.preparingAppearance = state;
    context.preparingAllPages = allPages;
    NSMutableArray<P18IconImagePreparation> *work = [NSMutableArray array];
    NSMutableDictionary<NSString *, P18PreparedIconImage *> *prepared =
        [NSMutableDictionary dictionary];
    NSMapTable<SBHIconImageCache *, NSMutableSet<SBIcon *> *> *targets =
        [NSMapTable strongToStrongObjectsMapTable];
    P18CollectAppearanceIcons(context, state, allPages, targets, work);
    dispatch_group_t sources = dispatch_group_create();
    P18PrepareAppearanceSources(context, state, targets, work, prepared, sources);
    dispatch_group_notify(sources, dispatch_get_main_queue(), ^{
        if (context.preparingAppearance != state)
            return;
        context.appearanceOperation = [[P18IconRenderingCache sharedCache]
            prepareImages:work
               completion:^(NSArray<UIImage *> *images) {
                   if (context.preparingAppearance != state)
                       return;
                   context.preparingAppearance = nil;
                   context.appearanceOperation = nil;
                   BOOL sourcesAreCurrent = P18PreparedIconsAreCurrent(prepared);
                   if (images && sourcesAreCurrent) {
                       state.preparedIcons = prepared;
                       P18CommitAppearance(context, state);
                       P18RefreshPreparedFolderPreviews(targets.keyEnumerator, state);
                       if (state.animated) {
                           P18UpdateVisibleAppearance(context, YES, !allPages);
                       } else {
                           [UIView performWithoutAnimation:^{
                               P18UpdateVisibleAppearance(context, NO, !allPages);
                           }];
                       }
                       if (allPages)
                           P18PublishVisibleIconAppearance(context);
                   } else if (!sourcesAreCurrent && !context.queuedAppearance) {
                       context.queuedAppearance = state;
                       context.queuedAllPages = allPages;
                   }
                   P18StartAppearancePreview(context);
               }];
    });
}

void P18QueueAppearancePreview(P18AppearanceContext *context, P18AppearanceState *state,
                               BOOL allPages) {
    if (context.preparingAppearance &&
        (context.preparingAppearance.style != state.style || context.preparingAllPages))
        P18CancelAppearancePreview(context);
    context.queuedAppearance = state;
    context.queuedAllPages = allPages;
    P18StartAppearancePreview(context);
}

void P18CancelAppearancePreview(P18AppearanceContext *context) {
    [context.appearanceOperation cancel];
    context.appearanceOperation = nil;
    context.preparingAppearance = nil;
    context.queuedAppearance = nil;
}
