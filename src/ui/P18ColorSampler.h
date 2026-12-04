#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

typedef void (^P18ColorSamplerCompletion)(UIColor *_Nullable color);

/// Presents the system eyedropper over SpringBoard. A nil result means the user cancelled.
@interface P18ColorSampler : NSObject

+ (nullable instancetype)presentFromViewController:(UIViewController *)viewController
                                        completion:(P18ColorSamplerCompletion)completion;
- (void)dismiss;

@end

NS_ASSUME_NONNULL_END
