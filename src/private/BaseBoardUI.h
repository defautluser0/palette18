#import <UIKit/UIKit.h>

@interface BSUICAPackageView : UIView
- (instancetype)initWithURL:(NSURL *)url;
- (BOOL)setState:(NSString *)state animated:(BOOL)animated;
@end
