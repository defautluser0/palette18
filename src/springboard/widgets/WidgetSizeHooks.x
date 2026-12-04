#import "P18WidgetSize.h"
#import "P18WidgetSizeTransition.h"
#import "../P18Hooks.h"
#import "../../private/ChronoUIServices.h"
#import "../../private/SpringBoardHome.h"

#import <objc/runtime.h>

%group WidgetSize

%hook SBHWidgetContainerView

- (void)layoutSubviews {
    %orig;
    P18UpdateWidgetHostSize(self);
}

%end

%hook SBIconView

- (void)prepareForReuse {
    [P18WidgetSizeTransition cancelForIconView:self];
    %orig;
}

%end

%end

%group WidgetHostHandoff

%hook SBHWidgetStackViewController

- (void)_removeWidget:(id)dataSource animated:(BOOL)animated {
    id token = P18WidgetHostWillRemove(self, dataSource);
    %orig;
    P18WidgetHostDidRemove(self, dataSource, token);
}

- (BOOL)_createViewControllerForWidgetIfNecessary:(id)dataSource usingSize:(CGSize)size {
    id previousRequest = P18BeginWidgetMetricsRequest(self, dataSource, size);
    BOOL created = NO;
    @try {
        created = %orig;
    } @finally {
        P18EndWidgetMetricsRequest(previousRequest);
    }
    P18CompleteWidgetMetricsRequest(self, dataSource);
    return created;
}

%end

%hook SBHWidgetMetricsProvider

- (CHSWidgetMetrics *)systemMetricsForWidget:(id)widget {
    return P18MetricsForPendingWidgetResize(%orig);
}

%end

%end

%group WidgetDeactivationSnapshot
%hook SBHWidgetContainerViewController

- (void)multiplexingViewControllerWillDeactivate:(UIViewController *)controller {
    %orig;
    SBHWidgetContainerViewController *container = self;
    UIViewController *parent = container.parentViewController;
    if (![parent isKindOfClass:NSClassFromString(@"SBHWidgetStackViewController")] ||
        ![[(SBHWidgetStackViewController *)parent delegate] isKindOfClass:NSClassFromString(@"SBHIconManager")]) {
        return;
    }
    UIView *view = container.viewIfLoaded;
    UIView *snapshot = container.deactivationSnapshotView;
    if (view && snapshot.superview == view) {
        // iOS 18 keeps the native snapshot fitted to the inactive container.
        snapshot.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    }
}

%end
%end

void P18InstallWidgetSizeHooks(void) {
    P18InitializeWidgetResizeRequests();
    Class container = NSClassFromString(@"SBHWidgetContainerView");
    Class iconView = NSClassFromString(@"SBIconView");
    Class list = NSClassFromString(@"SBIconListView");
    if (!class_getInstanceMethod(container, @selector(layoutSubviews)) ||
        !class_getInstanceMethod(container, @selector(widgetView)) ||
        !class_getInstanceMethod(iconView, @selector(location)) ||
        !class_getInstanceMethod(iconView, @selector(icon)) ||
        !class_getInstanceMethod(iconView, @selector(currentImageView)) ||
        !class_getInstanceMethod(iconView, @selector(prepareForReuse)) ||
        !class_getInstanceMethod(iconView, @selector(listLayoutProvider)) ||
        !class_getInstanceMethod(list, @selector(layoutProvider))) {
        NSLog(@"Palette18: widget resize hooks unavailable");
        return;
    }
    %init(WidgetSize, SBHWidgetContainerView = container,
          SBIconView = iconView);

    Class stack = NSClassFromString(@"SBHWidgetStackViewController");
    Class containerController = NSClassFromString(@"SBHWidgetContainerViewController");
    Method delegate = class_getInstanceMethod(stack, @selector(delegate));
    Method snapshot = class_getInstanceMethod(containerController, @selector(deactivationSnapshotView));
    Method deactivate = class_getInstanceMethod(containerController, @selector(multiplexingViewControllerWillDeactivate:));
    if (delegate && strcmp(method_getTypeEncoding(delegate), "@16@0:8") == 0 &&
        snapshot && strcmp(method_getTypeEncoding(snapshot), "@16@0:8") == 0 &&
        deactivate && strcmp(method_getTypeEncoding(deactivate), "v24@0:8@16") == 0) {
        %init(WidgetDeactivationSnapshot, SBHWidgetContainerViewController = containerController);
    }
    Class metricsProvider = NSClassFromString(@"SBHWidgetMetricsProvider");
    Class multiplexing = NSClassFromString(@"SBHMultiplexingManager");
    Method remove = class_getInstanceMethod(stack, @selector(_removeWidget:animated:));
    Method create = class_getInstanceMethod(
        stack, @selector(_createViewControllerForWidgetIfNecessary:usingSize:));
    Method metrics = class_getInstanceMethod(metricsProvider, @selector(systemMetricsForWidget:));
    Method active = class_getInstanceMethod(
        multiplexing, @selector(activeMultiplexingViewControllerForIdentifier:));
    Method discard = class_getInstanceMethod(
        multiplexing, @selector(discardCachedRecentViewControllersForIdentifier:));
    if (remove && strcmp(method_getTypeEncoding(remove), "v28@0:8@16B24") == 0 && create &&
        strcmp(method_getTypeEncoding(create), "B40@0:8@16{CGSize=dd}24") == 0 && metrics &&
        strcmp(method_getTypeEncoding(metrics), "@24@0:8@16") == 0 && active &&
        strcmp(method_getTypeEncoding(active), "@24@0:8@16") == 0 && discard &&
        strcmp(method_getTypeEncoding(discard), "v24@0:8@16") == 0) {
        %init(WidgetHostHandoff, SBHWidgetStackViewController = stack,
              SBHWidgetMetricsProvider = metricsProvider);
        P18EnableWidgetHostHandoff();
    } else {
        NSLog(@"Palette18: native same-ID widget host refresh unavailable");
    }
}
