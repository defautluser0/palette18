#import <UIKit/UIKit.h>

void P18AnimateIconLabel(UIView *view, BOOL appearing, void (^completion)(void));
void P18PrepareIconLabelForReuse(UIView *view, BOOL animated);
void P18KeepAnimatingIconLabelVisible(UIView *view);
