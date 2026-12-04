#import "SpringBoardHome.h"

@interface SBIconView (P18IconAccessoryUpdate)
@property (nonatomic, readonly) BOOL shouldShowAccessoryView;
- (void)_destroyAccessoryView;
- (void)_updateAccessoryViewAnimated:(BOOL)animated;
@end
