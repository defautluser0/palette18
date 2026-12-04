#import "P18IconAppearanceInternal.h"
#import "P18CalendarIconAppearance.h"
#import "P18LiveIconAppearance.h"
#import "../layout/P18IconSize.h"
#import "../../private/IconRendering.h"
#import "../../private/LiveIcons.h"

@interface P18PresentedIcon : NSObject
@property (nonatomic, strong) UIImage *image;
@property (nonatomic, weak) SBHIconImageCache *cache;
@property (nonatomic, strong) UITraitCollection *traits;
@property (nonatomic, strong) P18AppearanceState *state;
@end
@implementation P18PresentedIcon
@end

@interface P18AppearanceCacheRegistration : NSObject
@property (nonatomic, weak) P18AppearanceContext *context;
@property (nonatomic, strong) NSCache<NSString *, UIImage *> *originals;
@property (nonatomic, strong) NSCache<NSString *, UIImage *> *masks;
@property (nonatomic, strong) NSMapTable<SBIcon *, NSNumber *> *revisions;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSObject *> *pending;
@property (atomic, strong) NSCache<NSString *, P18PresentedIcon *> *presented;
@property (nonatomic) BOOL inheritsPresentation;
@property (nonatomic, strong)
    NSMapTable<SBFolderIconImageCache *, NSHashTable<SBFolderIcon *> *> *folders;
@property (nonatomic) NSUInteger epoch;
@end
@implementation P18AppearanceCacheRegistration
- (instancetype)init {
    if ((self = [super init])) {
        _originals = [NSCache new];
        _originals.totalCostLimit = 16 * 1024 * 1024;
        _originals.countLimit = 128;
        _masks = [NSCache new];
        _masks.totalCostLimit = 16 * 1024 * 1024;
        _masks.countLimit = 128;
        _revisions = [NSMapTable weakToStrongObjectsMapTable];
        _pending = [NSMutableDictionary dictionary];
        _presented = [NSCache new];
        _presented.totalCostLimit = 12 * 1024 * 1024;
        _presented.countLimit = 128;
    }
    return self;
}
@end

@interface P18PreparedIconImage : NSObject
@property (nonatomic, weak) SBHIconImageCache *cache;
@property (nonatomic, strong) SBIcon *icon;
@property (nonatomic, weak) P18AppearanceCacheRegistration *registration;
@property (nonatomic) NSUInteger epoch;
@property (nonatomic) NSUInteger revision;
@property (nonatomic, strong) UIImage *image;
@end
@implementation P18PreparedIconImage
@end

static NSMapTable *P18Registrations(void) {
    static NSMapTable *table;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        table = [NSMapTable weakToStrongObjectsMapTable];
    });
    return table;
}

static P18AppearanceCacheRegistration *P18Registration(SBHIconImageCache *cache) {
    if (!cache)
        return nil;
    NSMapTable *registrations = P18Registrations();
    @synchronized(registrations) {
        return [registrations objectForKey:cache];
    }
}

P18AppearanceContext *P18ContextForCache(SBHIconImageCache *cache) {
    return P18Registration(cache).context;
}

void P18RegisterCache(SBHIconImageCache *cache, P18AppearanceContext *context) {
    if (!cache || !context)
        return;
    NSMapTable *registrations = P18Registrations();
    @synchronized(registrations) {
        P18AppearanceCacheRegistration *registration = [registrations objectForKey:cache];
        if (registration.context == context)
            return;
        registration = [P18AppearanceCacheRegistration new];
        registration.context = context;
        [registrations setObject:registration forKey:cache];
    }
}

void P18RegisterFolderPreview(SBFolderIconImageCache *folderCache, SBFolderIcon *folder,
                              P18AppearanceContext *context) {
    if (!folderCache || !folder || !context)
        return;
    SBHIconImageCache *cache = folderCache.iconImageCache;
    P18RegisterCache(cache, context);
    P18AppearanceCacheRegistration *registration = P18Registration(cache);
    if (!registration)
        return;
    if (!registration.folders)
        registration.folders = [NSMapTable weakToStrongObjectsMapTable];
    NSHashTable<SBFolderIcon *> *folders = [registration.folders objectForKey:folderCache];
    if (!folders) {
        folders = [NSHashTable weakObjectsHashTable];
        [registration.folders setObject:folders forKey:folderCache];
    }
    [folders addObject:folder];
}

NSArray<SBFolderIconImageCache *> *P18RegisteredFolderCaches(SBHIconImageCache *cache) {
    if (!NSThread.isMainThread)
        return nil;
    return P18Registration(cache).folders.keyEnumerator.allObjects;
}

NSArray<SBFolderIcon *> *P18RegisteredFoldersForPreviewCache(SBHIconImageCache *cache,
                                                             SBFolderIconImageCache *folderCache) {
    if (!NSThread.isMainThread || !cache || folderCache.iconImageCache != cache)
        return nil;
    return [P18Registration(cache).folders objectForKey:folderCache].allObjects;
}

void P18BindReplacementIconCache(SBIconView *view, SBHIconImageCache *previous,
                                 SBHIconImageCache *replacement) {
    if (!NSThread.isMainThread || !replacement || previous == replacement)
        return;
    P18AppearanceContext *context = P18ContextForView(view);
    if (!context)
        return;
    P18RegisterCache(replacement, context);
    P18AppearanceCacheRegistration *old = P18Registration(previous);
    P18AppearanceCacheRegistration *next = P18Registration(replacement);
    if (old.context == context && !next.inheritsPresentation &&
        P18IsUpdatingIconSize(context.manager)) {
        // Keep the last displayed variant available across a size-only cache
        // replacement while the new native rendition is being prepared.
        next.presented = old.presented;
        next.inheritsPresentation = YES;
    }
}

