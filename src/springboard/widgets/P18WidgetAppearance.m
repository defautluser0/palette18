#import "P18WidgetAppearance.h"
#import "../../customization/P18HomeScreenConfiguration.h"
#import "../../customization/P18TweakPreferences.h"
#import "../../private/SpringBoardHome.h"
#import "../../private/WidgetAppearance.h"

#import <objc/message.h>
#import <objc/runtime.h>

static const void *P18WidgetAppearanceStateKey = &P18WidgetAppearanceStateKey;
static const void *P18WidgetHostAppearanceStateKey = &P18WidgetHostAppearanceStateKey;
static const void *P18WidgetLayerAppearanceStateKey = &P18WidgetLayerAppearanceStateKey;
static NSString *const P18WidgetTintFilterName = @"P18WidgetTint.appearance";

static NSHashTable<SBIconView *> *P18WidgetTintViews(void) {
    static NSHashTable<SBIconView *> *views;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        views = [NSHashTable weakObjectsHashTable];
    });
    return views;
}

@interface P18WidgetHostAppearanceState : NSObject
@property (nonatomic, strong) NSHashTable<SBIconView *> *owners;
@property (nonatomic) unsigned long long originalColorScheme;
@property (nonatomic) unsigned long long appliedColorScheme;
@property (nonatomic) BOOL hasAppliedColorScheme;
@end

@implementation P18WidgetHostAppearanceState
- (instancetype)init {
    if ((self = [super init])) {
        _owners = [NSHashTable weakObjectsHashTable];
    }
    return self;
}
@end

@interface P18WidgetLayerAppearanceState : NSObject
@property (nonatomic, weak) CALayer *layer;
@property (nonatomic, strong) NSHashTable<SBIconView *> *owners;
@property (nonatomic, copy) NSString *filterName;
@property (nonatomic, strong) NSValue *filterMatrix;
@end

@implementation P18WidgetLayerAppearanceState
- (instancetype)init {
    if ((self = [super init])) {
        _owners = [NSHashTable weakObjectsHashTable];
    }
    return self;
}
@end

@interface P18WidgetAppearanceState : NSObject
@property (nonatomic, strong) NSHashTable<CHUISWidgetHostViewController *> *hosts;
@property (nonatomic, strong) NSHashTable<CALayer *> *layers;
@property (nonatomic, strong) P18HomeScreenConfiguration *configuration;
@property (nonatomic, strong) UITraitCollection *traits;
@property (nonatomic) BOOL tintEnabled;
@end

@implementation P18WidgetAppearanceState
- (instancetype)init {
    if ((self = [super init])) {
        _hosts = [NSHashTable weakObjectsHashTable];
        _layers = [NSHashTable weakObjectsHashTable];
    }
    return self;
}
@end

static P18WidgetAppearanceState *P18State(SBIconView *iconView, BOOL create) {
    P18WidgetAppearanceState *state =
        objc_getAssociatedObject(iconView, P18WidgetAppearanceStateKey);
    if (!state && create) {
        state = [P18WidgetAppearanceState new];
        objc_setAssociatedObject(iconView, P18WidgetAppearanceStateKey, state,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return state;
}

static void P18ObserveWidgetTintChanges(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        P18ObserveWidgetTintPreference(^{
            dispatch_async(dispatch_get_main_queue(), ^{
                for (SBIconView *iconView in P18WidgetTintViews().allObjects) {
                    P18WidgetAppearanceState *state = P18State(iconView, NO);
                    if (state.configuration)
                        P18ApplyWidgetAppearance(iconView, state.configuration, state.traits, NO);
                }
            });
        });
    });
}

static id P18OptionalObject(id object, SEL selector) {
    if (!object || ![object respondsToSelector:selector])
        return nil;
    return ((id (*)(id, SEL))objc_msgSend)(object, selector);
}

