#import <UIKit/UIKit.h>

@interface BSUICAPackageView : UIView
- (instancetype)initWithURL:(NSURL *)url;
- (instancetype)initWithPackageName:(NSString *)name inBundle:(NSBundle *)bundle;
- (BOOL)setState:(NSString *)state animated:(BOOL)animated;
@end

static inline BSUICAPackageView *P18CreateCAPackageView(NSBundle *bundle, NSString *name) {
    NSURL *url = [bundle URLForResource:name withExtension:@"ca"];
    if (!url) {
        return nil;
    }
    Class viewClass = NSClassFromString(@"BSUICAPackageView");
    if ([viewClass instancesRespondToSelector:@selector(initWithURL:)]) {
        return [[viewClass alloc] initWithURL:url];
    }
    if ([viewClass instancesRespondToSelector:@selector(initWithPackageName:inBundle:)]) {
        return [[viewClass alloc] initWithPackageName:name inBundle:bundle];
    }
    return nil;
}
