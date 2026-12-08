#import "P18IconAppearanceInternal.h"
#import "../widgets/P18WidgetAppearance.h"
#import "../../private/IconRendering.h"
#import "../../private/ChronoUIServices.h"
#import <objc/runtime.h>
#import <string.h>

typedef struct P18NativeImageRead {
    __unsafe_unretained SBHIconImageCache *cache;
    __unsafe_unretained SBIcon *icon;
    struct P18NativeImageRead *previous;
} P18NativeImageRead;

typedef struct P18AppearanceNotification {
    __unsafe_unretained SBHIconImageCache *cache;
    __unsafe_unretained SBIcon *icon;
    __unsafe_unretained NSMutableSet<SBFolderIconImageCache *> *remainingFolders;
} P18AppearanceNotification;

static _Thread_local P18NativeImageRead *P18NativeImageReads;
static _Thread_local P18AppearanceNotification *P18ActiveAppearanceNotification;
static char P18MatchingIconKey;
static char P18DisplayedIconKey;
static BOOL P18CanTrackDisplayedIcons;

@interface P18DisplayedIcon : NSObject
@property (nonatomic, weak) SBIcon *icon;
@property (nonatomic, weak) UIImage *image;
@end

@implementation P18DisplayedIcon
@end

@interface P18MatchingIcon : NSObject
@property (nonatomic, weak) SBIcon *icon;
@property (nonatomic, weak) SBHIconImageCache *cache;
@property (nonatomic, strong) P18AppearanceState *state;
@property (nonatomic, strong) UIImage *displayed;
@end

@implementation P18MatchingIcon
@end

BOOL P18MatchingIconAppearanceForImageView(SBIconImageView *imageView,
                                           P18AppearanceState **stateOut,
                                           UIImage **displayedImageOut) {
    SBIconView *owner = imageView.iconView;
    P18MatchingIcon *matching = objc_getAssociatedObject(owner, &P18MatchingIconKey);
    if (!matching || matching.icon != imageView.icon || !matching.state) {
        return NO;
    }
    if (stateOut) {
        *stateOut = matching.state;
    }
    if (displayedImageOut) {
        *displayedImageOut = matching.displayed;
    }
    return YES;
}

static BOOL P18BeginNativeImageRead(P18NativeImageRead *read, SBHIconImageCache *cache,
                                   SBIcon *icon) {
    BOOL outer = YES;
    for (P18NativeImageRead *active = P18NativeImageReads; active; active = active->previous) {
        if (active->cache == cache && active->icon == icon) {
            outer = NO;
            break;
        }
    }
    // Alias accessors for the same image read raw data. A folder's own native
    // image request can also read its children, which still need their style.
    *read = (P18NativeImageRead){cache, icon, P18NativeImageReads};
    P18NativeImageReads = read;
    return outer;
}

static UIImage *P18ReadTransitionIconImage(SBIconImageView *view, BOOL unmasked,
                                           UIImage *(^nativeRead)(void)) {
    SBIconView *owner = view.iconView;
    P18MatchingIcon *matching = objc_getAssociatedObject(owner, &P18MatchingIconKey);
    SBIcon *icon = view.icon;
    if (matching.icon != icon) {
        matching = nil;
    }
    SBHIconImageCache *nativeCache = view.iconImageCache;
    if (!icon || (!matching && (nativeCache || !unmasked))) {
        return nativeRead();
    }

    SBHIconImageCache *sourceCache = matching.cache;
    P18AppearanceState *state = matching.state;
    if (!matching) {
        P18AppearanceContext *context = P18ContextForView(owner);
        sourceCache = owner.iconImageCache ?: context.manager.iconImageCache;
        state = context.state;
    }
    if (!sourceCache || !state) {
        return nativeRead();
    }

    UIImage *source;
    P18NativeImageRead read;
    P18BeginNativeImageRead(&read, nativeCache, icon);
    @try { source = nativeRead(); } @finally { P18NativeImageReads = read.previous; }
    // The native temporary cache is seeded with the already displayed masked
    // raster. Keep that exact image rather than composing it a second time.
    if (!unmasked && source.CGImage && (source.CGImage == matching.displayed.CGImage ||
        (P18CanTrackDisplayedIcons && source == nativeCache.genericImage))) {
        return source;
    }
    return P18TransitionIconImage(sourceCache, icon, source, state, unmasked);
}

