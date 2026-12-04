#import <Foundation/Foundation.h>

@class SBHLibraryViewController;

@interface P18LibraryIconSizeUpdate : NSObject
@property (nonatomic) BOOL animated;
@property (nonatomic) BOOL needsSetup;
- (instancetype)initWithLibraryViewController:(SBHLibraryViewController *)controller;
- (BOOL)apply;
@end
