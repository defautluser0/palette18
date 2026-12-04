#import <UIKit/UIKit.h>

typedef struct CHSEdgeInsets {
    double top;
    double leading;
    double bottom;
    double trailing;
} CHSEdgeInsets;

@interface CHSWidgetMetrics : NSObject
@property (nonatomic, readonly) CGSize size;
@property (nonatomic, readonly) double cornerRadius;
@property (nonatomic, readonly) double scaleFactor;
@property (nonatomic, readonly) long long fontStyle;
@property (nonatomic, readonly) CHSEdgeInsets safeAreaInsets;
- (instancetype)initWithSize:(CGSize)size
                cornerRadius:(double)cornerRadius
                 scaleFactor:(double)scaleFactor
                   fontStyle:(long long)fontStyle
              safeAreaInsets:(CHSEdgeInsets)safeAreaInsets;
@end

@interface CHUISMutableWidgetSceneSettings : NSObject
@property (nonatomic, copy) CHSWidgetMetrics *metrics;
@end

@interface CHUISWidgetHostViewController : UIViewController
@property (nonatomic) BOOL metricsDefineSize;
@property (nonatomic, readonly) CHSWidgetMetrics *metrics;
- (void)willModifySceneSettings:(CHUISMutableWidgetSceneSettings *)settings;
- (void)ensureContentWithTimeout:(NSTimeInterval)timeout
                      completion:(void (^)(NSError *error))completion;
@end

@interface CHUISWidgetHostViewControllerView : UIView
@property (nonatomic, weak, readonly) UIViewController *parentController;
@end

@interface SBHWidgetMetricsProvider : NSObject
- (CHSWidgetMetrics *)systemMetricsForWidget:(id)widget;
@end
