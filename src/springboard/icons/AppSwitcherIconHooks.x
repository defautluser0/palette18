#import "P18IconAppearanceInternal.h"
#import "../../private/SpringBoard.h"
#import <objc/runtime.h>

typedef NSMapTable<SBIcon *, NSHashTable<SBFluidSwitcherSpaceTitleItemController *> *>
    P18SwitcherHeaderConsumers;

static char P18SwitcherHeaderConsumersKey;
static Class P18SwitcherIconControllerClass;

static P18SwitcherHeaderConsumers *P18HeaderConsumers(SBHIconImageCache *cache) {
    return cache ? objc_getAssociatedObject(cache, &P18SwitcherHeaderConsumersKey) : nil;
}

SBHIconImageCache *P18AppSwitcherIconCache(P18AppearanceContext *context) {
    SBIconController *controller = [P18SwitcherIconControllerClass sharedInstanceIfExists];
    if (context.manager && controller.iconManager == context.manager)
        return controller.appSwitcherHeaderIconImageCache;
    return nil;
}

NSArray<SBIcon *> *P18AppSwitcherHeaderIcons(SBHIconImageCache *cache) {
    P18SwitcherHeaderConsumers *consumers = P18HeaderConsumers(cache);
    NSMutableArray<SBIcon *> *icons = [NSMutableArray array];
    for (SBIcon *icon in consumers.keyEnumerator) {
        if ([consumers objectForKey:icon].allObjects.count)
            [icons addObject:icon];
    }
    return icons;
}

void P18AppSwitcherIconDidChange(SBHIconImageCache *cache, SBIcon *icon) {
    if (!NSThread.isMainThread)
        return;
    NSHashTable *controllers = [P18HeaderConsumers(cache) objectForKey:icon];
    // On iOS 16 title items reload in response to SBIcon's observer callback.
    for (SBFluidSwitcherSpaceTitleItemController *controller in controllers.allObjects)
        [controller iconImageDidUpdate:icon];
}

%group AppSwitcherIconAppearance
%hook SBFluidSwitcherSpaceTitleItemController

- (void)_loadIconForDisplayItem:(SBDisplayItem *)displayItem {
    if (NSThread.isMainThread) {
        SBIconController *controller = [P18SwitcherIconControllerClass sharedInstanceIfExists];
        P18AppearanceContext *context = P18ContextForManager(controller.iconManager);
        SBHIconImageCache *cache = P18AppSwitcherIconCache(context);
        SBIcon *icon = cache ? [self _iconForDisplayItem:displayItem] : nil;
        if (icon) {
            P18RegisterCache(cache, context);
            P18SwitcherHeaderConsumers *consumers = P18HeaderConsumers(cache);
            if (!consumers) {
                consumers = [NSMapTable weakToStrongObjectsMapTable];
                objc_setAssociatedObject(cache, &P18SwitcherHeaderConsumersKey, consumers,
                                         OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
            NSHashTable *controllers = [consumers objectForKey:icon];
            if (!controllers) {
                controllers = [NSHashTable weakObjectsHashTable];
                [consumers setObject:controllers forKey:icon];
            }
            [controllers addObject:self];
        }
    }
    %orig;
}

%end
%end

static BOOL P18SwitcherMethodMatches(Method method, const char *encoding) {
    return method && strcmp(method_getTypeEncoding(method), encoding) == 0;
}

void P18InstallAppSwitcherIconHooks(void) {
    Class owner = NSClassFromString(@"SBIconController");
    Class titles = NSClassFromString(@"SBFluidSwitcherSpaceTitleItemController");
    if (!P18SwitcherMethodMatches(
            class_getClassMethod(owner, @selector(sharedInstanceIfExists)), "@16@0:8") ||
        !P18SwitcherMethodMatches(class_getInstanceMethod(owner, @selector(iconManager)),
                                  "@16@0:8") ||
        !P18SwitcherMethodMatches(
            class_getInstanceMethod(owner, @selector(appSwitcherHeaderIconImageCache)),
            "@16@0:8") ||
        !P18SwitcherMethodMatches(class_getInstanceMethod(titles, @selector(_iconForDisplayItem:)),
                                  "@24@0:8@16") ||
        !P18SwitcherMethodMatches(
            class_getInstanceMethod(titles, @selector(_loadIconForDisplayItem:)), "v24@0:8@16") ||
        !P18SwitcherMethodMatches(class_getInstanceMethod(titles, @selector(iconImageDidUpdate:)),
                                  "v24@0:8@16"))
        return;

    P18SwitcherIconControllerClass = owner;
    %init(AppSwitcherIconAppearance, SBFluidSwitcherSpaceTitleItemController = titles);
}
