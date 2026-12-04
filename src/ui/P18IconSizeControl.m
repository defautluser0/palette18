#import "P18IconSizeControl.h"
#import "P18Localization.h"
#import "../private/UIKit.h"

@implementation P18IconSizeControl

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        [self insertSegmentWithTitle:P18LocalizedString(@"Small") atIndex:0 animated:NO];
        [self insertSegmentWithTitle:P18LocalizedString(@"Large") atIndex:1 animated:NO];
        self.selectedSegmentIndex = 0;
    }
    return self;
}

- (CGSize)intrinsicContentSize {
    CGSize size = [super intrinsicContentSize];
    size.width += 60.0;
    return size;
}

- (CGSize)systemLayoutSizeFittingSize:(CGSize)size
        withHorizontalFittingPriority:(UILayoutPriority)horizontalPriority
              verticalFittingPriority:(UILayoutPriority)verticalPriority {
    (void)size;
    (void)horizontalPriority;
    (void)verticalPriority;
    return self.intrinsicContentSize;
}

+ (CGFloat)_cornerRadiusForTraitCollection:(UITraitCollection *)traits size:(int)size {
    (void)traits;
    (void)size;
    return 16.0;
}

+ (CGFloat)_sectionIndicatorInsetForTraitCollection:(UITraitCollection *)traits size:(int)size {
    (void)traits;
    (void)size;
    return 2.0;
}

@end
