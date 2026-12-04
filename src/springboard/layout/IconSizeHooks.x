#import "../P18Hooks.h"
#import "P18IconSize.h"
#import "../icons/P18IconImageSizeTransition.h"
#import "../icons/P18ClockIconSizeTransition.h"
#import "P18LibraryIconSizeUpdate.h"
#import "P18IconLabelTransition.h"
#import "../../private/SpringBoardHome.h"

#import <objc/runtime.h>

static char P18RequestedLabelAreaKey;
static __unsafe_unretained SBIconView *P18ReadingRequestedLabelArea;
static NSUInteger P18LibrarySizeUpdateDepth;
static NSUInteger P18LibraryImagePrefetchDepth;
static NSMapTable<SBHLibraryViewController *, P18LibraryIconSizeUpdate *> *P18PendingLibrarySetups;

static P18LibraryIconSizeUpdate *P18PrepareLibrarySizeUpdate(SBHLibraryViewController *controller) {
    if (!P18PendingLibrarySetups) {
        return nil;
    }
    P18LibraryIconSizeUpdate *update = [P18PendingLibrarySetups objectForKey:controller];
    if (!update) {
        update = [[P18LibraryIconSizeUpdate alloc] initWithLibraryViewController:controller];
        [P18PendingLibrarySetups setObject:update forKey:controller];
    }
    return update;
}

%group IconSizeLibraryCache

%hook SBHLibraryViewController

- (void)setListLayoutProvider:(SBHDefaultIconListLayoutProvider *)provider {
    P18PrepareLibrarySizeUpdate(self);
    %orig;
}

- (void)setIconImageCache:(SBHIconImageCache *)cache {
    P18PrepareLibrarySizeUpdate(self);
    %orig;
}

- (void)_setupIconTableViewController:(BOOL)animated {
    if (P18PendingLibrarySetups) {
        // Both native setters request a rebuild. Wait until the provider and both
        // caches are current, then construct the search model once.
        P18LibraryIconSizeUpdate *update = P18PrepareLibrarySizeUpdate(self);
        update.animated |= animated;
        update.needsSetup = YES;
        return;
    }
    BOOL sizeUpdate = P18LibrarySizeUpdateDepth != 0;
    P18LibraryImagePrefetchDepth += sizeUpdate;
    @try {
        %orig;
    } @finally {
        P18LibraryImagePrefetchDepth -= sizeUpdate;
    }
}

- (void)_rebuildIconCache {
    BOOL sizeUpdate = P18LibrarySizeUpdateDepth != 0;
    P18LibraryImagePrefetchDepth += sizeUpdate;
    @try {
        %orig;
    } @finally {
        P18LibraryImagePrefetchDepth -= sizeUpdate;
    }
}

%end

%hook SBHIconImageCache

- (void)cacheImagesForIcons:(id)icons {
    // This overload only calls imageForIcon: for every app synchronously. Keep
    // normal cache misses and the asynchronous completion overload unchanged.
    if (!P18LibraryImagePrefetchDepth) {
        %orig;
    }
}

%end

%end

%group IconSize

%hook SBHIconManager

- (void)setListLayoutProviderLayoutOptions:(unsigned long long)options {
    if (!P18UpdatesIconSizeInPlace(self)) {
        %orig(P18LayoutOptionsForIconSize(self, options));
        return;
    }
    if (!P18LibrarySizeUpdateDepth) {
        P18PendingLibrarySetups = [NSMapTable strongToStrongObjectsMapTable];
    }
    P18LibrarySizeUpdateDepth++;
    @try {
        %orig(P18LayoutOptionsForIconSize(self, options));
    } @finally {
        @try {
            if (P18LibrarySizeUpdateDepth == 1) {
                NSMapTable *pending = P18PendingLibrarySetups;
                P18PendingLibrarySetups = nil;
                for (SBHLibraryViewController *controller in pending) {
                    P18LibraryIconSizeUpdate *update = [pending objectForKey:controller];
                    if (update.needsSetup) {
                        [update apply];
                        [controller _setupIconTableViewController:update.animated];
                    }
                }
            }
        } @finally {
            P18LibrarySizeUpdateDepth--;
        }
    }
}

- (void)_finishResetRootIconListsReusingPreviousControllers:(BOOL)reuse {
    if (P18UpdatesIconSizeInPlace(self)) {
        P18UpdateIconSizeControllers(self);
    } else {
        %orig;
    }
}

- (void)_prepareToResetRootIconLists {
    if (!P18UpdatesIconSizeInPlace(self)) {
        %orig;
    }
}

- (BOOL)relayout {
    // A size-only change preserves the model's grid coordinates, as in iOS 18.
    return P18UpdatesIconSizeInPlace(self) ? NO : %orig;
}

%end

%hook SBHDefaultIconListLayoutProvider

- (unsigned long long)layoutOptionsForIconLocation:(NSString *)location {
    unsigned long long options = %orig;
    if ((options & 0x10) && [location hasPrefix:@"SBIconLocationAppLibrary"] &&
        ![location isEqualToString:@"SBIconLocationAppLibraryCategoryPodExpanded"]) {
        options &= ~0x18ULL;
    }
    return options;
}

- (SBIconListGridLayout *)makeLayoutForIconLocation:(NSString *)location {
    return P18LayoutByApplyingIconSize(self, %orig, location);
}

%end

%hook SBIconListView

- (void)removeAllIconViews {
    if (!P18PreservesIconViews(self)) {
        %orig;
    }
}

%end

%hook SBIconView

- (void)prepareForReuse {
    UIView *imageView = [(SBIconView *)self _iconImageView];
    [P18IconImageSizeTransition cancelForImageView:imageView];
    [P18ClockIconSizeTransition cancelForImageView:imageView];
    %orig;
}

