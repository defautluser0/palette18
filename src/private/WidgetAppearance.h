#import <UIKit/UIKit.h>
#import "ChronoUIServices.h"

@interface CHUISWidgetHostViewController (P18WidgetAppearance)
@property (nonatomic) unsigned long long colorScheme;
@end

typedef struct {
    float m0, m1, m2, m3, m4;
    float m5, m6, m7, m8, m9;
    float m10, m11, m12, m13, m14;
    float m15, m16, m17, m18, m19;
} CAColorMatrix;

@interface NSValue (P18WidgetAppearanceColorMatrix)
+ (instancetype)valueWithCAColorMatrix:(CAColorMatrix)matrix;
@end

@interface CAFilter : NSObject
+ (instancetype)filterWithType:(NSString *)type;
@property (nonatomic, copy) NSString *name;
@end

@interface CALayer (P18WidgetAppearanceFilters)
- (void)sbh_addFilter:(CAFilter *)filter;
- (void)sbh_removeFilterWithName:(NSString *)name;
@end
