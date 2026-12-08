#import "SpringBoardHome.h"

#import <stdint.h>

typedef struct {
    uint16_t x0;
    uint16_t x1;
} SBHIconGridSize;

typedef struct {
    SBHIconGridSize x0;
    SBHIconGridSize x1;
    SBHIconGridSize x2;
    SBHIconGridSize x3;
    SBHIconGridSize x4;
} SBHIconGridSizeClassSizes;

// iOS 16 SpringBoardHome POD encoding. x15 is iconSpacing; x16 contains flags.
// The hook checks the runtime encoding's size and alignment before using it.
typedef struct SBIconListLayoutMetricsParameters {
    CGRect x0;
    CGFloat x1;
    UIEdgeInsets x2;
    int64_t x3;
    int64_t x4;
    uint64_t x5;
    uint64_t x6;
    SBHIconGridSizeClassSizes x7;
    uint64_t x8;
    uint64_t x9;
    uint64_t x10;
    uint64_t x11;
    CGSize x12;
    CGSize x13;
    CGFloat x14;
    CGSize x15;
    uint64_t x16;
} SBIconListLayoutMetricsParameters;

// iOS 15.3.1 SpringBoardHome uses a different parameter layout for the same selector.
typedef struct {
    CGRect x0;
    CGFloat x1;
    UIEdgeInsets x2;
    int64_t x3;
    int64_t x4;
    uint64_t x5;
    uint64_t x6;
    SBHIconGridSizeClassSizes x7;
    uint64_t x8;
    uint64_t x9;
    uint64_t x10;
    uint64_t x11;
    SBHIconGridSize x12;
    int64_t x13;
    CGSize x14;
    CGSize x15;
    CGFloat x16;
    CGSize iconSpacing;
    uint64_t flags;
} P18LegacyIconListLayoutMetricsParameters;

@interface SBIconListViewLayoutMetrics : NSObject
@property (nonatomic) CGSize iconSpacing;
@end

@interface SBIconListView (P18LayoutMetricsPrivate)
@property (nonatomic, copy, readonly) NSString *iconLocation;
- (SBIconListViewLayoutMetrics *)layoutMetrics;
+ (SBIconListViewLayoutMetrics *)layoutMetricsForParameters:(const void *)parameters
                                                  listModel:(id)model;
@end