static CHUISWidgetHostViewController *P18HostForWidgetHostView(UIView *view) {
    if (!view)
        return nil;
    Class hostViewClass = NSClassFromString(@"CHUISWidgetHostViewControllerView");
    if (!hostViewClass || ![view isKindOfClass:hostViewClass])
        return nil;
    id controller = P18OptionalObject(view, NSSelectorFromString(@"parentController"));
    Class hostClass = NSClassFromString(@"CHUISWidgetHostViewController");
    return hostClass && [controller isKindOfClass:hostClass] ? controller : nil;
}

static void P18CollectHosts(UIView *view, NSMutableArray<CHUISWidgetHostViewController *> *hosts) {
    CHUISWidgetHostViewController *host = P18HostForWidgetHostView(view);
    if (host && ![hosts containsObject:host])
        [hosts addObject:host];
    for (UIView *child in view.subviews)
        P18CollectHosts(child, hosts);
}

static CALayer *P18LegacyFilterLayer(SBIconView *iconView, UIViewController *host) {
    UIViewController *controller = host;
    while (controller && controller.viewIfLoaded && controller.viewIfLoaded != iconView) {
        if ([controller isKindOfClass:NSClassFromString(@"SBHWidgetContainerViewController")]) {
            UIView *container =
                P18OptionalObject(controller, NSSelectorFromString(@"widgetContainerView"));
            UIView *widgetRoot =
                container ? P18OptionalObject(container, NSSelectorFromString(@"widgetView")) : nil;
            if (widgetRoot)
                return widgetRoot.layer;
        }
        controller = controller.parentViewController;
    }

    // Some widget stacks host directly in the icon subtree. Apply the filter to the
    // nearest SBHWidgetContainerView.widgetView, never to an individual content layer.
    UIView *hostView = host.viewIfLoaded;
    UIView *cursor = hostView;
    Class containerClass = NSClassFromString(@"SBHWidgetContainerView");
    while (cursor && cursor != iconView) {
        if (containerClass && [cursor isKindOfClass:containerClass]) {
            UIView *widgetRoot = P18OptionalObject(cursor, NSSelectorFromString(@"widgetView"));
            if (widgetRoot)
                return widgetRoot.layer;
        }
        cursor = cursor.superview;
    }
    return nil;
}