static NSString *P18SourceKey(SBIcon *icon) {
    if ([icon respondsToSelector:@selector(iconImageCacheIdentifier)]) {
        NSString *identifier = icon.iconImageCacheIdentifier;
        if (identifier.length)
            return identifier;
    }
    return [NSString stringWithFormat:@"%p", icon];
}

static NSString *P18PresentedIconKey(SBIcon *icon, P18IconImageStyle style, BOOL unmasked) {
    return [NSString stringWithFormat:@"%ld/%d/%@", (long)style, unmasked, P18SourceKey(icon)];
}

static NSString *P18PreparedIconKey(SBHIconImageCache *cache, SBIcon *icon, BOOL unmasked) {
    return [NSString stringWithFormat:@"%p/%@/%d", cache, P18SourceKey(icon), unmasked];
}

static BOOL P18PreparedIconIsCurrent(P18PreparedIconImage *prepared,
                                     P18AppearanceCacheRegistration *registration) {
    if (!prepared || !registration || prepared.registration != registration)
        return NO;
    @synchronized(registration) {
        return registration.epoch == prepared.epoch &&
               [[registration.revisions objectForKey:prepared.icon] unsignedIntegerValue] ==
                   prepared.revision;
    }
}

BOOL P18PreparedFolderIconIsCurrent(
    SBHIconImageCache *cache, SBIcon *icon,
    NSDictionary<NSString *, P18PreparedIconImage *> *preparedIcons) {
    if (!cache || !icon || !preparedIcons)
        return NO;
    P18AppearanceCacheRegistration *registration = P18Registration(cache);
    P18PreparedIconImage *prepared = preparedIcons[P18PreparedIconKey(cache, icon, NO)];
    return prepared.icon == icon && prepared.image &&
           P18PreparedIconIsCurrent(prepared, registration);
}

BOOL P18PreparedIconsAreCurrent(NSDictionary<NSString *, P18PreparedIconImage *> *prepared) {
    for (P18PreparedIconImage *entry in prepared.objectEnumerator) {
        if (entry.image && !P18PreparedIconIsCurrent(entry, P18Registration(entry.cache)))
            return NO;
    }
    return YES;
}

P18AppearanceState *P18StateOfDisplayedIcon(SBHIconImageCache *cache, SBIcon *icon,
                                            UIImage *displayed) {
    P18AppearanceCacheRegistration *registration = P18Registration(cache);
    if (displayed.CGImage) {
        NSCache<NSString *, P18PresentedIcon *> *presented = registration.presented;
        for (P18IconImageStyle style = P18IconImageStyleDark; style <= P18IconImageStyleTinted;
             style++) {
            P18PresentedIcon *entry = [presented objectForKey:P18PresentedIconKey(icon, style, NO)];
            if (entry.image.CGImage == displayed.CGImage) {
                return entry.state;
            }
        }
    }
    return registration.context.state;
}

static UIImage *P18KeepPresentedIcon(SBHIconImageCache *cache, SBIcon *icon,
                                     P18AppearanceCacheRegistration *registration,
                                     P18AppearanceState *state, BOOL unmasked, UIImage *image,
                                     BOOL ready) {
    NSString *key = P18PresentedIconKey(icon, state.style, unmasked);
    NSCache<NSString *, P18PresentedIcon *> *presented = registration.presented;
    P18PresentedIcon *previous = [presented objectForKey:key];
    BOOL compatibleTraits = [previous.traits isEqual:state.traits];
    if (ready && image.CGImage && registration.context.state == state) {
        if (previous.cache == cache && previous.image == image && compatibleTraits &&
            previous.state == state)
            return image;
        P18PresentedIcon *entry = [P18PresentedIcon new];
        entry.image = image;
        entry.cache = cache;
        entry.traits = state.traits;
        entry.state = state;
        [presented
            setObject:entry
               forKey:key
                 cost:CGImageGetBytesPerRow(image.CGImage) * CGImageGetHeight(image.CGImage)];
        return image;
    }
    return ready || !compatibleTraits ? image : previous.image;
}

BOOL P18CanRenderIcon(SBIcon *icon) {
    // The Clock owns live layers and folders compose their individual children.
    if (!icon || ![icon respondsToSelector:@selector(isApplicationIcon)] ||
        ![icon respondsToSelector:@selector(isBookmarkIcon)])
        return NO;
    if (!icon.isApplicationIcon && !icon.isBookmarkIcon)
        return NO;
    NSString *bundle = icon.applicationBundleID;
    return ![bundle isEqualToString:@"com.apple.mobiletimer"] &&
           ![bundle isEqualToString:@"com.apple.mobilecal"];
}

static void P18StoreOriginal(P18AppearanceCacheRegistration *registration, SBIcon *icon,
                             UIImage *image) {
    if (!image.CGImage)
        return;
    NSString *key = P18SourceKey(icon);
    if ([registration.originals objectForKey:key])
        return;
    size_t cost = CGImageGetBytesPerRow(image.CGImage) * CGImageGetHeight(image.CGImage);
    [registration.originals setObject:image forKey:key cost:cost];
}

static void P18StoreMask(P18AppearanceCacheRegistration *registration, SBIcon *icon,
                         UIImage *image) {
    if (!image.CGImage)
        return;
    NSString *key = P18SourceKey(icon);
    if ([registration.masks objectForKey:key])
        return;
    size_t cost = CGImageGetBytesPerRow(image.CGImage) * CGImageGetHeight(image.CGImage);
    [registration.masks setObject:image forKey:key cost:cost];
}

