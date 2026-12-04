#import <UIKit/UIKit.h>

@interface PBUIWallpaperConfiguration : NSObject
@property (nonatomic, copy) NSData *wallpaperImageHashData;
@end

@interface PBUIWallpaperConfigurationManager : NSObject
@property (nonatomic, readonly) PBUIWallpaperConfiguration *homeScreenWallpaperConfiguration;
@end

@interface PBUIPosterHomeViewController : UIViewController
- (CGFloat)unlockProgress;
- (BOOL)updatePresentation;
@end