static P18WidgetHostAppearanceState *P18HostState(CHUISWidgetHostViewController *host,
                                                  BOOL create) {
    P18WidgetHostAppearanceState *hostState =
        objc_getAssociatedObject(host, P18WidgetHostAppearanceStateKey);
    if (!hostState && create) {
        hostState = [P18WidgetHostAppearanceState new];
        hostState.originalColorScheme = host.colorScheme;
        objc_setAssociatedObject(host, P18WidgetHostAppearanceStateKey, hostState,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return hostState;
}

static P18WidgetLayerAppearanceState *P18LayerState(CALayer *layer, BOOL create) {
    P18WidgetLayerAppearanceState *layerState =
        objc_getAssociatedObject(layer, P18WidgetLayerAppearanceStateKey);
    if (!layerState && create) {
        layerState = [P18WidgetLayerAppearanceState new];
        layerState.layer = layer;
        objc_setAssociatedObject(layer, P18WidgetLayerAppearanceStateKey, layerState,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return layerState;
}

static NSArray *P18LayerFilters(CALayer *layer) {
    SEL getter = NSSelectorFromString(@"filters");
    if (![layer respondsToSelector:getter])
        return nil;
    return ((id (*)(id, SEL))objc_msgSend)(layer, getter);
}

static BOOL P18SetLayerFilters(CALayer *layer, NSArray *filters) {
    SEL setter = NSSelectorFromString(@"setFilters:");
    if (![layer respondsToSelector:setter])
        return NO;
    ((void (*)(id, SEL, id))objc_msgSend)(layer, setter, filters);
    return YES;
}

static BOOL P18IsOwnedFilter(CAFilter *filter) {
    return [filter.name hasPrefix:@"P18WidgetTint."];
}

// Keep at most one Palette18 filter on the exact widget content layer. The
// association normally owns its name; this also recovers a layer left behind
// by an icon view whose weak host-keyed state disappeared during reparenting.
static BOOL P18ReconcileOwnedFilters(CALayer *layer) {
    NSArray<CAFilter *> *filters = P18LayerFilters(layer);
    if (!filters)
        return NO;

    NSUInteger keepIndex = NSNotFound;
    keepIndex = [filters indexOfObjectPassingTest:^BOOL(CAFilter *filter, __unused NSUInteger index,
                                                        __unused BOOL *stop) {
        return P18IsOwnedFilter(filter);
    }];

    NSMutableArray<CAFilter *> *reconciled = [NSMutableArray arrayWithCapacity:filters.count];
    for (NSUInteger index = 0; index < filters.count; index++) {
        CAFilter *filter = filters[index];
        if (!P18IsOwnedFilter(filter)) {
            [reconciled addObject:filter];
        } else if (index == keepIndex) {
            filter.name = P18WidgetTintFilterName;
            [reconciled addObject:filter];
        }
    }
    if (reconciled.count != filters.count)
        P18SetLayerFilters(layer, reconciled.count ? reconciled : nil);
    return keepIndex != NSNotFound;
}

static void P18RemoveOwnedFilter(P18WidgetLayerAppearanceState *state) {
    CALayer *layer = state.layer;
    if (layer) {
        NSArray<CAFilter *> *filters = P18LayerFilters(layer);
        if (filters) {
            NSMutableArray<CAFilter *> *remaining =
                [NSMutableArray arrayWithCapacity:filters.count];
            for (CAFilter *filter in filters) {
                if (!P18IsOwnedFilter(filter))
                    [remaining addObject:filter];
            }
            if (remaining.count != filters.count)
                P18SetLayerFilters(layer, remaining.count ? remaining : nil);
        } else if (state.filterName.length &&
                   [layer respondsToSelector:@selector(sbh_removeFilterWithName:)]) {
            [layer sbh_removeFilterWithName:state.filterName];
        }
    }
    state.filterName = nil;
    state.filterMatrix = nil;
}

static CAColorMatrix P18LegacyWidgetTintMatrix(UIColor *color) {
    CGFloat red = 1.0, green = 1.0, blue = 1.0;
    if (![color getRed:&red green:&green blue:&blue alpha:NULL]) {
        CGFloat white = 1.0;
        if ([color getWhite:&white alpha:NULL])
            red = green = blue = white;
    }

    // SpringBoard's legacy widget filter multiplies the rendered RGB channels
    // and leaves the rendered alpha unchanged.
    CAColorMatrix matrix = {0};
    float *values = (float *)&matrix;
    values[0] = (float)red;
    values[6] = (float)green;
    values[12] = (float)blue;
    values[18] = 1.0f;
    return matrix;
}

static void P18ApplyLegacyTint(P18WidgetLayerAppearanceState *state, CALayer *layer,
                               UIColor *tint) {
    if (!layer)
        return;
    CAColorMatrix matrix = P18LegacyWidgetTintMatrix(tint);
    SEL matrixValueSelector = @selector(valueWithCAColorMatrix:);
    if (![NSValue respondsToSelector:matrixValueSelector])
        return;
    NSValue *boxedMatrix = [NSValue valueWithCAColorMatrix:matrix];
    BOOL hasExistingFilter = P18ReconcileOwnedFilters(layer);
    if ([state.filterMatrix isEqual:boxedMatrix] && state.filterName.length && hasExistingFilter)
        return;

    Class filterClass = NSClassFromString(@"CAFilter");
    SEL filterSelector = @selector(filterWithType:);
    if (![filterClass respondsToSelector:filterSelector])
        return;
    id (*makeFilter)(id, SEL, id) = (void *)objc_msgSend;
    CAFilter *filter = makeFilter(filterClass, filterSelector, @"colorMatrix");
    if (!filter)
        return;

    filter.name = P18WidgetTintFilterName;
    [filter setValue:boxedMatrix forKey:@"inputColorMatrix"];

    // SpringBoard replaces the installed filter when the tint changes so
    // Core Animation receives the new matrix in the layer transaction.
    P18RemoveOwnedFilter(state);
    if ([layer respondsToSelector:@selector(sbh_addFilter:)]) {
        [layer sbh_addFilter:filter];
    } else {
        NSArray *filters = P18LayerFilters(layer) ?: @[];
        if (!P18SetLayerFilters(layer, [filters arrayByAddingObject:filter]))
            return;
    }
    state.filterName = P18WidgetTintFilterName;
    state.filterMatrix = boxedMatrix;
    P18ReconcileOwnedFilters(layer);
}

static void P18SetColorScheme(P18WidgetHostAppearanceState *state,
                              CHUISWidgetHostViewController *host, unsigned long long scheme) {
    if (state.hasAppliedColorScheme && host.colorScheme != state.appliedColorScheme)
        return;
    if (host.colorScheme != scheme)
        host.colorScheme = scheme;
    state.appliedColorScheme = scheme;
    state.hasAppliedColorScheme = YES;
}

static void P18RestoreHostState(CHUISWidgetHostViewController *host,
                                P18WidgetHostAppearanceState *state) {
    if (state.hasAppliedColorScheme && host.colorScheme == state.appliedColorScheme)
        host.colorScheme = state.originalColorScheme;
    if (objc_getAssociatedObject(host, P18WidgetHostAppearanceStateKey) == state)
        objc_setAssociatedObject(host, P18WidgetHostAppearanceStateKey, nil,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static void P18RestoreLayerState(P18WidgetLayerAppearanceState *state) {
    P18RemoveOwnedFilter(state);
    CALayer *layer = state.layer;
    if (layer && objc_getAssociatedObject(layer, P18WidgetLayerAppearanceStateKey) == state) {
        objc_setAssociatedObject(layer, P18WidgetLayerAppearanceStateKey, nil,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

static void P18ReleaseHost(CHUISWidgetHostViewController *host, SBIconView *iconView) {
    P18WidgetHostAppearanceState *state = P18HostState(host, NO);
    if (!state)
        return;
    [state.owners removeObject:iconView];
    if (state.owners.allObjects.count != 0)
        return;

    // prepareForReuse can run between removing and reattaching a shared widget
    // host during a page-management transition. Let that hierarchy transaction
    // finish before restoring the shared host's original scheme.
    __weak CHUISWidgetHostViewController *weakHost = host;
    dispatch_async(dispatch_get_main_queue(), ^{
        CHUISWidgetHostViewController *currentHost = weakHost;
        P18WidgetHostAppearanceState *currentState = P18HostState(currentHost, NO);
        if (currentState == state && currentState.owners.allObjects.count == 0)
            P18RestoreHostState(currentHost, currentState);
    });
}

static void P18ReleaseLayer(CALayer *layer, SBIconView *iconView) {
    P18WidgetLayerAppearanceState *state = P18LayerState(layer, NO);
    if (!state)
        return;
    [state.owners removeObject:iconView];
    if (state.owners.allObjects.count != 0)
        return;

    __weak CALayer *weakLayer = layer;
    dispatch_async(dispatch_get_main_queue(), ^{
        CALayer *currentLayer = weakLayer;
        P18WidgetLayerAppearanceState *currentState = P18LayerState(currentLayer, NO);
        if (currentState == state && currentState.owners.allObjects.count == 0)
            P18RestoreLayerState(currentState);
    });
}

void P18ApplyWidgetAppearance(SBIconView *iconView, P18HomeScreenConfiguration *configuration,
                              UITraitCollection *traits, BOOL animated) {
    if (!iconView)
        return;
    if (!configuration) {
        P18ResetWidgetAppearance(iconView);
        return;
    }

    NSMutableArray<CHUISWidgetHostViewController *> *hosts = [NSMutableArray array];
    P18CollectHosts(iconView, hosts);
    P18WidgetAppearanceState *state = P18State(iconView, NO);
    if (!state && hosts.count == 0)
        return;
    if (!state)
        state = P18State(iconView, YES);
    state.configuration = configuration;
    state.traits = traits ?: iconView.traitCollection;
    state.tintEnabled = P18WidgetTintIsEnabled();
    [P18WidgetTintViews() addObject:iconView];
    P18ObserveWidgetTintChanges();
    NSHashTable<CHUISWidgetHostViewController *> *activeHosts =
        [NSHashTable hashTableWithOptions:NSPointerFunctionsStrongMemory |
                                          NSPointerFunctionsObjectPointerPersonality];
    NSHashTable<CALayer *> *activeLayers =
        [NSHashTable hashTableWithOptions:NSPointerFunctionsStrongMemory |
                                          NSPointerFunctionsObjectPointerPersonality];
    for (CHUISWidgetHostViewController *host in hosts) {
        [activeHosts addObject:host];
        CALayer *layer = P18LegacyFilterLayer(iconView, host);
        if (layer)
            [activeLayers addObject:layer];
    }
    for (CHUISWidgetHostViewController *oldHost in state.hosts.allObjects) {
        if (![activeHosts containsObject:oldHost]) {
            P18ReleaseHost(oldHost, iconView);
            [state.hosts removeObject:oldHost];
        }
    }
    for (CALayer *oldLayer in state.layers.allObjects) {
        if (![activeLayers containsObject:oldLayer]) {
            P18ReleaseLayer(oldLayer, iconView);
            [state.layers removeObject:oldLayer];
        }
    }

    UIUserInterfaceStyle resolvedStyle = (traits ?: iconView.traitCollection).userInterfaceStyle;
    if (resolvedStyle == UIUserInterfaceStyleUnspecified)
        resolvedStyle = UIUserInterfaceStyleLight;
    unsigned long long targetScheme = resolvedStyle == UIUserInterfaceStyleDark ? 2 : 1;
    switch (configuration.style) {
    case P18HomeScreenStyleDark:
        targetScheme = 2;
        break;
    case P18HomeScreenStyleTinted:
        if (state.tintEnabled)
            targetScheme = 2;
        break;
    case P18HomeScreenStyleLight:
        targetScheme = 1;
        break;
    default:
        break;
    }

    [CATransaction begin];
    [CATransaction setDisableActions:!animated];
    for (CHUISWidgetHostViewController *host in hosts) {
        P18WidgetHostAppearanceState *hostState = P18HostState(host, YES);
        [hostState.owners addObject:iconView];
        [state.hosts addObject:host];
        P18SetColorScheme(hostState, host, targetScheme);
    }

    for (CALayer *layer in activeLayers.allObjects) {
        P18WidgetLayerAppearanceState *layerState = P18LayerState(layer, YES);
        [layerState.owners addObject:iconView];
        [state.layers addObject:layer];
        if (configuration.style == P18HomeScreenStyleTinted && state.tintEnabled)
            P18ApplyLegacyTint(layerState, layer, configuration.tintColor);
        else
            P18RemoveOwnedFilter(layerState);
    }
    [CATransaction commit];

    if (hosts.count == 0) {
        [P18WidgetTintViews() removeObject:iconView];
        objc_setAssociatedObject(iconView, P18WidgetAppearanceStateKey, nil,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

void P18ResetWidgetAppearance(SBIconView *iconView) {
    if (!iconView)
        return;
    P18WidgetAppearanceState *state = P18State(iconView, NO);
    if (!state)
        return;
    for (CHUISWidgetHostViewController *host in state.hosts.allObjects)
        P18ReleaseHost(host, iconView);
    for (CALayer *layer in state.layers.allObjects)
        P18ReleaseLayer(layer, iconView);
    [P18WidgetTintViews() removeObject:iconView];
    objc_setAssociatedObject(iconView, P18WidgetAppearanceStateKey, nil,
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
