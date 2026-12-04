#import <Foundation/Foundation.h>

@class SBHIconManager, SBRootFolderController, UIWindowScene;
@class P18HomeScreenConfiguration;

@interface P18CustomizationController : NSObject
@property (nonatomic, readonly) P18HomeScreenConfiguration *configuration;
@property (nonatomic, readonly, getter=isWallpaperDimmed) BOOL wallpaperDimmed;
+ (instancetype)controllerForIconManager:(SBHIconManager *)manager;
+ (instancetype)controllerForRootFolderController:(SBRootFolderController *)controller;
+ (instancetype)controllerForWindowScene:(UIWindowScene *)scene;
+ (void)wallpaperDidChange;
+ (BOOL)usesLargeIcons;
- (void)attachToRootFolderController:(SBRootFolderController *)controller;
- (void)systemAppearanceDidChangeForRootFolderController:(SBRootFolderController *)controller;
- (void)presentCustomization;
@end
