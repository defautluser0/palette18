#import <UIKit/UIKit.h>

@interface P18WallpaperDimButton : UIButton
@property (nonatomic, readonly, getter=isDimmed) BOOL dimmed;
- (void)setDimmed:(BOOL)dimmed animated:(BOOL)animated;
@end
