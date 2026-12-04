#import <Foundation/Foundation.h>

@interface BSPlatform : NSObject
+ (instancetype)sharedInstance;
@property (nonatomic, readonly) int deviceClass;
@property (nonatomic, readonly) NSInteger homeButtonType;
@end