static UIImage *P18CachedOriginal(SBHIconImageCache *cache, SBIcon *icon,
                                  P18AppearanceCacheRegistration *registration) {
    if (!cache || !icon || !registration)
        return nil;
    NSString *key = P18SourceKey(icon);
    NSUInteger revision, epoch;
    UIImage *image, *mask;
    @synchronized(registration) {
        image = [registration.originals objectForKey:key];
        mask = [registration.masks objectForKey:key];
        revision = [[registration.revisions objectForKey:icon] unsignedIntegerValue];
        epoch = registration.epoch;
    }

    // A page or folder preview can request only the masked rendition even
    // though SpringBoard already has the original artwork in its cache. Read
    // that cache synchronously (without starting image generation) before
    // falling back to the async preparation path.
    UIImage *cached = image ? nil : P18OriginalIconImage(cache, icon, YES, YES);
    UIImage *cachedMask = mask ? nil : P18OriginalIconImage(cache, icon, NO, YES);
    if (!image && !cached.CGImage && !cachedMask.CGImage)
        return nil;
    @synchronized(registration) {
        if (registration.epoch != epoch ||
            [[registration.revisions objectForKey:icon] unsignedIntegerValue] != revision)
            return nil;
        P18StoreOriginal(registration, icon, cached);
        P18StoreMask(registration, icon, cachedMask);
        return [registration.originals objectForKey:key];
    }
}

static BOOL P18ImagesHaveSameGeometry(UIImage *first, UIImage *second) {
    return first.CGImage && second.CGImage && CGSizeEqualToSize(first.size, second.size) &&
           first.scale == second.scale && first.imageOrientation == second.imageOrientation &&
           CGImageGetWidth(first.CGImage) == CGImageGetWidth(second.CGImage) &&
           CGImageGetHeight(first.CGImage) == CGImageGetHeight(second.CGImage);
}

static UIImage *P18ContextCachedOriginal(SBHIconImageCache *currentCache, UIImage *reference,
                                         SBIcon *icon, P18AppearanceCacheRegistration *registration,
                                         P18AppearanceContext *context, NSUInteger revision,
                                         NSUInteger epoch) {
    if (!currentCache || !reference.CGImage || !icon || !registration || !context)
        return nil;
    SBHIconImageCache *sourceCaches[] = {context.manager.iconImageCache,
                                         context.root.iconImageCache};
    for (NSUInteger index = 0; index < sizeof(sourceCaches) / sizeof(sourceCaches[0]); index++) {
        SBHIconImageCache *sourceCache = sourceCaches[index];
        if (!sourceCache || sourceCache == currentCache ||
            (index && sourceCache == sourceCaches[index - 1]))
            continue;
        P18AppearanceCacheRegistration *sourceRegistration = P18Registration(sourceCache);
        UIImage *candidate = P18CachedOriginal(sourceCache, icon, sourceRegistration);
        if (!P18ImagesHaveSameGeometry(reference, candidate))
            continue;
        BOOL sourceIsCurrent;
        @synchronized(sourceRegistration) {
            sourceIsCurrent =
                [sourceRegistration.originals objectForKey:P18SourceKey(icon)] == candidate;
        }
        if (!sourceIsCurrent)
            continue;
        @synchronized(registration) {
            if (registration.epoch != epoch ||
                [[registration.revisions objectForKey:icon] unsignedIntegerValue] != revision)
                return nil;
            P18StoreOriginal(registration, icon, candidate);
            return [registration.originals objectForKey:P18SourceKey(icon)];
        }
    }
    return nil;
}

static UIImage *P18RenderAppearance(SBHIconImageCache *cache, SBIcon *icon, UIImage *artwork,
                                    UIImage *mask, P18AppearanceCacheRegistration *registration,
                                    P18AppearanceState *state, NSUInteger revision,
                                    NSUInteger epoch, BOOL unmasked, BOOL publishCachedResult) {
    NSString *identifier =
        [NSString stringWithFormat:@"%p/%lu/%@", cache, (unsigned long)epoch, P18SourceKey(icon)];
    __weak SBHIconImageCache *weakCache = cache;
    __weak SBIcon *weakIcon = icon;
    dispatch_block_t publish = ^{
        SBHIconImageCache *currentCache = weakCache;
        SBIcon *currentIcon = weakIcon;
        if (!currentCache || !currentIcon || registration.context.state != state ||
            P18Registration(currentCache) != registration)
            return;
        @synchronized(registration) {
            if (registration.epoch != epoch || [[registration.revisions objectForKey:currentIcon]
                                                   unsignedIntegerValue] != revision)
                return;
        }
        P18NotifyIconAppearanceChanged(currentCache, currentIcon);
    };
    BOOL ready;
    UIImage *image = [[P18IconRenderingCache sharedCache] imageForArtwork:artwork
                                                                     mask:mask
                                                               identifier:identifier
                                                           sourceRevision:revision
                                                         bundleIdentifier:icon.applicationBundleID
                                                                    style:state.style
                                                                tintColor:state.tint
                                                                   traits:state.traits
                                                                    ready:&ready
                                                               completion:publish];
    if (ready && publishCachedResult)
        dispatch_async(dispatch_get_main_queue(), publish);
    return publishCachedResult
               ? image
               : P18KeepPresentedIcon(cache, icon, registration, state, unmasked, image, ready);
}