static UIImage *P18PreserveDisplayedIcon(SBIconImageView *view, UIImage *image) {
    if (!P18CanTrackDisplayedIcons || !NSThread.isMainThread) {
        return image;
    }
    SBHIconImageCache *cache = view.iconImageCache;
    SBIcon *icon = view.icon;
    if (P18ContextForCache(cache).state.style == P18IconImageStyleLight || !P18CanRenderIcon(icon)) {
        objc_setAssociatedObject(view, &P18DisplayedIconKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return image;
    }
    P18DisplayedIcon *previous = objc_getAssociatedObject(view, &P18DisplayedIconKey);
    if (image.CGImage && image != cache.genericImage) {
        if (!previous) {
            previous = [P18DisplayedIcon new];
            objc_setAssociatedObject(view, &P18DisplayedIconKey, previous,
                                     OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        previous.icon = icon;
        previous.image = image;
        return image;
    }

    // Native loading behaviors 1 and 2 have already queued the missing image.
    // Hold the current frame only while the same view is still showing it.
    NSUInteger behavior = view.iconView.imageLoadingBehavior;
    UIImage *displayed = previous.image;
    if ((behavior == 1 || behavior == 2) && previous.icon == icon && displayed.CGImage &&
        view.displayedImage.CGImage == displayed.CGImage) {
        return displayed;
    }
    return image;
}

UIImage *P18OriginalIconImage(SBHIconImageCache *cache, SBIcon *icon, BOOL unmasked, BOOL cachedOnly) {
    P18NativeImageRead read;
    P18BeginNativeImageRead(&read, cache, icon);
    @try {
        if (unmasked) return cachedOnly ? [cache cachedUnmaskedImageForIcon:icon] : [cache unmaskedImageForIcon:icon];
        return cachedOnly ? [cache cachedImageForIcon:icon] : [cache imageForIcon:icon];
    } @finally { P18NativeImageReads = read.previous; }
}

static void P18PrepareNativeIcon(SBHIconImageCache *cache, SBIcon *icon, BOOL unmasked,
                                 dispatch_block_t completion) {
    P18NativeImageRead read;
    P18BeginNativeImageRead(&read, cache, icon);
    @try { [cache cacheImageForIcon:icon options:unmasked ? 1 : 0 completionHandler:completion]; }
    @finally { P18NativeImageReads = read.previous; }
}

void P18PrepareNativeIconSources(SBHIconImageCache *cache, SBIcon *icon,
    BOOL needsArtwork, BOOL needsMask, dispatch_block_t completion) {
    if (!needsMask) {
        if (needsArtwork)
            P18PrepareNativeIcon(cache, icon, YES, completion);
        else
            completion();
        return;
    }
    P18PrepareNativeIcon(cache, icon, NO, ^{
        if (!needsArtwork) {
            completion();
            return;
        }
        // Submit the second request after the native masked producer has left
        // its completion, so a request for the same icon cannot merge with it.
        dispatch_async(dispatch_get_main_queue(), ^{
            P18PrepareNativeIcon(cache, icon, YES, completion);
        });
    });
}

void P18NotifyIconAppearanceChanged(SBHIconImageCache *cache, SBIcon *icon) {
    if (!cache || !icon) return;
    NSArray<SBFolderIconImageCache *> *folders = P18RegisteredFolderCaches(cache);
    NSMutableSet<SBFolderIconImageCache *> *remaining = folders.count
        ? [NSMutableSet setWithArray:folders] : nil;
    P18AppearanceNotification *previous = P18ActiveAppearanceNotification;
    P18AppearanceNotification notification = {cache, icon, remaining};
    P18ActiveAppearanceNotification = &notification;
    @try {
        [cache notifyObserversOfUpdateForIcon:icon];
        // A closed folder's composite can be cached before its observer is
        // attached. Update those known folder caches as part of this publish.
        for (SBFolderIconImageCache *folderCache in remaining.allObjects)
            P18UpdateFolderPreviewsForIcon(folderCache, cache, icon);
    } @finally { P18ActiveAppearanceNotification = previous; }
    P18AppSwitcherIconDidChange(cache, icon);
}

%group IconAppearanceLegacyRead
%hook SBHIconImageCache
// The native imageForIcon: wrapper falls back to a generic image when its
// realImageForIcon: call misses. Only the real artwork belongs to our cache.
- (UIImage *)realImageForIcon:(SBIcon *)icon {
    P18NativeImageRead read;
    BOOL outer = P18BeginNativeImageRead(&read, self, icon);
    UIImage *image;
    @try { image = %orig; } @finally { P18NativeImageReads = read.previous; }
    return outer ? P18AppearanceImageForCache(self, icon, image, NO) : image;
}
%end
%end

%group IconAppearanceOptionsRead
%hook SBHIconImageCache
- (UIImage *)realImageForIcon:(SBIcon *)icon options:(NSUInteger)options {
    P18NativeImageRead read;
    BOOL outer = P18BeginNativeImageRead(&read, self, icon);
    UIImage *image;
    @try { image = %orig(icon, options); } @finally { P18NativeImageReads = read.previous; }
    return outer ? P18AppearanceImageForCache(self, icon, image, NO) : image;
}
- (UIImage *)unmaskedImageForIcon:(SBIcon *)icon options:(NSUInteger)options {
    P18NativeImageRead read;
    BOOL outer = P18BeginNativeImageRead(&read, self, icon);
    UIImage *image;
    @try { image = %orig(icon, options); } @finally { P18NativeImageReads = read.previous; }
    return outer ? P18AppearanceImageForCache(self, icon, image, YES) : image;
}
%end
%end

%group IconAppearance
%hook SBHIconImageCache
- (UIImage *)cachedImageForIcon:(SBIcon *)icon {
    P18NativeImageRead read;
    BOOL outer = P18BeginNativeImageRead(&read, self, icon);
    UIImage *image;
    @try { image = %orig; } @finally { P18NativeImageReads = read.previous; }
    return outer ? P18AppearanceImageForCache(self, icon, image, NO) : image;
}
- (UIImage *)unmaskedImageForIcon:(SBIcon *)icon {
    P18NativeImageRead read;
    BOOL outer = P18BeginNativeImageRead(&read, self, icon);
    UIImage *image;
    @try { image = %orig; } @finally { P18NativeImageReads = read.previous; }
    return outer ? P18AppearanceImageForCache(self, icon, image, YES) : image;
}
- (UIImage *)cachedUnmaskedImageForIcon:(SBIcon *)icon {
    P18NativeImageRead read;
    BOOL outer = P18BeginNativeImageRead(&read, self, icon);
    UIImage *image;
    @try { image = %orig; } @finally { P18NativeImageReads = read.previous; }
    return outer ? P18AppearanceImageForCache(self, icon, image, YES) : image;
}
- (void)notifyObserversOfUpdateForIcon:(SBIcon *)icon {
    P18AppearanceNotification *active = P18ActiveAppearanceNotification;
    if (!active || active->cache != self || active->icon != icon)
        P18NativeIconSourceDidChange(self, icon);
    %orig;
}
- (void)purgeCachedImagesForIcons:(NSArray *)icons {
    for (SBIcon *icon in icons) P18NativeIconSourceDidChange(self, icon);
    %orig;
}
- (void)purgeAllCachedImages {
    P18NativeIconCacheDidPurge(self);
    %orig;
}
%end

%hook SBIconView
- (void)setIconImageCache:(SBHIconImageCache *)cache {
    P18BindReplacementIconCache(self, self.iconImageCache, cache);
    %orig;
    P18UpdateIconViewAppearance(self);
}
- (void)didMoveToWindow {
    %orig;
    P18UpdateIconViewAppearance(self);
}
- (void)prepareForReuse {
    objc_setAssociatedObject(self, &P18MatchingIconKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    UIView *imageView = [(SBIconView *)self _iconImageView];
    if (imageView) {
        objc_setAssociatedObject(imageView, &P18DisplayedIconKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    P18ResetIconViewAppearance(self);
    %orig;
}
%end

%hook SBHIconManager
- (void)_finishResetRootIconListsReusingPreviousControllers:(BOOL)reuse {
    P18RefreshIconAppearanceCaches(self);
    %orig;
    P18RefreshIconAppearanceCaches(self);
}
%end

%hook SBHLibraryViewController
- (void)viewWillAppear:(BOOL)animated {
    %orig;
    P18RegisterLibraryIconAppearance(self);
}
- (void)viewDidAppear:(BOOL)animated {
    %orig;
    P18RegisterLibraryIconAppearance(self);
}
- (void)_rebuildIconCache {
    P18RegisterLibraryIconAppearance(self);
    %orig;
}
- (void)_setupIconTableViewController:(BOOL)animated {
    %orig;
    P18RegisterLibraryIconAppearance(self);
}
%end

%hook SBRootFolderController
- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    %orig;
    if (![self.traitCollection isEqual:previous]) P18RootIconAppearanceTraitsDidChange(self);
}
%end

%hook CHUISWidgetHostViewController
- (void)viewDidAppear:(BOOL)animated {
    %orig;
    for (UIView *ancestor = self.viewIfLoaded.superview; ancestor; ancestor = ancestor.superview) {
        if ([ancestor isKindOfClass:NSClassFromString(@"SBIconView")]) {
            P18UpdateIconViewAppearance((SBIconView *)ancestor);
            break;
        }
    }
}
%end
%end

%group IconAppearanceMatchingView
%hook SBIconView

- (void)configureMatchingIconView:(SBIconView *)view {
    SBIconView *source = self;
    SBHIconImageCache *cache = source.iconImageCache;
    SBIcon *icon = source.icon;
    id imageView = [source _iconImageView];
    UIImage *displayed = [imageView respondsToSelector:@selector(displayedImage)] ? [imageView displayedImage] : nil;
    P18AppearanceState *state = icon ? P18StateOfDisplayedIcon(cache, icon, displayed) : nil;
    P18MatchingIcon *matching = nil;
    if (state && view) {
        matching = [P18MatchingIcon new];
        matching.icon = icon;
        matching.cache = cache;
        matching.state = state;
        matching.displayed = displayed;
    }
    if (view) {
        objc_setAssociatedObject(view, &P18MatchingIconKey, matching, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    %orig;
}

%end

%hook SBIconImageView

- (UIImage *)contentsImage {
    UIImage *image = P18ReadTransitionIconImage(self, NO, ^{ return %orig; });
    return P18PreserveDisplayedIcon(self, image);
}

- (UIImage *)squareContentsImage {
    return P18ReadTransitionIconImage(self, YES, ^{ return %orig; });
}

%end
%end

%group IconAppearanceFolderCache
%hook SBIconView
- (void)setFolderIconImageCache:(SBFolderIconImageCache *)cache {
    SBFolderIconImageCache *previous = self.folderIconImageCache;
    P18BindReplacementIconCache(self, previous.iconImageCache, cache.iconImageCache);
    SBFolderIconImageView *preview = (SBFolderIconImageView *)[self _iconImageView];
    BOOL moveObserver = previous != cache && P18IsUpdatingFolderPreviewSize(self) &&
        [preview respondsToSelector:@selector(_folderIcon)] &&
        (!previous || [previous respondsToSelector:@selector(removeObserver:forFolderIcon:)]) &&
        (!cache || [cache respondsToSelector:@selector(addObserver:forFolderIcon:)]);
    SBFolderIcon *folder = moveObserver ? [preview _folderIcon] : nil;
    // The native setter redraws immediately but does not move the retained
    // image view's folder observer to the replacement cache.
    if (folder)
        [previous removeObserver:preview forFolderIcon:folder];
    %orig;
    if (folder && preview == [self _iconImageView]) {
        SBFolderIcon *currentFolder = [preview _folderIcon];
        if (currentFolder)
            [cache addObserver:preview forFolderIcon:currentFolder];
    }
    P18UpdateIconViewAppearance(self);
}
%end
%end

%group IconAppearanceFolderObserver
%hook SBFolderIconImageCache
- (void)iconImageCache:(SBHIconImageCache *)cache didUpdateImageForIcon:(SBIcon *)icon {
    P18AppearanceNotification *active = P18ActiveAppearanceNotification;
    if (active && active->cache == cache && active->icon == icon &&
        P18UpdateFolderPreviewsForIcon(self, cache, icon)) {
        [active->remainingFolders removeObject:self];
        return;
    }
    %orig;
}
%end
%end

%group IconAppearanceOpenFolder
%hook SBFloatyFolderController
- (void)viewWillAppear:(BOOL)animated {
    P18UpdateOpenFolderAppearance(self);
    %orig;
}
%end
%end

%group IconAppearanceWidgetHostView
%hook CHUISWidgetHostViewControllerView
- (void)didMoveToWindow {
    %orig;
    for (UIView *ancestor = self; ancestor; ancestor = ancestor.superview) {
        if ([ancestor isKindOfClass:NSClassFromString(@"SBIconView")]) {
            P18UpdateIconViewAppearance((SBIconView *)ancestor);
            break;
        }
    }
}
%end
%end

static BOOL P18IconAppearanceMethodMatches(Class cls, SEL selector, const char *encoding) {
    Method method = class_getInstanceMethod(cls, selector);
    return method && strcmp(method_getTypeEncoding(method), encoding) == 0;
}

void P18InstallIconAppearanceHooks(void) {
    Class cache = NSClassFromString(@"SBHIconImageCache");
    for (NSString *name in @[@"imageForIcon:", @"cachedImageForIcon:",
        @"unmaskedImageForIcon:", @"cachedUnmaskedImageForIcon:",
        @"cacheImageForIcon:options:completionHandler:", @"notifyObserversOfUpdateForIcon:",
        @"purgeCachedImagesForIcons:", @"purgeAllCachedImages"]) {
        if (!class_getInstanceMethod(cache, NSSelectorFromString(name))) {
            NSLog(@"Palette18: native icon appearance cache unavailable (%@)", name);
            return;
        }
    }
    if (P18IconAppearanceMethodMatches(cache, @selector(realImageForIcon:options:), "@32@0:8@16Q24") &&
        P18IconAppearanceMethodMatches(cache, @selector(unmaskedImageForIcon:options:), "@32@0:8@16Q24")) {
        %init(IconAppearanceOptionsRead);
    } else if (P18IconAppearanceMethodMatches(cache, @selector(realImageForIcon:), "@24@0:8@16")) {
        %init(IconAppearanceLegacyRead);
    } else {
        NSLog(@"Palette18: native icon appearance cache unavailable (real image accessor)");
        return;
    }
    %init(IconAppearance);
    P18InstallAppSwitcherIconHooks();
    Class icon = NSClassFromString(@"SBIconView");
    Class imageView = NSClassFromString(@"SBIconImageView");
    P18CanTrackDisplayedIcons = P18IconAppearanceMethodMatches(icon, @selector(imageLoadingBehavior), "Q16@0:8") &&
        P18IconAppearanceMethodMatches(cache, @selector(genericImage), "@16@0:8");
    if (P18IconAppearanceMethodMatches(icon, @selector(configureMatchingIconView:), "v24@0:8@16") &&
        P18IconAppearanceMethodMatches(icon, @selector(_iconImageView), "@16@0:8") &&
        P18IconAppearanceMethodMatches(imageView, @selector(icon), "@16@0:8") &&
        P18IconAppearanceMethodMatches(imageView, @selector(iconView), "@16@0:8") &&
        P18IconAppearanceMethodMatches(imageView, @selector(iconImageCache), "@16@0:8") &&
        P18IconAppearanceMethodMatches(imageView, @selector(displayedImage), "@16@0:8") &&
        P18IconAppearanceMethodMatches(imageView, @selector(contentsImage), "@16@0:8") &&
        P18IconAppearanceMethodMatches(imageView, @selector(squareContentsImage), "@16@0:8")) {
        %init(IconAppearanceMatchingView, SBIconView = icon, SBIconImageView = imageView);
    }
    Class folder = NSClassFromString(@"SBFloatyFolderController");
    if (folder && class_getInstanceMethod(folder, @selector(folderDelegate)) &&
        class_getInstanceMethod(folder, @selector(outerFolderController)) &&
        class_getInstanceMethod(folder, @selector(iconImageCache))) {
        %init(IconAppearanceOpenFolder);
    }
    if (class_getInstanceMethod(NSClassFromString(@"SBIconView"),
                                @selector(setFolderIconImageCache:))) {
        %init(IconAppearanceFolderCache);
    }
    Class folderCache = NSClassFromString(@"SBFolderIconImageCache");
    if (class_getInstanceMethod(folderCache, @selector(iconImageCache:didUpdateImageForIcon:))) {
        %init(IconAppearanceFolderObserver);
    }
    Class widgetHostView = NSClassFromString(@"CHUISWidgetHostViewControllerView");
    if (widgetHostView && class_getInstanceMethod(widgetHostView, @selector(didMoveToWindow))) {
        %init(IconAppearanceWidgetHostView);
    }
}
