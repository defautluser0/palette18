#import <UIKit/UIKit.h>

@class P18CustomizationViewController;
@class P18HomeScreenConfiguration;
@class P18HomeScreenTint;
typedef NS_ENUM(NSInteger, P18HomeScreenStyle);

@protocol P18CustomizationViewControllerDelegate <NSObject>
- (void)customizationViewControllerDidToggleWallpaperDimming:
    (P18CustomizationViewController *)controller;
- (void)customizationViewControllerDidDismiss:(P18CustomizationViewController *)controller;
- (void)customizationViewController:(P18CustomizationViewController *)controller
                didSelectLargeIcons:(BOOL)largeIcons;
- (void)customizationViewController:(P18CustomizationViewController *)controller
                     didSelectStyle:(P18HomeScreenStyle)style;
- (void)customizationViewController:(P18CustomizationViewController *)controller
                      didChangeTint:(P18HomeScreenTint *)tint
                interactionFinished:(BOOL)finished;
- (void)customizationViewControllerDidRequestTintSampler:
    (P18CustomizationViewController *)controller;
@end

@interface P18CustomizationViewController : UIViewController
@property (nonatomic, weak) id<P18CustomizationViewControllerDelegate> delegate;
@property (nonatomic, strong, readonly) P18HomeScreenConfiguration *configuration;
- (instancetype)initWithConfiguration:(P18HomeScreenConfiguration *)configuration
                             iconSize:(CGSize)iconSize;
- (void)updateConfiguration:(P18HomeScreenConfiguration *)configuration;
- (void)updateIconSize:(CGSize)iconSize
           iconSpacing:(CGSize)iconSpacing
          layoutInsets:(UIEdgeInsets)layoutInsets;
- (CGFloat)desiredDetent;
- (void)invalidateCustomDetentsAnimated:(BOOL)animated;
@end