static void P18PrewarmIcon(SBHIconImageCache *cache, SBIcon *icon,
                           P18AppearanceCacheRegistration *registration, BOOL publish) {
    P18AppearanceState *state = registration.context.state;
    if (!state)
        return;
    UIImage *artwork, *mask;
    NSUInteger revision, epoch;
    @synchronized(registration) {
        artwork = [registration.originals objectForKey:P18SourceKey(icon)];
        mask = [registration.masks objectForKey:P18SourceKey(icon)];
        revision = [[registration.revisions objectForKey:icon] unsignedIntegerValue];
        epoch = registration.epoch;
    }
    if (!artwork)
        return;
    if (publish && state.style != P18IconImageStyleLight)
        P18RenderAppearance(cache, icon, artwork, mask, registration, state, revision, epoch, NO,
                            YES);
    if (state.style != P18IconImageStyleLight && P18CanRenderIcon(icon)) {
        P18TransitionIconImage(cache, icon, artwork, state, YES);
    }
    NSString *bundle = icon.applicationBundleID;
    if ([bundle isEqualToString:@"com.apple.mobilecal"])
        bundle = nil;
    NSString *identifier =
        [NSString stringWithFormat:@"%p/%lu/%@", cache, (unsigned long)epoch, P18SourceKey(icon)];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        for (P18IconImageStyle style = P18IconImageStyleDark; style <= P18IconImageStyleTinted;
             style++) {
            if (publish && state.style == style)
                continue;
            if (registration.context.state != state)
                return;
            @synchronized(registration) {
                if (registration.epoch != epoch ||
                    [[registration.revisions objectForKey:icon] unsignedIntegerValue] != revision)
                    return;
            }
            [[P18IconRenderingCache sharedCache] imageForArtwork:artwork
                                                            mask:mask
                                                      identifier:identifier
                                                  sourceRevision:revision
                                                bundleIdentifier:bundle
                                                           style:style
                                                       tintColor:state.tint
                                                          traits:state.traits
                                                           ready:NULL
                                                      completion:nil];
        }
    });
}

static void P18RequestOriginal(SBHIconImageCache *cache, SBIcon *icon,
                               P18AppearanceCacheRegistration *registration, BOOL publish) {
    NSString *key = P18SourceKey(icon);
    NSObject *token = [NSObject new];
    NSUInteger epoch;
    BOOL needsArtwork, needsMask;
    @synchronized(registration) {
        needsArtwork = ![registration.originals objectForKey:key];
        needsMask = ![registration.masks objectForKey:key];
        if (!needsArtwork && !needsMask) {
            P18PrewarmIcon(cache, icon, registration, publish);
            return;
        }
        if (registration.pending[key] || registration.pending.count >= 256)
            return;
        registration.pending[key] = token;
        epoch = registration.epoch;
    }
    __weak SBHIconImageCache *weakCache = cache;
    dispatch_async(dispatch_get_main_queue(), ^{
        SBHIconImageCache *nativeCache = weakCache;
        if (!nativeCache)
            return;
        @synchronized(registration) {
            if (registration.epoch != epoch || registration.pending[key] != token)
                return;
        }
        P18PrepareNativeIconSources(nativeCache, icon, needsArtwork, needsMask, ^{
            // Leave the native cache's call stack before invoking its observers.
            dispatch_async(dispatch_get_main_queue(), ^{
                SBHIconImageCache *currentCache = weakCache;
                if (!currentCache || P18Registration(currentCache) != registration)
                    return;
                NSUInteger revision;
                @synchronized(registration) {
                    if (registration.epoch != epoch || registration.pending[key] != token)
                        return;
                    revision = [[registration.revisions objectForKey:icon] unsignedIntegerValue];
                }
                UIImage *original = P18OriginalIconImage(currentCache, icon, YES, YES);
                UIImage *mask = P18OriginalIconImage(currentCache, icon, NO, YES);
                if (!original &&
                    (![icon respondsToSelector:@selector(canGenerateIconsInBackground)] ||
                     ![icon canGenerateIconsInBackground])) {
                    original = P18OriginalIconImage(currentCache, icon, YES, NO);
                }
                @synchronized(registration) {
                    if (registration.epoch != epoch || registration.pending[key] != token)
                        return;
                    [registration.pending removeObjectForKey:key];
                    if ([[registration.revisions objectForKey:icon] unsignedIntegerValue] !=
                        revision)
                        return;
                    P18StoreOriginal(registration, icon, original);
                    P18StoreMask(registration, icon, mask);
                }
                if (original)
                    P18PrewarmIcon(currentCache, icon, registration, YES);
            });
        });
    });
}

static BOOL P18BindCalendarSource(SBIcon *icon, UIImage *source) {
    if (!NSThread.isMainThread || ![icon respondsToSelector:@selector(imageProvider)])
        return NO;
    SBCalendarIconImageProvider *provider = [(SBHCalendarApplicationIcon *)icon imageProvider];
    if (![provider respondsToSelector:@selector(preparedISIcon)])
        return NO;
    CUIKIcon *recipe = [provider preparedISIcon];
    if (![recipe isKindOfClass:NSClassFromString(@"CUIKIcon")])
        return NO;
    // Disk-cache hits bypass CUIK's generator. The live provider still supplies
    // the native date, locale, calendar and format without regenerating Light.
    P18RememberCalendarRecipe(source.CGImage, recipe.dateComponents, recipe.calendar, recipe.format,
                              source.size, source.scale, [recipe.iconGenerator class]);
    return P18CalendarHasRecipeForSource(source);
}