- (void)_updateLabel {
    %orig;
    P18KeepAnimatingIconLabelVisible([(SBIconView *)self labelView]);
}

- (void)setLabelAccessoryHidden:(BOOL)hidden {
    %orig;
    P18KeepAnimatingIconLabelVisible([(SBIconView *)self labelAccessoryView]);
}

- (BOOL)allowsLabelArea {
    // The native provider setter updates labels before the stored allowance is
    // changed. Hide them immediately so it does not render a label just to remove it.
    return %orig && (P18ReadingRequestedLabelArea == self || !P18IconViewHidesLabel(self));
}

- (void)setAllowsLabelArea:(BOOL)allowed {
    objc_setAssociatedObject(self, &P18RequestedLabelAreaKey, @(allowed), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    %orig(allowed && !P18IconViewHidesLabel(self));
}

- (void)setListLayoutProvider:(SBHDefaultIconListLayoutProvider *)provider {
    if (!objc_getAssociatedObject(self, &P18RequestedLabelAreaKey)) {
        SBIconView *previous = P18ReadingRequestedLabelArea;
        P18ReadingRequestedLabelArea = self;
        BOOL requested;
        @try {
            requested = [self allowsLabelArea];
        } @finally {
            P18ReadingRequestedLabelArea = previous;
        }
        objc_setAssociatedObject(self, &P18RequestedLabelAreaKey, @(requested), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    %orig;
    [self setAllowsLabelArea:[objc_getAssociatedObject(self, &P18RequestedLabelAreaKey) boolValue]];
}

- (void)setLocation:(NSString *)location animated:(BOOL)animated {
    %orig;
    NSNumber *requested = objc_getAssociatedObject(self, &P18RequestedLabelAreaKey);
    if (requested) {
        [self setAllowsLabelArea:requested.boolValue];
    }
}

%end

%end

void P18InstallIconSizeHooks(void) {
    Class manager = NSClassFromString(@"SBHIconManager");
    Class provider = NSClassFromString(@"SBHDefaultIconListLayoutProvider");
    Class list = NSClassFromString(@"SBIconListView");
    Class view = NSClassFromString(@"SBIconView");
    if (!class_getInstanceMethod(manager, @selector(setListLayoutProviderLayoutOptions:)) ||
        !class_getInstanceMethod(manager, @selector(_finishResetRootIconListsReusingPreviousControllers:)) ||
        !class_getInstanceMethod(manager, @selector(_prepareToResetRootIconLists)) ||
        !class_getInstanceMethod(manager, @selector(relayout)) ||
        !class_getInstanceVariable(NSClassFromString(@"SBFolderController"), "_listLayoutProvider") ||
        !class_getInstanceVariable(NSClassFromString(@"SBFolderView"), "_listLayoutProvider") ||
        !class_getInstanceMethod(provider, @selector(makeLayoutForIconLocation:)) ||
        !class_getInstanceMethod(provider, @selector(layoutOptionsForIconLocation:)) ||
        !class_getInstanceMethod(list, @selector(removeAllIconViews)) ||
        !class_getInstanceMethod(view, @selector(setAllowsLabelArea:)) ||
        !class_getInstanceMethod(view, @selector(_updateLabel)) ||
        !class_getInstanceMethod(view, @selector(setLabelAccessoryHidden:)) ||
        !class_getInstanceMethod(view, @selector(prepareForReuse)) ||
        !class_getInstanceMethod(view, @selector(allowsLabelArea))) {
        NSLog(@"Palette18: icon size hooks unavailable");
        return;
    }
    %init(IconSize, SBHIconManager = manager, SBHDefaultIconListLayoutProvider = provider, SBIconListView = list, SBIconView = view);
    Class library = NSClassFromString(@"SBHLibraryViewController");
    Class cache = NSClassFromString(@"SBHIconImageCache");
    Class table = NSClassFromString(@"SBHIconLibraryTableViewController");
    Class model = NSClassFromString(@"_SBHLibraryCollectionOfModelThings");
    BOOL libraryGettersAvailable = YES;
    for (NSString *getter in @[@"iconViewProvider", @"iconModel", @"listLayoutProvider",
                               @"iconImageCache", @"folderIconImageCache", @"categoryMapProvider"]) {
        libraryGettersAvailable &= class_getInstanceMethod(library, NSSelectorFromString(getter)) != NULL;
    }
    if (class_getInstanceMethod(library, @selector(_setupIconTableViewController:)) &&
        class_getInstanceMethod(library, @selector(_rebuildIconCache)) &&
        class_getInstanceMethod(library, @selector(iconTableViewController)) &&
        class_getInstanceVariable(library, "_model") &&
        class_getInstanceMethod(table, @selector(setListLayoutProvider:)) &&
        class_getInstanceMethod(table, @selector(setIconImageCache:)) &&
        class_getInstanceMethod(table, @selector(enumerateDisplayedIconViewsUsingBlock:)) &&
        class_getInstanceMethod(model, @selector(initWithIconViewProvider:iconModel:rootFolder:listLayoutProvider:iconImageCache:folderIconImageCache:categoryMapProvider:)) &&
        class_getInstanceMethod(model, @selector(examineModelValidityWithError:)) &&
        libraryGettersAvailable &&
        class_getInstanceMethod(NSClassFromString(@"SBHIconModel"), @selector(rootFolder)) &&
        class_getInstanceMethod(cache, @selector(cacheImagesForIcons:))) {
        %init(IconSizeLibraryCache, SBHLibraryViewController = library, SBHIconImageCache = cache);
    } else {
        NSLog(@"Palette18: incremental App Library updates unavailable");
    }
}
