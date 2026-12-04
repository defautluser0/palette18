#import <UIKit/UIKit.h>
#import "../../icons/P18IconRenderer.h"
#import "../../icons/P18IconRenderingCache.h"

@class SBIconImageView;

/// Refreshes live system artwork after the resolved Home Screen style changes.
/// Ordinary icons are rendered by the icon cache adapter and need no work here.
FOUNDATION_EXPORT void P18RefreshLiveIconAppearance(SBIconImageView *view, BOOL animated);
FOUNDATION_EXPORT void P18PrewarmLiveClockAppearance(SBIconImageView *view, UIColor *tintColor);
FOUNDATION_EXPORT P18IconImagePreparation P18LiveClockTintPreparation(SBIconImageView *view,
                                                                      UIColor *tintColor);

/// Installed from the tweak constructor. Legacy Clock hooks are enabled only
/// when the target exposes the verified iOS 16 metrics/image-set API.
FOUNDATION_EXPORT void P18InstallLiveIconAppearanceHooks(void);

typedef struct {
    BOOL active;
    P18IconImageStyle style;
    __unsafe_unretained UIColor *tintColor;
} P18ClockAppearanceContext;

FOUNDATION_EXPORT P18ClockAppearanceContext P18PushClockAppearanceContext(SBIconImageView *view);
FOUNDATION_EXPORT void P18PopClockAppearanceContext(P18ClockAppearanceContext previous);
FOUNDATION_EXPORT BOOL P18ClockAppearanceContextIsActive(void);
FOUNDATION_EXPORT P18IconImageStyle P18CurrentClockAppearanceStyle(void);
FOUNDATION_EXPORT UIColor *P18CurrentClockTintColor(void);
FOUNDATION_EXPORT UIImage *P18RenderClockContentsImage(SBIconImageView *view, UIImage *image);
FOUNDATION_EXPORT void P18InvalidateClockArtwork(SBIconImageView *view);
FOUNDATION_EXPORT void P18InvalidateClockRefreshToken(SBIconImageView *view);
FOUNDATION_EXPORT BOOL P18SupportsLegacyClockImageAppearanceHooks(void);
