#import "P18IconAppearanceInternal.h"
#import "../../private/IconRendering.h"

static BOOL P18FolderChildHasPreparedAppearance(SBIcon *icon) {
    return P18CanRenderIcon(icon) ||
           [icon.applicationBundleID isEqualToString:@"com.apple.mobilecal"];
}

static BOOL P18CanRebuildFolderPreview(SBFolderIconImageCache *folderCache) {
    SEL update = @selector(
        updateCachedImagesForFolderIcon:afterChangeToContainedForIcon:imageUpdated:treatmentsOnly:);
    return [folderCache respondsToSelector:update] &&
           [folderCache respondsToSelector:@selector(rebuildImagesForFolderIcon:)];
}

BOOL P18UpdateFolderPreviewsForIcon(SBFolderIconImageCache *folderCache, SBHIconImageCache *cache,
                                    SBIcon *icon) {
    if (!NSThread.isMainThread || !cache || !icon || folderCache.iconImageCache != cache ||
        !P18CanRebuildFolderPreview(folderCache))
        return NO;

    BOOL updated = NO;
    for (SBFolderIcon *folder in P18RegisteredFoldersForPreviewCache(cache, folderCache)) {
        SBFolder *model = folder.folder;
        if (![model respondsToSelector:@selector(containsIcon:)] || ![model containsIcon:icon])
            continue;
        if (!updated) {
            // Native clears the changed child. Rebuilding then picks up its ready artwork.
            [folderCache updateCachedImagesForFolderIcon:nil
                           afterChangeToContainedForIcon:icon
                                            imageUpdated:YES
                                          treatmentsOnly:NO];
        }
        [folderCache rebuildImagesForFolderIcon:folder];
        updated = YES;
    }
    return updated;
}

BOOL P18RefreshPreparedFolderPreview(SBFolderIconImageCache *folderCache, SBFolderIcon *folder,
                                     P18AppearanceState *state) {
    NSHashTable<SBFolderIcon *> *refreshed =
        [state.refreshedFolderPreviews objectForKey:folderCache];
    if ([refreshed containsObject:folder])
        return YES;
    SBHIconImageCache *cache = folderCache.iconImageCache;
    NSDictionary<NSString *, P18PreparedIconImage *> *prepared = state.preparedIcons;
    if (!prepared.count || !P18CanRebuildFolderPreview(folderCache))
        return NO;

    NSMutableArray<SBIcon *> *children = [NSMutableArray array];
    for (SBIcon *child in [folder.folder listAtIndex:0].icons) {
        if (!P18FolderChildHasPreparedAppearance(child))
            continue;
        if (!P18PreparedFolderIconIsCurrent(cache, child, prepared))
            return NO;
        [children addObject:child];
    }
    if (!children.count)
        return NO;

    if (!refreshed) {
        if (!state.refreshedFolderPreviews)
            state.refreshedFolderPreviews = [NSMapTable weakToStrongObjectsMapTable];
        refreshed = [NSHashTable weakObjectsHashTable];
        [state.refreshedFolderPreviews setObject:refreshed forKey:folderCache];
    }
    [refreshed addObject:folder];
    // Clear cached miniatures before rebuilding the composite folder preview.
    for (SBIcon *child in children) {
        [folderCache updateCachedImagesForFolderIcon:nil
                       afterChangeToContainedForIcon:child
                                        imageUpdated:YES
                                      treatmentsOnly:NO];
    }
    [folderCache rebuildImagesForFolderIcon:folder];
    return YES;
}

void P18RefreshPreparedFolderPreviews(NSEnumerator<SBHIconImageCache *> *caches,
                                      P18AppearanceState *state) {
    for (SBHIconImageCache *cache in caches) {
        for (SBFolderIconImageCache *folderCache in P18RegisteredFolderCaches(cache)) {
            if (folderCache.iconImageCache != cache)
                continue;
            for (SBFolderIcon *folder in P18RegisteredFoldersForPreviewCache(cache, folderCache))
                P18RefreshPreparedFolderPreview(folderCache, folder, state);
        }
    }
}
