#import <UIKit/UIKit.h>

@class PBUIWallpaperConfigurationManager;
@class SBDisplayItem, SBHIconImageCache, SBHIconManager, SBIcon;

@interface SBIconController : NSObject
+ (instancetype)sharedInstanceIfExists;
@property (nonatomic, readonly) SBHIconManager *iconManager;
@property (nonatomic, readonly) SBHIconImageCache *appSwitcherHeaderIconImageCache;
@end

@interface SBFluidSwitcherSpaceTitleItemController : NSObject
- (SBIcon *)_iconForDisplayItem:(SBDisplayItem *)displayItem;
- (void)_loadIconForDisplayItem:(SBDisplayItem *)displayItem;
- (void)iconImageDidUpdate:(SBIcon *)icon;
@end

@interface SBWallpaperController : NSObject
+ (instancetype)sharedInstance;
@property (nonatomic, readonly) PBUIWallpaperConfigurationManager *wallpaperConfigurationManager;
@property (nonatomic) long long activeVariant;
- (UIView *)_wallpaperViewForVariant:(long long)variant;
- (void)_updateForLockScreenPosterConfiguration:(id)lockConfiguration
                  homeScreenPosterConfiguration:(id)homeConfiguration;
- (void)setActiveVariant:(long long)variant
    withOutAnimationFactory:(id)outFactory
         inAnimationFactory:(id)inFactory
                 completion:(id)completion;
@end

@interface PRSPosterConfiguration : NSObject
- (NSUUID *)serverUUID;
@end