UIImage *P18TransitionIconImage(SBHIconImageCache *cache, SBIcon *icon, UIImage *source,
                                P18AppearanceState *state, BOOL unmasked) {
    P18AppearanceCacheRegistration *registration = P18Registration(cache);
    if (!registration || !state || state.style == P18IconImageStyleLight || !source.CGImage) {
        return source;
    }
    NSUInteger revision, epoch;
    @synchronized(registration) {
        revision = [[registration.revisions objectForKey:icon] unsignedIntegerValue];
        epoch = registration.epoch;
    }
    P18PreparedIconImage *prepared = state.preparedIcons[P18PreparedIconKey(cache, icon, unmasked)];
    if (prepared.icon == icon && prepared.image &&
        P18PreparedIconIsCurrent(prepared, registration) &&
        P18ImagesHaveSameGeometry(prepared.image, source)) {
        return P18KeepPresentedIcon(cache, icon, registration, state, unmasked, prepared.image,
                                    YES);
    }
    // Use the same work identity as normal cache reads and prewarming. A
    // matching view can then join an in-flight unmasked render instead of
    // launching a duplicate whose cold result is the stock artwork.
    NSString *key =
        [NSString stringWithFormat:@"%p/%lu/%@", cache, (unsigned long)epoch, P18SourceKey(icon)];
    if ([icon.applicationBundleID isEqualToString:@"com.apple.mobilecal"]) {
        if (!P18CalendarHasRecipeForSource(source)) {
            P18BindCalendarSource(icon, source);
        }
        return P18CalendarImageForSource(source, state.style, state.tint, key, nil) ?: source;
    }
    if (!P18CanRenderIcon(icon)) {
        return source;
    }
    UIImage *artwork = unmasked ? source : P18CachedOriginal(cache, icon, registration);
    if (!artwork || (!unmasked && !P18ImagesHaveSameGeometry(artwork, source))) {
        return source;
    }
    return [[P18IconRenderingCache sharedCache] imageForArtwork:artwork
                                                           mask:unmasked ? nil : source
                                                     identifier:key
                                                 sourceRevision:revision
                                               bundleIdentifier:icon.applicationBundleID
                                                          style:state.style
                                                      tintColor:state.tint
                                                         traits:state.traits
                                                          ready:NULL
                                                     completion:nil]
               ?: source;
}

static void P18RequestCalendarBinding(SBHIconImageCache *cache, SBIcon *icon, UIImage *source,
                                      P18AppearanceCacheRegistration *registration, BOOL unmasked) {
    NSString *key =
        [NSString stringWithFormat:@"calendar-recipe/%@/%d", P18SourceKey(icon), unmasked];
    NSObject *token = [NSObject new];
    NSUInteger epoch, revision;
    @synchronized(registration) {
        if (registration.pending[key] || registration.pending.count >= 256)
            return;
        registration.pending[key] = token;
        epoch = registration.epoch;
        revision = [[registration.revisions objectForKey:icon] unsignedIntegerValue];
    }
    __weak SBHIconImageCache *weakCache = cache;
    __weak SBIcon *weakIcon = icon;
    dispatch_async(dispatch_get_main_queue(), ^{
        SBHIconImageCache *currentCache = weakCache;
        SBIcon *currentIcon = weakIcon;
        @synchronized(registration) {
            if (registration.pending[key] != token)
                return;
            [registration.pending removeObjectForKey:key];
            if (!currentCache || !currentIcon || registration.epoch != epoch ||
                [[registration.revisions objectForKey:currentIcon] unsignedIntegerValue] !=
                    revision)
                return;
        }
        if (P18Registration(currentCache) == registration &&
            P18BindCalendarSource(currentIcon, source)) {
            P18NotifyIconAppearanceChanged(currentCache, currentIcon);
        }
    });
}

UIImage *P18AppearanceImageForCache(SBHIconImageCache *cache, SBIcon *icon, UIImage *source,
                                    BOOL unmasked) {
    P18AppearanceCacheRegistration *registration = P18Registration(cache);
    P18AppearanceContext *context = registration.context;
    P18AppearanceState *state = context.state;
    if (!state)
        return source;
    // Keep the committed grid images available even after NSCache evicts an
    // output or its inputs, so an unloaded page can draw the current style.
    NSDictionary *prepared = state.preparedIcons;
    if (prepared.count) {
        P18PreparedIconImage *entry = prepared[P18PreparedIconKey(cache, icon, unmasked)];
        if (entry.icon == icon && entry.image && P18PreparedIconIsCurrent(entry, registration) &&
            (!source || P18ImagesHaveSameGeometry(entry.image, source))) {
            return P18KeepPresentedIcon(cache, icon, registration, state, unmasked, entry.image,
                                        YES);
        }
    }
    if (!source)
        return nil;
    if ([icon.applicationBundleID isEqualToString:@"com.apple.mobilecal"]) {
        if (!P18CalendarHasRecipeForSource(source)) {
            if (!NSThread.isMainThread) {
                if (state.style != P18IconImageStyleLight)
                    P18RequestCalendarBinding(cache, icon, source, registration, unmasked);
                return P18KeepPresentedIcon(cache, icon, registration, state, unmasked, source, NO);
            }
            P18BindCalendarSource(icon, source);
        }
        NSUInteger revision;
        @synchronized(registration) {
            revision = [[registration.revisions objectForKey:icon] unsignedIntegerValue];
        }
        NSString *consumer =
            [NSString stringWithFormat:@"calendar/%p/%@/%d", cache, P18SourceKey(icon), unmasked];
        __weak SBHIconImageCache *weakCache = cache;
        __weak SBIcon *weakIcon = icon;
        UIImage *rendered = P18CalendarImageForSource(source, state.style, state.tint, consumer, ^{
            SBHIconImageCache *currentCache = weakCache;
            SBIcon *currentIcon = weakIcon;
            if (!currentCache || !currentIcon || context.state != state ||
                P18Registration(currentCache) != registration)
                return;
            @synchronized(registration) {
                if ([[registration.revisions objectForKey:currentIcon] unsignedIntegerValue] !=
                    revision)
                    return;
            }
            P18NotifyIconAppearanceChanged(currentCache, currentIcon);
        });
        return state.style == P18IconImageStyleLight
                   ? source
                   : P18KeepPresentedIcon(cache, icon, registration, state, unmasked,
                                          rendered ?: source, rendered != nil);
    }
    if (!P18CanRenderIcon(icon))
        return source;
    UIImage *artwork;
    UIImage *mask = nil;
    NSUInteger revision, epoch;
    @synchronized(registration) {
        if (unmasked)
            P18StoreOriginal(registration, icon, source);
        artwork = [registration.originals objectForKey:P18SourceKey(icon)];
        if (!unmasked) {
            NSString *key = P18SourceKey(icon);
            mask = [registration.masks objectForKey:key];
            if (!mask && source.CGImage) {
                mask = source;
                [registration.masks
                    setObject:mask
                       forKey:key
                         cost:CGImageGetBytesPerRow(mask.CGImage) * CGImageGetHeight(mask.CGImage)];
            }
        }
        revision = [[registration.revisions objectForKey:icon] unsignedIntegerValue];
        epoch = registration.epoch;
    }
    if (state.style != P18IconImageStyleLight && !artwork && !unmasked) {
        artwork = P18CachedOriginal(cache, icon, registration);
        if (!artwork)
            artwork = P18ContextCachedOriginal(cache, source, icon, registration, context, revision,
                                               epoch);
    }
    if (state.style == P18IconImageStyleLight)
        return source;
    if (!artwork) {
        // Native image generation has its own producer queue/thread contract.
        // Only our independent preparation and composition run on our queue.
        P18RequestOriginal(cache, icon, registration, NO);
        return P18KeepPresentedIcon(cache, icon, registration, state, unmasked, source, NO);
    }
    return P18RenderAppearance(cache, icon, artwork, mask, registration, state, revision, epoch,
                               unmasked, NO);
}

