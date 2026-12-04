#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

@class SBHWidgetContainerView;
@class SBIconView;
@class SBHWidgetStackViewController;
@class CHSWidgetMetrics;

FOUNDATION_EXPORT void P18UpdateWidgetHostSize(SBHWidgetContainerView *container);
FOUNDATION_EXPORT void P18RefreshStagedWidgetHost(SBIconView *iconView);
FOUNDATION_EXPORT id P18WidgetHostWillRemove(SBHWidgetStackViewController *stack, id dataSource);
FOUNDATION_EXPORT void P18WidgetHostDidRemove(SBHWidgetStackViewController *stack, id dataSource,
                                              id token);
FOUNDATION_EXPORT id P18BeginWidgetMetricsRequest(SBHWidgetStackViewController *stack,
                                                  id dataSource, CGSize requestedSize);
FOUNDATION_EXPORT CHSWidgetMetrics *P18MetricsForPendingWidgetResize(CHSWidgetMetrics *metrics);
FOUNDATION_EXPORT void P18EndWidgetMetricsRequest(id previous);
FOUNDATION_EXPORT void P18CompleteWidgetMetricsRequest(SBHWidgetStackViewController *stack,
                                                       id dataSource);
FOUNDATION_EXPORT void P18InitializeWidgetResizeRequests(void);
FOUNDATION_EXPORT void P18EnableWidgetHostHandoff(void);
