#import <UIKit/UIKit.h>

@class P18HomeScreenConfiguration, SBIconView;

FOUNDATION_EXPORT void P18ApplyWidgetAppearance(SBIconView *iconView,
                                                P18HomeScreenConfiguration *configuration,
                                                UITraitCollection *traits, BOOL animated);
FOUNDATION_EXPORT void P18ResetWidgetAppearance(SBIconView *iconView);