void P18NativeIconSourceDidChange(SBHIconImageCache *cache, SBIcon *icon) {
    P18AppearanceCacheRegistration *registration = P18Registration(cache);
    if (!registration || !icon)
        return;
    NSCache<NSString *, P18PresentedIcon *> *presented = registration.presented;
    for (P18IconImageStyle style = P18IconImageStyleDark; style <= P18IconImageStyleTinted;
         style++) {
        for (NSUInteger unmasked = 0; unmasked <= 1; unmasked++) {
            NSString *key = P18PresentedIconKey(icon, style, unmasked);
            if ([presented objectForKey:key].cache == cache)
                [presented removeObjectForKey:key];
        }
    }
    @synchronized(registration) {
        NSUInteger revision = [[registration.revisions objectForKey:icon] unsignedIntegerValue];
        [registration.revisions setObject:@(revision + 1) forKey:icon];
        NSString *key = P18SourceKey(icon);
        [registration.originals removeObjectForKey:key];
        [registration.masks removeObjectForKey:key];
        // Native generation can announce the new source before calling our
        // completion. The request will read the current native cache when it
        // finishes, so this update must not discard its completion.
    }
}

void P18NativeIconCacheDidPurge(SBHIconImageCache *cache) {
    P18AppearanceCacheRegistration *registration = P18Registration(cache);
    if (!registration)
        return;
    @synchronized(registration) {
        registration.epoch++;
        [registration.originals removeAllObjects];
        [registration.masks removeAllObjects];
        [registration.revisions removeAllObjects];
        [registration.pending removeAllObjects];
    }
}

static void
P18AddPreparedAppearance(SBHIconImageCache *cache, SBIcon *icon, NSUInteger revision,
                         NSUInteger epoch, BOOL unmasked, P18IconImagePreparation preparation,
                         NSMutableArray<P18IconImagePreparation> *work,
                         NSMutableDictionary<NSString *, P18PreparedIconImage *> *prepared) {
    if (!preparation)
        return;
    P18PreparedIconImage *entry = [P18PreparedIconImage new];
    entry.cache = cache;
    entry.icon = icon;
    entry.registration = P18Registration(cache);
    entry.epoch = epoch;
    entry.revision = revision;
    prepared[P18PreparedIconKey(cache, icon, unmasked)] = entry;
    [work addObject:^UIImage * {
        entry.image = preparation();
        return entry.image;
    }];
}

static void
P18AddAppearancePreparation(SBHIconImageCache *cache, SBIcon *icon, P18AppearanceState *state,
                            UIImage *artwork, BOOL prepareUnmasked,
                            NSMutableArray<P18IconImagePreparation> *work,
                            NSMutableDictionary<NSString *, P18PreparedIconImage *> *prepared) {
    P18AppearanceCacheRegistration *registration = P18Registration(cache);
    NSString *key = P18SourceKey(icon);
    UIImage *mask;
    NSUInteger revision, epoch;
    @synchronized(registration) {
        mask = [registration.masks objectForKey:key];
        revision = [[registration.revisions objectForKey:icon] unsignedIntegerValue];
        epoch = registration.epoch;
    }
    if (!artwork && mask)
        artwork = P18ContextCachedOriginal(cache, mask, icon, registration, registration.context,
                                           revision, epoch);
    P18IconImagePreparation maskedPreparation;
    P18IconImagePreparation unmaskedPreparation;
    if ([icon.applicationBundleID isEqualToString:@"com.apple.mobilecal"]) {
        if (mask && (P18CalendarHasRecipeForSource(mask) || P18BindCalendarSource(icon, mask))) {
            maskedPreparation = ^UIImage * {
                return P18PrepareCalendarAppearance(mask, state.style, state.tint);
            };
        }
        if (prepareUnmasked && artwork &&
            (P18CalendarHasRecipeForSource(artwork) || P18BindCalendarSource(icon, artwork))) {
            unmaskedPreparation = ^UIImage * {
                return P18PrepareCalendarAppearance(artwork, state.style, state.tint);
            };
        }
    } else if (artwork && mask) {
        P18IconRenderingCache *rendering = [P18IconRenderingCache sharedCache];
        maskedPreparation = [rendering preparationForArtwork:artwork
                                                        mask:mask
                                              sourceRevision:revision
                                            bundleIdentifier:icon.applicationBundleID
                                                       style:state.style
                                                   tintColor:state.tint
                                                      traits:state.traits];
        if (prepareUnmasked) {
            unmaskedPreparation = [rendering preparationForArtwork:artwork
                                                              mask:nil
                                                    sourceRevision:revision
                                                  bundleIdentifier:icon.applicationBundleID
                                                             style:state.style
                                                         tintColor:state.tint
                                                            traits:state.traits];
        }
    }
    P18AddPreparedAppearance(cache, icon, revision, epoch, NO, maskedPreparation, work, prepared);
    P18AddPreparedAppearance(cache, icon, revision, epoch, YES, unmaskedPreparation, work,
                             prepared);
}

