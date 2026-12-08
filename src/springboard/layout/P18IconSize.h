#import <Foundation/Foundation.h>
#import <CoreGraphics/CGGeometry.h>

@class SBHIconManager, SBHDefaultIconListLayoutProvider, SBIconListGridLayout;
@class SBIconListView, SBIconView;
@class UIView;

FOUNDATION_EXPORT void P18ApplyIconSize(SBHIconManager *manager, BOOL largeIcons, BOOL animated);
FOUNDATION_EXPORT BOOL P18IconSizeNeedsUpdate(SBHIconManager *manager, BOOL largeIcons);
FOUNDATION_EXPORT BOOL P18IsUpdatingIconSize(SBHIconManager *manager);
FOUNDATION_EXPORT BOOL P18UpdatesIconSizeInPlace(SBHIconManager *manager);
FOUNDATION_EXPORT void P18UpdateIconSizeControllers(SBHIconManager *manager);
FOUNDATION_EXPORT unsigned long long P18LayoutOptionsForIconSize(SBHIconManager *manager,
                                                                 unsigned long long nativeOptions);
FOUNDATION_EXPORT SBIconListGridLayout *
P18LayoutByApplyingIconSize(SBHDefaultIconListLayoutProvider *provider,
                            SBIconListGridLayout *layout, NSString *location);
FOUNDATION_EXPORT BOOL P18PreservesIconViews(SBIconListView *list);
FOUNDATION_EXPORT BOOL P18IconViewHidesLabel(SBIconView *view);
FOUNDATION_EXPORT UIView *P18IconLabelAccessoryView(SBIconView *view);
FOUNDATION_EXPORT CGSize P18SmallIconSize(SBHIconManager *manager);
