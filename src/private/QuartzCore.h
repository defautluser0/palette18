#import <QuartzCore/QuartzCore.h>

@interface CAFilter : NSObject
+ (instancetype)filterWithType:(NSString *)type;
@end

@interface CAMediaTimingFunction (P18TimingFunction)
- (float)_solveForInput:(float)input;
@end