static NSMapTable<SBHIconImageCache *, NSMutableSet<SBIcon *> *> *
P18VisibleAppearanceTargets(P18AppearanceContext *context) {
    NSMapTable<SBHIconImageCache *, NSMutableSet<SBIcon *> *> *visible =
        [NSMapTable strongToStrongObjectsMapTable];
    for (SBIconView *view in P18VisibleIconViews(context)) {
        if (P18ContextForView(view) != context || !P18IconViewIntersectsWindow(view))
            continue;
        SBIcon *icon = view.icon;
        SBHIconImageCache *cache = view.iconImageCache;
        if (!icon || !cache ||
            (!P18CanRenderIcon(icon) &&
             ![icon.applicationBundleID isEqualToString:@"com.apple.mobilecal"]))
            continue;
        NSMutableSet<SBIcon *> *icons = [visible objectForKey:cache];
        if (!icons) {
            icons = [NSMutableSet set];
            [visible setObject:icons forKey:cache];
        }
        [icons addObject:icon];
    }
    return visible;
}

void P18PrepareAppearanceSources(P18AppearanceContext *context, P18AppearanceState *state,
                                 NSMapTable<SBHIconImageCache *, NSMutableSet<SBIcon *> *> *targets,
                                 NSMutableArray<P18IconImagePreparation> *work,
                                 NSMutableDictionary<NSString *, P18PreparedIconImage *> *prepared,
                                 dispatch_group_t sources) {
    P18AppearanceState *previous = context.state;
    NSDictionary<NSString *, P18PreparedIconImage *> *previousImages;
    if (previous.style == state.style && [previous.traits isEqual:state.traits] &&
        (state.style != P18IconImageStyleTinted || [previous.tint isEqual:state.tint])) {
        previousImages = previous.preparedIcons;
    }
    NSMapTable<SBHIconImageCache *, NSMutableSet<SBIcon *> *> *visibleTargets =
        P18VisibleAppearanceTargets(context);
    for (SBHIconImageCache *cache in targets) {
        NSSet<SBIcon *> *cacheTargets = [targets objectForKey:cache];
        NSSet<SBIcon *> *visible = [visibleTargets objectForKey:cache];
        for (NSUInteger pass = 0; pass < 2; pass++) {
            for (SBIcon *icon in cacheTargets) {
                P18AppearanceCacheRegistration *registration = P18Registration(cache);
                BOOL prepareUnmasked = [visible containsObject:icon];
                if (prepareUnmasked != (pass == 0))
                    continue;
                if (previousImages.count) {
                    NSString *maskedKey = P18PreparedIconKey(cache, icon, NO);
                    NSString *unmaskedKey = P18PreparedIconKey(cache, icon, YES);
                    P18PreparedIconImage *maskedEntry = previousImages[maskedKey];
                    P18PreparedIconImage *unmaskedEntry = previousImages[unmaskedKey];
                    BOOL maskedReady = maskedEntry.icon == icon && maskedEntry.image &&
                                       P18PreparedIconIsCurrent(maskedEntry, registration);
                    BOOL unmaskedReady = unmaskedEntry.icon == icon && unmaskedEntry.image &&
                                         P18PreparedIconIsCurrent(unmaskedEntry, registration);
                    if (maskedReady && (!prepareUnmasked || unmaskedReady)) {
                        prepared[maskedKey] = maskedEntry;
                        if (prepareUnmasked)
                            prepared[unmaskedKey] = unmaskedEntry;
                        continue;
                    }
                }
                UIImage *artwork = P18CachedOriginal(cache, icon, registration);
                BOOL calendar = [icon.applicationBundleID isEqualToString:@"com.apple.mobilecal"];
                BOOL needsArtwork = !artwork && (!calendar || prepareUnmasked);
                BOOL needsMask = ![registration.masks objectForKey:P18SourceKey(icon)];
                if (!needsMask && !needsArtwork) {
                    P18AddAppearancePreparation(cache, icon, state, artwork, prepareUnmasked, work,
                                                prepared);
                    continue;
                }
                dispatch_group_enter(sources);
                P18PrepareNativeIconSources(cache, icon, needsArtwork, needsMask, ^{
                    dispatch_async(dispatch_get_main_queue(), ^{
                        if (context.preparingAppearance == state) {
                            UIImage *original =
                                P18CachedOriginal(cache, icon, P18Registration(cache));
                            P18AddAppearancePreparation(cache, icon, state, original,
                                                        prepareUnmasked, work, prepared);
                        }
                        dispatch_group_leave(sources);
                    });
                });
            }
        }
    }
}

static void P18PrepareModelIcon(P18AppearanceContext *context, SBIcon *icon) {
    if (!context || !icon)
        return;
    SBHIconImageCache *homeCaches[] = {context.manager.iconImageCache, context.root.iconImageCache};
    if (P18CanRenderIcon(icon)) {
        for (NSUInteger index = 0; index < sizeof(homeCaches) / sizeof(homeCaches[0]); index++) {
            SBHIconImageCache *cache = homeCaches[index];
            if (!cache || (index && cache == homeCaches[index - 1]))
                continue;
            P18RegisterCache(cache, context);
            P18AppearanceCacheRegistration *registration = P18Registration(cache);
            P18CachedOriginal(cache, icon, registration);
            P18RequestOriginal(cache, icon, registration, NO);
        }
    }

    if (![icon isKindOfClass:NSClassFromString(@"SBFolderIcon")])
        return;
    SBFolderIconImageCache *folderCaches[] = {context.manager.folderIconImageCache,
                                              context.root.folderIconImageCache};
    for (NSUInteger index = 0; index < sizeof(folderCaches) / sizeof(folderCaches[0]); index++) {
        SBFolderIconImageCache *folderCache = folderCaches[index];
        if (!folderCache || (index && folderCache == folderCaches[index - 1]))
            continue;
        P18PrepareFolderIconChildren((SBFolderIcon *)icon, folderCache, context, homeCaches,
                                     sizeof(homeCaches) / sizeof(homeCaches[0]), NO);
    }
}

void P18PrepareFolderIconChildren(SBFolderIcon *folderIcon, SBFolderIconImageCache *folderCache,
                                  P18AppearanceContext *context,
                                  SBHIconImageCache *const *sourceCaches,
                                  NSUInteger sourceCacheCount, BOOL refresh) {
    SBHIconImageCache *miniCache = folderCache.iconImageCache;
    if (!folderIcon || !miniCache || !context)
        return;
    P18RegisterFolderPreview(folderCache, folderIcon, context);
    P18AppearanceCacheRegistration *miniRegistration = P18Registration(miniCache);
    if (!miniRegistration)
        return;

    for (SBIcon *child in [[folderIcon folder] listAtIndex:0].icons) {
        if (context.state.style == P18IconImageStyleLight || !P18CanRenderIcon(child)) {
            if (refresh)
                P18NotifyIconAppearanceChanged(miniCache, child);
            continue;
        }
        UIImage *original = P18CachedOriginal(miniCache, child, miniRegistration);
        for (NSUInteger index = 0; !original && index < sourceCacheCount; index++) {
            SBHIconImageCache *sourceCache = sourceCaches[index];
            if (!sourceCache || sourceCache == miniCache ||
                (index && sourceCache == sourceCaches[index - 1]))
                continue;
            P18RegisterCache(sourceCache, context);
            original = P18CachedOriginal(sourceCache, child, P18Registration(sourceCache));
        }

        BOOL hasMask;
        @synchronized(miniRegistration) {
            hasMask = [miniRegistration.masks objectForKey:P18SourceKey(child)] != nil;
        }
        if (original && hasMask) {
            @synchronized(miniRegistration) {
                P18StoreOriginal(miniRegistration, child, original);
            }
            P18PrewarmIcon(miniCache, child, miniRegistration, refresh);
        } else {
            // A full-size source alone cannot prepare the native masked
            // rendition; ask the cache for both inputs before prewarming it.
            P18RequestOriginal(miniCache, child, miniRegistration, refresh);
        }
    }
}

void P18PrepareIconAppearances(SBHIconManager *manager) {
    P18AppearanceContext *context = P18ContextForManager(manager);
    for (SBIconView *view in P18VisibleIconViews(context)) {
        if (!P18IconViewIntersectsWindow(view))
            continue;
        SBIcon *icon = [view respondsToSelector:@selector(icon)] ? [(id)view icon] : nil;
        UIView *imageView = [view _iconImageView];
        if ([imageView isKindOfClass:NSClassFromString(@"SBIconImageView")])
            P18PrewarmLiveClockAppearance((SBIconImageView *)imageView, context.state.tint);
        P18AppearanceCacheRegistration *registration = P18Registration(view.iconImageCache);
        if (registration && [icon.applicationBundleID isEqualToString:@"com.apple.mobilecal"]) {
            UIImage *source = P18OriginalIconImage(view.iconImageCache, icon, NO, YES);
            if (source) {
                NSString *key = [NSString stringWithFormat:@"prewarm-calendar/%p/%@",
                                                           view.iconImageCache, P18SourceKey(icon)];
                P18CalendarImageForSource(source, P18IconImageStyleDark, context.state.tint,
                                          [key stringByAppendingString:@"/dark"], nil);
                P18CalendarImageForSource(source, P18IconImageStyleTinted, context.state.tint,
                                          [key stringByAppendingString:@"/tinted"], nil);
            }
        } else if (registration && P18CanRenderIcon(icon)) {
            P18RequestOriginal(view.iconImageCache, icon, registration, NO);
        }
        if ([icon isKindOfClass:NSClassFromString(@"SBFolderIcon")]) {
            SBHIconImageCache *sourceCaches[] = {view.iconImageCache,
                                                 context.manager.iconImageCache};
            P18PrepareFolderIconChildren((SBFolderIcon *)icon, view.folderIconImageCache, context,
                                         sourceCaches,
                                         sizeof(sourceCaches) / sizeof(sourceCaches[0]), NO);
        }
    }
    P18EnumerateHomeScreenLists(context, ^(SBIconListModel *list) {
        for (SBIcon *icon in list.icons)
            P18PrepareModelIcon(context, icon);
    });
}
